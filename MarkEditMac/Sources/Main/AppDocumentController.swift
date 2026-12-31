//
//  AppDocumentController.swift
//  MarkEditMac
//
//  Created by cyan on 10/14/24.
//

import AppKit
import AppKitExtensions
import Carbon.HIToolbox
import MarkEditCore
import MarkEditKit
import QuickSearchUI
import Synchronization

/**
 Subclass of `NSDocumentController` to allow customizations.

 NSDocumentController.shared will be an instance of `AppDocumentController` at runtime.
 */
final class AppDocumentController: NSDocumentController {
  private static let openEncodings = Mutex<[URL: EditorTextEncoding]>([:])

  override func noteNewRecentDocumentURL(_ url: URL) {
    guard !ApplicationEnvironment.isRunningTests else {
      return
    }

    // Opening a TextBundle also opens its body, but only the bundle belongs in Recents
    if !url.hasDirectoryPath, url.isTextBundleBody {
      return
    }

    super.noteNewRecentDocumentURL(url)
  }

  override func beginOpenPanel(_ openPanel: NSOpenPanel, forTypes inTypes: [String]?) async -> Int {
    openPanel.canChooseDirectories = true
    openPanel.canChooseFiles = true

    if let defaultDirectory = AppRuntimeConfig.defaultOpenDirectory {
      setOpenPanelDirectory(defaultDirectory)
    }

    var selectedEncoding: EditorTextEncoding?
    if AppRuntimeConfig.disableOpenPanelOptions {
      openPanel.accessoryView = nil
    } else {
      openPanel.accessoryView = EditorSaveOptionsView.wrapper(for: .openPanel) { [weak openPanel] result in
        switch result {
        case .textEncoding(let value):
          selectedEncoding = value
        case .showHiddenFiles(let value):
          openPanel?.showsHiddenFiles = value
        default:
          Logger.assertFail("Invalid change: \(result)")
        }
      }
    }

    openPanel.showsHiddenFiles = AppPreferences.General.showHiddenFiles
    openPanel.message = AppPreferences.General.hasUsedQuickSearch ? "" : Localized.QuickSearch.openPanelHint
    openPanel.relayoutAccessoryView()

    let onBecomeActive = NotificationCenter.default.addObserver(
      forName: NSApplication.didBecomeActiveNotification,
      object: NSApp,
      queue: .main
    ) { [weak self] _ in
      Task { @MainActor in
        self?.appearanceDidChange(isAppActive: true)
      }
    }

    let onResignActive = NotificationCenter.default.addObserver(
      forName: NSApplication.didResignActiveNotification,
      object: NSApp,
      queue: .main
    ) { [weak self] _ in
      Task { @MainActor in
        self?.appearanceDidChange(isAppActive: false)
      }
    }

    let appearanceObservation = NSApp.observe(\.effectiveAppearance) { [weak self] _, _ in
      Task { @MainActor in
        self?.appearanceDidChange()
      }
    }

    defer {
      NotificationCenter.default.removeObserver(onBecomeActive)
      NotificationCenter.default.removeObserver(onResignActive)
      appearanceObservation.invalidate()
      UserDefaults.forcedColorScheme = .system
    }

    appearanceDidChange()
    let result = await QuickSearchController.interceptOpenPanelShortcut(
      in: openPanel,
      registerShortcut: { handler in
        // Use the fixed shortcut directly to avoid initializing the key-name lookup table at startup
        AppHotKeys.register(keyCode: UInt32(kVK_ANSI_O), modifiers: [.shift, .command], handler: handler)
      },
      present: {
        EditorPreloader.shared.scheduleWarmUp(after: 0.3)
        return await super.beginOpenPanel(openPanel, forTypes: inTypes)
      }
    )

    if result.quickSearchRequested {
      // Let AppKit finish unwinding the cancelled panel before presenting another window
      DispatchQueue.main.async {
        if !NSApp.sendAction(#selector(AppDelegate.quickSearch(_:)), to: NSApp.delegate, from: nil) {
          Logger.log(.error, "Unable to present Quick Search after dismissing the Open panel")
        }
      }
    }

    if result.response == NSApplication.ModalResponse.OK.rawValue, let selectedEncoding {
      for url in openPanel.urls {
        registerOpenEncoding(selectedEncoding, for: url)
      }
    }

    return result.response
  }

  override func openDocument(
    withContentsOf url: URL,
    display displayDocument: Bool,
    completionHandler handler: @escaping (NSDocument?, Bool, (any Error)?) -> Void
  ) {
    let completionHandler: (NSDocument?, Bool, (any Error)?) -> Void = { document, alreadyOpen, error in
      // An open can finish without reading the file
      _ = Self.takeEncoding(for: url)
      handler(document, alreadyOpen, error)
    }

    if ApplicationEnvironment.isRunningTests {
      // AppKit can route opens through the shared controller even when a test supplies its own.
      // Do not preload the editor, which loads the user's installed extensions.
      super.openDocument(withContentsOf: url, display: false, completionHandler: completionHandler)
      return
    }

    // AppKit can send a language pack here instead of to the app delegate.
    // Offer to install it before the binary-file handler sends it back to Finder.
    if LanguagePackInstaller.handles(url) {
      LanguagePackInstaller.open(url)
      return completionHandler(nil, false, nil)
    }

    // Package URLs from Finder and path strings can lack a trailing slash
    if url.hasTextBundleExtension || (url.hasDirectoryPath && !NSWorkspace.shared.isFilePackage(atPath: url.path)) {
      super.openDocument(withContentsOf: url, display: displayDocument, completionHandler: completionHandler)
      return
    }

    if url.isBinaryFile {
      // Dead loop prevention
      if Bundle.main.isDefaultApp(toOpen: url) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
      } else {
        NSWorkspace.shared.open(url)
      }

      // Ignore the default opening logic
      return completionHandler(nil, false, nil)
    }

