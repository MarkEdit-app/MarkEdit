//
//  EditorViewController.swift
//  MarkEditMac
//
//  Created by cyan on 12/12/22.

import AppKit
import AppKitExtensions
import SharedUI
import WebKit
import ExtensionCore
import MarkEditCore
import MarkEditKit
import Statistics
import TextCompletion

final class EditorViewController: NSViewController {
  var hasFinishedNavigation = false {
    didSet {
      navigationContinuations.forEach { $0.resume() }
      navigationContinuations.removeAll()
    }
  }

  var hasFinishedLoading = false {
    didSet {
      if hasFinishedLoading {
        updateExtensionToolbarItems()
      }
    }
  }

  var hasUnfinishedAnimations = false
  var pendingTheme: AppTheme?
  var hasBeenEdited = false
  var mouseExitedWindow = false
  var nativeSearchQueryChanged = false
  var bottomPanelHeight: Double = 0
  var pendingResetCount: Int = 1
  var webBackgroundColor = AppPreferences.Window.cachedBackgroundColor?.nsColor
  var localEventMonitor: Any?
  var safeAreaObservation: NSKeyValueObservation?
  var userDefinedMenuItems = [EditorMenuItem]()
  var userDefinedToolbarItems = [WebToolbarItem]()

  weak var presentedMenu: NSMenu?
  weak var presentedPopover: NSPopover?

  lazy var bridge = WebModuleBridge(
    webView: webView
  )

  // Custom views to apply blur effects to the title bar
  let modernBackgroundView = NSView()
  let modernEffectView = MaterialView()
  let modernDividerView = DividerView()

  // Height constraint of the effect view, depending on the panel state
  private(set) lazy var modernEffectHeight: NSLayoutConstraint = {
    let anchor = modernEffectView.heightAnchor
    return anchor.constraint(equalToConstant: 0)
  }()

  private(set) lazy var findPanel = {
    let panel = EditorFindPanel()
    panel.delegate = self
    return panel
  }()

  private(set) lazy var replacePanel = {
    let panel = EditorReplacePanel()
    panel.delegate = self
    return panel
  }()

  private(set) lazy var panelDivider = {
    DividerView()
  }()

  private(set) lazy var statusView = {
    let view = EditorStatusView { [weak self] in
      self?.showGotoLineWindow(nil)
    }

    view.isHidden = !AppPreferences.Editor.showSelectionStatus
    return view
  }()

  private(set) var webViewIfLoaded: WKWebView?
  var webView: WKWebView {
    if let webViewIfLoaded {
      return webViewIfLoaded
    }

    let webView = makeWebView()
    webViewIfLoaded = webView

    if let view = viewIfLoaded {
      view.addSubview(webView, positioned: .below, relativeTo: statusView)
      layoutWebView()
    }

    return webView
  }

