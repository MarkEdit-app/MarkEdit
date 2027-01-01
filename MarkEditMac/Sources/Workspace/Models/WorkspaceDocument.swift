//
//  WorkspaceDocument.swift
//  MarkEditMac
//
//  Created by cyan on 12/20/26.
//

import AppKit
import MarkEditCore
import MarkEditKit

final class WorkspaceDocument: NSDocument {
  // Tabs share the folder and navigation history, but each owns its editors and sidebar
  var tabs: [WorkspaceViewController] {
    windowControllers.compactMap { $0.contentViewController as? WorkspaceViewController }
  }

  var history = WorkspaceHistory()
  var detachedFileAccess: DetachedFileAccess?

  private(set) weak var selectedTab: WorkspaceViewController?
  private var defaultFileEncoding: EditorTextEncoding?
  private var selectionObservation: NSKeyValueObservation?
  private var reviewingTermination = false {
    didSet {
      updateEditedState()
    }
  }

  override static var autosavesInPlace: Bool {
    true
  }

  override var hasUnautosavedChanges: Bool {
    false
  }

  override var windowForSheet: NSWindow? {
    // AppKit installs the document title controls only on the sheet window
    // when a controller is attached. Each workspace tab needs those controls.
    if let controller = windowControllers.last as? EditorWindowController, controller.pendingInitialPresentation {
      return controller.window
    }

    return activeTab?.view.window ?? super.windowForSheet
  }

  override var fileURL: URL? {
    didSet {
      guard oldValue != nil, let fileURL, oldValue != fileURL else {
        return
      }

      detachedFileAccess = detachedFileAccess?.renewed(
        at: fileURL,
        for: self
      )

      Task { @MainActor [weak self] in
        self?.tabs.forEach { $0.rootDidMove(to: fileURL) }
      }
    }
  }

  override func read(from url: URL, ofType typeName: String) throws {
    let values = try url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
    guard values.isDirectory == true, values.isPackage != true || url.hasTextBundleExtension else {
      throw CocoaError(.fileReadUnsupportedScheme)
    }

    // The Open panel targets the package, but the text file is opened later
    defaultFileEncoding = AppDocumentController.takeEncoding(for: url)
  }

  override func makeWindowControllers() {
    do {
      let shouldOpenDefaultFile = windowControllers.isEmpty && fileURL?.hasTextBundleExtension == true

      // Start WebKit while AppKit builds the window and loads the sidebar
      if shouldOpenDefaultFile, !ApplicationEnvironment.isRunningTests {
        EditorPreloader.shared.warmUp()
      }

      let (_, tab) = try makeWorkspaceWindow()
      if shouldOpenDefaultFile {
        tab.openDefaultFile(matching: \.isTextBundleBody, encoding: defaultFileEncoding)
        defaultFileEncoding = nil
      } else {
        EditorPreloader.shared.scheduleWarmUp()
      }
    } catch {
      presentError(error)
    }
  }

  override nonisolated func presentedSubitemDidChange(at url: URL) {
    Task { @MainActor [weak self] in
      self?.tabs.forEach { $0.refresh() }
    }
  }

  override func shouldCloseWindowController(
    _ windowController: NSWindowController,
    delegate: Any?,
    shouldClose selector: Selector?,
    contextInfo: UnsafeMutableRawPointer?
  ) {
    guard windowControllers.count > 1, let tab = windowController.contentViewController as? WorkspaceViewController else {
      return super.shouldCloseWindowController(
        windowController,
        delegate: delegate,
        shouldClose: selector,
        contextInfo: contextInfo
      )
    }

    review([tab], delegate: delegate, selector: selector, contextInfo: contextInfo)
  }

  override func canClose(withDelegate delegate: Any, shouldClose selector: Selector?, contextInfo: UnsafeMutableRawPointer?) {
    review(tabs, delegate: delegate, selector: selector, contextInfo: contextInfo)
  }

  override func removeWindowController(_ windowController: NSWindowController) {
    let tab = windowController.contentViewController as? WorkspaceViewController
    if !reviewingTermination {
      if windowControllers.count == 1, let fileURL {
        EditorClosedTabHistory.shared.push(fileURL)
      } else if let tab, tab.document === self {
        let snapshot = tab.closeSnapshot ?? .init(fileURL: tab.currentEditor?.document?.fileURL)
        if let url = snapshot.fileURL {
          EditorClosedTabHistory.shared.push(url, workspace: self)
        }
      }
    }

    if let tab {
      removeEmptyTabVisits(for: tab)
      tab.workspaceDidClose()
    }

    super.removeWindowController(windowController)

    if selectedTab === tab, let activeTab {
      didSelectTab(activeTab)
    }

    if windowControllers.count < 2 {
      selectionObservation = nil
    }

    updateEditedState()
  }

  override func close() {
    tabs.forEach { $0.workspaceDidClose() }
    super.close()
    detachedFileAccess = nil
  }
}

// MARK: - History

extension WorkspaceDocument {
  func didSelectTab(_ tab: WorkspaceViewController) {
    guard tab.document === self, !tab.isClosing, selectedTab !== tab else {
      return
    }

    selectedTab = tab
    recordVisit(in: tab)
  }