    Task { @MainActor in
      // Ensure the editor view controller is prepared
      await EditorPreloader.shared.prepareViewController()

      super.openDocument(
        withContentsOf: url,
        display: displayDocument,
        completionHandler: completionHandler
      )
    }
  }

  override func saveAllDocuments(_ sender: Any?) {
    // The default implementation doesn't work
    editorDocuments.forEach { $0.save(sender) }
  }
}

// MARK: - Document Opening

extension AppDocumentController {
  @discardableResult
  func registerOpenEncoding(_ encoding: EditorTextEncoding?, for url: URL) -> Bool {
    // AppKit activates open documents without reading them, leaving the override for a later Revert
    guard let encoding, !url.hasDirectoryPath || url.hasTextBundleExtension, document(for: url) == nil else {
      return false
    }

    let key = url.openEncodingKey
    return Self.openEncodings.withLock { encodings in
      // Earlier opens may still be waiting for the editor preloader
      guard encodings[key] == nil else {
        return false
      }

      encodings[key] = encoding
      return true
    }
  }

  static func takeEncoding(for url: URL?) -> EditorTextEncoding? {
    guard let url else {
      return nil
    }

    return openEncodings.withLock {
      $0.removeValue(forKey: url.openEncodingKey)
    }
  }

  func openDocument(
    at url: URL,
    target: OpenDocumentTarget,
    relativeTo sourceWindow: NSWindow?
  ) async throws {
    let url = url.resolvingSymlinksInPath()
    let workspace = sourceWindow?.contentViewController as? WorkspaceViewController
    let (document, alreadyOpen): (NSDocument, Bool)

    // File paths from extensions and Recents need not end with a slash
    if try url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true {
      guard try documentClass(forType: typeForContents(of: url)) == WorkspaceDocument.self else {
        throw CocoaError(.fileReadUnsupportedScheme)
      }

      let access = workspace == nil ? nil : try DetachedFileAccess(url)
      (document, alreadyOpen) = try await super.openDocument(
        withContentsOf: url,
        display: false
      )

      if !alreadyOpen, let folder = document as? WorkspaceDocument {
        folder.detachedFileAccess = access
      }
    } else if let workspace, workspace.containsFile(url) {
      if target == .window {
        try await workspace.openStandaloneFile(at: url, detach: false)
      } else {
        try await workspace.openMember(at: url, inNewTab: target == .tab)
        if workspace.visibleURL == url {
          workspace.currentEditor?.refreshEditFocus()
        }
      }

      return
    } else {
      (document, alreadyOpen) = try await openEditorDocument(at: url)
    }

    guard sourceWindow != nil || !ApplicationEnvironment.isRunningTests else {
      return
    }

    if alreadyOpen {
      document.showWindows()
      return
    }

    try await document.makeAndShowEditorWindow(target: target, relativeTo: sourceWindow)
  }

  func openEditorDocument(
    at url: URL,
    waitForPreload: Bool = true
  ) async throws -> (document: EditorDocument, alreadyOpen: Bool) {
    let url = url.resolvingSymlinksInPath()
    if document(for: url) == nil {
      try url.ensureCanOpenInternally()
      if waitForPreload, !ApplicationEnvironment.isRunningTests {
        await EditorPreloader.shared.prepareViewController()
      }
    }

    // Bypass the override, which routes binary files to other apps
    let (document, alreadyOpen) = try await super.openDocument(withContentsOf: url, display: false)
    guard let document = document as? EditorDocument else {
      throw CocoaError(.fileReadCorruptFile)
    }

    return (document, alreadyOpen)
  }
}

// MARK: - Private

private extension AppDocumentController {
  func appearanceDidChange(isAppActive: Bool = NSApp.isActive) {
    guard isAppActive else {
      UserDefaults.forcedColorScheme = .system
      return
    }

    switch AppPreferences.General.appearance {
    case .system:
      UserDefaults.forcedColorScheme = .system
    case .light:
      UserDefaults.forcedColorScheme = .light
    case .dark:
      UserDefaults.forcedColorScheme = .dark
    }
  }
}

private extension NSOpenPanel {
  /// Re-layouts the accessory view to work around internal AppKit bugs.
  ///
  /// For example, the animation of opening documents will sometimes be skipped.
  func relayoutAccessoryView() {
    accessoryView?.needsLayout = true
  }
}

private extension URL {
  var openEncodingKey: URL {
    // AppKit can add a trailing slash when opening a package selected in the panel
    let url = standardizedFileURL
    return url.hasTextBundleExtension ? URL(filePath: url.path, directoryHint: .isDirectory) : url
  }

  /// Only regular text files can be opened as editor documents.
  func ensureCanOpenInternally() throws {
    let values = try resourceValues(forKeys: [.isRegularFileKey])
    guard values.isRegularFile == true, !isBinaryFile else {
      throw CocoaError(.fileReadCorruptFile)
    }
  }
}