  private func makeWebView() -> WKWebView {
    let installed = AppCustomization.isSafeMode ? [] : ExtensionConfig.installed
    let scriptContexts = AppCustomization.userScripts(installed: installed).map { script in
      (
        context: EditorModuleSecretStorage.Context(id: script.id, path: script.path),
        source: script.source
      )
    }

    let showPreviewButton = !scriptContexts.contains {
      $0.context.id == "markedit-preview" || $0.context.id == "markedit-preview-obsidian"
    }

    let modules = NativeModules(modules: [
      EditorModuleCore(delegate: self),
      EditorModuleCompletion(delegate: self),
      EditorModuleAPI(delegate: self),
      EditorModuleFoundationModels(delegate: self),
      EditorModuleTranslation(),
      EditorModuleSecretStorage(contexts: scriptContexts.map(\.context), delegate: self),
    ])

    let handler = EditorMessageHandler(modules: modules)
    let controller = WKUserContentController()
    controller.addScriptMessageHandler(handler, contentWorld: .page, name: "bridge")

    let config: WKWebViewConfiguration = .newConfig(
      disableCors: AppRuntimeConfig.disableCorsRestrictions,
      disabledFeatures: AppRuntimeConfig.disabledWebKitFeatures
    )

    config.userContentController = controller
    config.applicationNameForUserAgent = "\(ProcessInfo.processInfo.userAgent) \(Bundle.main.userAgent)"
    config.allowsInlinePredictions = NSSpellChecker.InlineCompletion.webKitEnabled

    let imageLoader = EditorImageLoader { [weak self] in
      self?.document?.folderURL
    }

    config.setURLSchemeHandler(
      imageLoader,
      forURLScheme: EditorImageLoader.scheme
    )

    // Respect user settings for Writing Tools behavior
    if let writingToolsBehavior = AppRuntimeConfig.writingToolsBehavior {
      config.writingToolsBehavior = writingToolsBehavior
    }

    let webView = EditorWebView(frame: .zero, configuration: config)
    webView.isInspectable = true
    webView.allowsMagnification = true
    webView.navigationDelegate = self
    webView.uiDelegate = self
    webView.actionDelegate = self
    webView.disableWindowOcclusionDetection()

    let theme = AppTheme.current
    let layoutDirection = NSApp.userInterfaceLayoutDirection
    DispatchQueue.global(qos: .userInitiated).async {
      let entries = scriptContexts.isEmpty ? [] : ExtensionRegistry.cachedIndex?.extensions ?? []
      let scriptInputs = scriptContexts.map { script in
        EditorUserAsset.Script(
          path: script.context.path,
          source: script.source,
          capability: script.context.capability,
          menuIcon: AppCustomization.scriptMenuIcon(
            for: script.context.id,
            installed: installed,
            entries: entries
          )
        )
      }

      let scriptSources = EditorUserAsset.contextualSources(for: scriptInputs)
      let styles = AppCustomization.userStyles(installed: installed)

      let html = ([
        EditorIndexHtml.fromAppBundle(
          config: AppPreferences.editorConfig(
            theme: theme.editorTheme,
            layoutDirection: layoutDirection,
            userStyles: AppCustomization.userStyles(for: theme),
            showPreviewButton: showPreviewButton
          ),
          userSettings: AppRuntimeConfig.jsonLiteral
        ),
      ] + styles).joined(separator: "\n\n")

      DispatchQueue.main.async {
        for source in scriptSources {
          controller.addUserScript(
            WKUserScript(source: source, injectionTime: .atDocumentEnd, forMainFrameOnly: true)
          )
        }

        // Non-nil baseURL is required by scenarios like opening local files
        webView.loadHTMLString(html, baseURL: EditorWebView.baseURL)
      }
    }

    return webView
  }

  private(set) lazy var completionContext = {
    TextCompletionContext(
      effectViewType: AppDesign.modernEffectView,
      tintColor: transientTintColor(for: .current),
      localizable: TextCompletionLocalizable(selectedHint: Localized.General.selected)
    ) { [weak self] in
      guard let self else {
        return
      }

      Task { @MainActor in
        self.commitCompletion()
      }
    }
  }()

  private(set) var lastResetSucceeded = false
  private var initialContent: String?
  private var lastResetDocumentID: ObjectIdentifier?

  // For CoreEditor preload
  private var navigationContinuations = [PreloadContinuation]()
  private var resetContinuations = [PreloadContinuation]()

  deinit {
    if let monitor = localEventMonitor {
      NSEvent.removeMonitor(monitor)
      localEventMonitor = nil
    }

    navigationContinuations.forEach { $0.resume() }
    navigationContinuations.removeAll()

    resetContinuations.forEach { $0.resume() }
    resetContinuations.removeAll()
  }

  init(preloadDelay: TimeInterval? = nil) {
    super.init(nibName: nil, bundle: nil)

    if let preloadDelay, preloadDelay > 0 {
      DispatchQueue.main.asyncAfter(deadline: .now() + preloadDelay) { [weak self] in
        _ = self?.webView
      }
    } else {
      _ = self.webView
    }
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func loadView() {
    setUp()
  }

  override func viewWillAppear() {
    super.viewWillAppear()
    configureToolbar()
  }

  override func viewDidLayout() {
    super.viewDidLayout()
    guard !hasUnfinishedAnimations else {
      return
    }

    layoutPanels()
    layoutWebView()
    layoutStatusView()
  }

  override func mouseMoved(with event: NSEvent) {
    super.mouseMoved(with: event)
    handleMouseMoved(event)
  }

  override func complete(_ sender: Any?) {
    if completionContext.isPanelVisible {
      cancelCompletion()
    } else {
      bridge.completion.startCompletion()
    }
  }

  override func cancelOperation(_ sender: Any?) {
    if isFindPanelFirstResponder {
      updateTextFinderMode(.hidden)
    }

    if webView.isFirstResponder {
      removeFloatingUIElements()
    }

    removePresentedPopovers(contentClass: StatisticsController.self)
  }

  override var representedObject: Any? {
    didSet {
      resetEditor()
    }
  }
}

// MARK: - Exposed Methods

extension EditorViewController {
  /**
   Wait up to 1.5 seconds for the web view's initial navigation to finish.

   Callers must tolerate returning while `hasFinishedNavigation` is still false.
   */
  func waitUntilNavigationFinished() async {
    if hasFinishedNavigation {
      return
    }

    await withCheckedContinuation {
      navigationContinuations.append(.init($0))
    }
  }