  func cancelHistoryNavigation() {
    // The tab retaining an edited file may be handling a jump requested by another tab
    for tab in tabs where tab.pendingHistoryID != nil {
      tab.cancelPendingSelection()
    }
  }

  func recordVisit(in tab: WorkspaceViewController, historyID: UUID? = nil) {
    guard tab.document === self, !tab.isClosing else {
      return
    }

    // Only a deliberate history jump can activate a background tab
    if historyID == nil, let selectedTab, selectedTab !== tab {
      return
    }

    cancelHistoryNavigation()
    selectedTab = tab
    history.visit(tab.historyLocation, id: historyID)
    tab.view.window?.toolbar?.validateVisibleItems()
  }

  func removeEmptyTabVisits(for tab: WorkspaceViewController) {
    let pendingID = tabs.first { $0.pendingHistoryID != nil }?.pendingHistoryID
    history.removeEmptyTab(tab.tabID, preserving: pendingID)
  }
}

// MARK: - Termination

extension WorkspaceDocument {
  static func withTerminationReview(_ review: () -> Void) {
    // AppKit already counts the edited files, so don't count the folder a second time
    let workspaces = NSDocumentController.shared.documents.compactMap { $0 as? WorkspaceDocument }
    workspaces.forEach {
      $0.reviewingTermination = true
    }

    review()
    workspaces.forEach {
      $0.reviewingTermination = false
    }
  }
}

// MARK: - Tabs

extension WorkspaceDocument {
  func openTab(
    relativeTo source: NSWindow,
    configure: (WorkspaceViewController) -> Void = { _ in }
  ) async throws {
    let (controller, tab) = try makeWorkspaceWindow()
    configure(tab)

    if let sourceTab = source.contentViewController as? WorkspaceViewController, sourceTab.document === self {
      tab.populateSidebar(from: sourceTab)
    }

    try await controller.showWindow(target: .tab, relativeTo: source)
    observeSelection(in: controller.window?.tabGroup)
  }

  func updateEditedState() {
    let current = activeTab?.currentEditor?.document
    let edited = !reviewingTermination
      && current?.isDocumentEdited == true
      && current?.shouldSaveWhenIdle == false

    if isDocumentEdited != edited {
      updateChangeCount(edited ? .changeDone : .changeCleared)
    }

    // AppKit shares the document change count, but each tab reviews only its own files
    for tab in tabs {
      let pending = tab.editors.contains { editor in
        guard let member = editor.document, member.needsWorkspaceReview else {
          return false
        }

        return member.closeAlwaysConfirmsChanges
      }

      if let window = tab.view.window, window.isDocumentEdited != pending {
        window.windowController?.setDocumentEdited(pending)
      }
    }
  }
}

// MARK: - Private

private extension WorkspaceDocument {
  var activeTab: WorkspaceViewController? {
    let tabs = tabs
    return tabs.first { $0.view.window?.isKeyWindow == true }
      ?? tabs.first { tab in
        guard let window = tab.view.window, window.tabbedWindows != nil else {
          return false
        }

        return window.tabGroup?.selectedWindow === window
      } ?? tabs.first
  }

  func makeWorkspaceWindow() throws -> (EditorWindowController, WorkspaceViewController) {
    guard let fileURL,
          let controller = EditorWindowController.instantiate(),
          let window = controller.window else {
      throw CocoaError(.fileReadUnknown)
    }

    let content = WorkspaceViewController(root: fileURL, workspace: self)
    controller.contentViewController = content
    window.toolbar = content.makeWorkspaceToolbar()
    window.contentMinSize = CGSize(width: 540, height: 300)
    window.setContentSize(CGSize(width: 960, height: 600))
    controller.restoreWindowFrame(named: "Workspace")

    addWindowController(controller)
    return (controller, content)
  }

  func observeSelection(in group: NSWindowTabGroup?) {
    // A native tab can become selected without becoming key, e.g. while the app is inactive
    selectionObservation = group?.observe(\.selectedWindow, options: .initial) { [weak self] group, _ in
      MainActor.assumeIsolated {
        if let tab = group.selectedWindow?.contentViewController as? WorkspaceViewController {
          self?.didSelectTab(tab)
        }
      }

      Task { @MainActor in
        self?.updateEditedState()
      }
    }
  }

  func review(
    _ tabs: [WorkspaceViewController],
    delegate: Any?,
    selector: Selector?,
    contextInfo: UnsafeMutableRawPointer?
  ) {
    guard let target = delegate as? NSObject, let selector, target.responds(to: selector) else {
      return Logger.assertFail("Missing workspace close delegate")
    }

    // NSDocument's delegate callback takes three arguments,
    // one more than perform(_:with:with:) supports.
    typealias Reply = @convention(c) (NSObject, Selector, NSDocument, Bool, UnsafeMutableRawPointer?) -> Void
    let reply = unsafeBitCast(target.method(for: selector), to: Reply.self)

    Task {
      for tab in tabs {
        guard await tab.reviewForClose() else {
          // AppKit may have selected the sheet's tab while it was closing
          if let activeTab {
            selectedTab = activeTab
            recordVisit(in: activeTab)
          }

          return reply(target, selector, self, false, contextInfo)
        }
      }

      reply(target, selector, self, true, contextInfo)
    }
  }
}