  /**
   Wait until the editor reset completes, or timeout after 1.5 seconds.

   Callers must tolerate returning while `pendingResetCount > 0`.
   */
  func waitUntilEditorReset() async {
    guard pendingResetCount > 0 else {
      return
    }

    await withCheckedContinuation {
      resetContinuations.append(.init($0))
    }
  }

  func prepareInitialContent(_ text: String) {
    if hasFinishedLoading && pendingResetCount == 0 {
      prependTextContent(text)
    } else {
      initialContent = text
    }
  }

  func prependTextContent(_ text: String) {
    bridge.core.insertText(text: text, from: 0, to: 0)
  }

  func resetEditor(resetSelection: Bool = false) {
    // The web view can finish loading before the document has finished decoding
    guard hasFinishedLoading, let document, document.isContentReady else {
      return
    }

    if lastResetDocumentID != nil {
      pendingResetCount += 1
    }

    let textContent = document.stringValue
    let documentID = ObjectIdentifier(document)

    let documentChanged = lastResetDocumentID != documentID
    lastResetDocumentID = documentID

    let selectionRange: SelectionRange? = {
      if resetSelection {
        return .init(anchor: 0, head: 0)
      }

      // Pass nil to preserve selection for same-document resets
      guard documentChanged else {
        return nil
      }

      guard AppRuntimeConfig.restoreLastSelection, let fileURL = document.fileURL else {
        return nil
      }

      // Non-LF files have mismatched lengths due to CodeMirror normalization, skip the check
      let fileSize = textContent.contains("\r") ? nil : textContent.utf16.count
      return EditorSelectionHistory.selectionRange(for: fileURL, fileSize: fileSize)
    }()

    if documentChanged {
      webView.magnification = 1.0
    }

    Task { @MainActor [weak self] in
      guard let self else {
        return
      }

      do {
        self.lastResetSucceeded = try await self.bridge.core.resetEditor(
          text: textContent,
          selectionRange: selectionRange,
          documentChanged: documentChanged,
          focus: document.workspace == nil || self.webView.isFirstResponder
        )
      } catch {
        self.lastResetSucceeded = false
        Logger.log(.error, "Failed to reset editor: \(error.localizedDescription)")
      }

      self.pendingResetCount -= 1
      if self.pendingResetCount == 0 {
        self.resetContinuations.forEach { $0.resume() }
        self.resetContinuations.removeAll()

        if documentChanged, document.workspace?.currentEditor === self {
          if !self.lastResetSucceeded {
            self.presentError(CocoaError(.fileReadUnknown))
          } else if self.findPanel.mode != .hidden, !self.findPanel.searchField.stringValue.isEmpty {
            self.updateTextFinderQuery(refocus: false, addToRecents: false)
          }
        }
      }

      // Initial content from scenarios like "CreateNewDocumentIntent" or "New File from Clipboard"
      if self.pendingResetCount == 0, let text = self.initialContent {
        self.prependTextContent(text)
        self.initialContent = nil
      }
    }

    hasBeenEdited = false
    setShowSelectionStatus(enabled: AppPreferences.Editor.showSelectionStatus)
  }

  func setHasModalSheet(value: Bool) {
    bridge.core.setHasModalSheet(value: value)
  }

  func handleFileURLChange() {
    guard hasBeenEdited else {
      return
    }

    bridge.history.markContentClean()
  }
}

/**
 Continuation wrapper for managing the lifecycle of a preload operation.
 */
private final class PreloadContinuation {
  private var continuation: CheckedContinuation<Void, Never>?

  init(_ continuation: CheckedContinuation<Void, Never>, timeout: TimeInterval = 1.5) {
    self.continuation = continuation

    if timeout > 0 {
      Task { @MainActor in
        try? await Task.sleep(for: .seconds(timeout))
        resume()
      }
    }
  }

  func resume() {
    continuation?.resume()
    continuation = nil
  }
}
