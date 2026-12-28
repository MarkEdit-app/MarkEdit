//
//  EditorWindowController.swift
//  MarkEditMac
//
//  Created by cyan on 12/12/22.
//

import AppKit
import MarkEditKit

final class EditorWindowController: NSWindowController, NSWindowDelegate {
  var needsUpdateFocus = false
  var pendingInitialPresentation = true

  static func instantiate() -> EditorWindowController? {
    let storyboard = NSStoryboard(name: "Main", bundle: nil)
    return storyboard.instantiateController(withIdentifier: "EditorWindowController") as? EditorWindowController
  }

  required init?(coder: NSCoder) {
    super.init(coder: coder)
    shouldCascadeWindows = true
  }

  override func windowDidLoad() {
    super.windowDidLoad()
    window?.backgroundColor = .controlBackgroundColor
  }

  override func synchronizeWindowTitleWithDocumentName() {
    super.synchronizeWindowTitleWithDocumentName()

    if let workspace = contentViewController as? WorkspaceViewController, let window {
      let file = workspace.currentEditor?.document
      let name = file?.displayName ?? workspace.previewURL?.lastPathComponent
      window.representedURL = workspace.visibleURL ?? workspace.document?.fileURL
      window.subtitle = name ?? ""
      window.tab.title = name
    }
  }

  override func showWindow(_ sender: Any?) {
    if shouldWaitResetting {
      // Snapshot the caller's tabbing preference,
      // it may be reset before our deferred super call.
      let callerTabbingPreference = NSWindow.allowsAutomaticWindowTabbing

      Task { @MainActor [weak self] in
        guard let self, await self.windowReadyForPresentation() != nil else {
          return
        }

        let tabbingToRestore = NSWindow.allowsAutomaticWindowTabbing
        NSWindow.allowsAutomaticWindowTabbing = callerTabbingPreference

        self.showWindowImmediately(sender)
        NSWindow.allowsAutomaticWindowTabbing = tabbingToRestore
      }

      return
    }

    showWindowImmediately(sender)
  }

  override func newWindowForTab(_ sender: Any?) {
    createNewTab(sender)
  }

  @IBAction func terminate(_ sender: Any?) {
    NSApp.terminateSafely(sender)
  }

  @IBAction func toggleWindowFloating(_ sender: Any?) {
    window?.level = window?.level == .floating ? .normal : .floating
  }

  @IBAction func createNewTab(_ sender: Any?) {
    guard let window else {
      return Logger.assertFail("Missing editor window")
    }

    Task {
      do {
        if let workspace = document as? WorkspaceDocument {
          try await workspace.openTab(relativeTo: window)
        } else {
          let document = try NSDocumentController.shared.openUntitledDocumentAndDisplay(false)
          try await document.makeAndShowEditorWindow(target: .tab, relativeTo: window)
        }
      } catch is CancellationError {
        // The tab closed before presentation
      } catch {
        presentError(error)
      }
    }
  }

  func windowDidBecomeMain(_ notification: Notification) {
    NSApplication.shared.closeOpenPanels()
  }

  func windowDidResignMain(_ notification: Notification) {
    if AppPreferences.Editor.showLineNumbers {
      // In theory, this is not indeed, but we've seen wrong state without this
      editorViewController?.bridge.core.handleMouseExited(clientX: 0, clientY: 0)
    }
  }

  func windowDidBecomeKey(_ notification: Notification) {
    if let tab = contentViewController as? WorkspaceViewController {
      tab.document?.didSelectTab(tab)
      tab.updateEditedState()
    }

    if needsUpdateFocus {
      editorViewController?.refreshEditFocus()
      needsUpdateFocus = false
    }

    // The shared "field editor" tends to hold focus,
    // manually resign the focus to ensure cmd-f responds correctly.
    for editor in EditorPreloader.shared.viewControllers() where editor !== editorViewController {
      editor.resignFindPanelFocus()
    }

    // The main menu is a singleton, we need to update the menu items for the active editor
    editorViewController?.resetUserDefinedMenuItems()
    NSApp.appDelegate?.reconfigureMainWindowMenu(window: window)
  }

  func windowDidResignKey(_ notification: Notification) {
    needsUpdateFocus = editorViewController?.webView.isFirstResponder == true
    editorViewController?.cancelCompletion()
    editorViewController?.bridge.core.handleFocusLost()
  }

  func windowShouldZoom(_ window: NSWindow, toFrame newFrame: CGRect) -> Bool {
    // By default, zooming a window doesn't clear the tiling state,
    // this is different from moving or resizing the window.
    //
    // We manually clear the tiling state after a short delay to keep the behavior consistent.
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
      guard let autosaveName = self?.windowFrameAutosaveName else {
        return
      }

      UserDefaults.resetTilingState(for: "NSWindow Frame \(autosaveName)")
    }

    return true
  }

  func windowDidResize(_ notification: Notification) {
    if !windowFrameAutosaveName.isEmpty {
      window?.saveFrame(usingName: windowFrameAutosaveName)
    }

    editorViewController?.cancelCompletion()
  }

  // Capture tab state here, not in windowWillClose. By that point the window
  // is already removed from the tab group so tabbedWindows is nil.
  func windowShouldClose(_ sender: NSWindow) -> Bool {
    captureTabIndex(for: sender)
    return true
  }

  // Refresh titlebar appearance after fullscreen transitions,
  // when the final `.fullScreen` style mask bit is available.
  func windowDidEnterFullScreen(_ notification: Notification) {
    updateTitleBarAppearance()
  }

  func windowDidExitFullScreen(_ notification: Notification) {
    if contentViewController is WorkspaceViewController {
      window?.titlebarView?.layerBackgroundColor = nil
    }

    updateTitleBarAppearance()
  }
}

// MARK: - NSMenuItemValidation

extension EditorWindowController: NSMenuItemValidation {
  func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
    if menuItem.action == #selector(toggleWindowFloating(_:)) {
      return window?.isKeyWindow == true
    }

    return true
  }
}

// MARK: - Window Presentation

extension EditorWindowController {
  func showWindow(target: OpenDocumentTarget, relativeTo sourceWindow: NSWindow?) async throws {
    guard let window = await windowReadyForPresentation() else {
      throw CancellationError()
    }

    let tabbingMode = window.tabbingMode
    if target != .automatic {
      window.tabbingMode = .disallowed
    }

    showWindowImmediately(nil)
    window.tabbingMode = tabbingMode

    if target == .tab, let sourceWindow, sourceWindow !== window, sourceWindow.isVisible {
      sourceWindow.addTabbedWindow(window, ordered: .above)
      sourceWindow.tabGroup?.selectedWindow = window
      window.makeKeyAndOrderFront(nil)
    }
  }

  // Restore the frame after attaching the content, which can resize the window
  func restoreWindowFrame(named name: String) {
    guard let window else {
      return Logger.assertFail("Missing editor window")
    }

    windowFrameAutosaveName = ApplicationEnvironment.isRunningTests ? "\(ApplicationEnvironment.testIdentifier).\(name)" : name
    window.setFrameUsingName(windowFrameAutosaveName)

  #if DEBUG
    guard ProcessInfo.processInfo.environment["DEBUG_TAKING_SCREENSHOTS"] != "YES" else {
      return
    }
  #endif

    if let source = NSApp.orderedWindows.first(where: { $0 is EditorWindow && $0 !== window }) {
      window.setFrame(window.cascadeRect(from: source.frame), display: false)
    }
  }
}

// MARK: - NSDocument

extension NSDocument {
  func makeAndShowEditorWindow(
    target: OpenDocumentTarget,
    relativeTo sourceWindow: NSWindow?
  ) async throws {
    if let member = self as? EditorDocument, let workspace = member.workspace {
      if !member.isRetainedWorkspaceMember {
        workspace.cancelPendingSelection()
      }

      member.makeStandaloneWindow()
    } else {
      makeWindowControllers()
    }

    guard let controller = windowControllers.first as? EditorWindowController else {
      throw CocoaError(.fileReadUnknown)
    }

    try await controller.showWindow(target: target, relativeTo: sourceWindow)
  }
}

// MARK: - Private

private extension EditorWindowController {
  var editorViewController: EditorViewController? {
    window?.activeEditor
  }

  var shouldWaitResetting: Bool {
    guard let editor = editorViewController else {
      return false
    }

    return editor.hasFinishedLoading && editor.pendingResetCount > 0
  }

  func windowReadyForPresentation() async -> NSWindow? {
    guard document != nil else {
      return nil
    }

    if shouldWaitResetting {
      await editorViewController?.waitUntilEditorReset()
    }

    // The document may have closed while waiting for the editor
    return document != nil ? window : nil
  }

  func showWindowImmediately(_ sender: Any?) {
    super.showWindow(sender)
    pendingInitialPresentation = false
  }

  func updateTitleBarAppearance() {
    (window as? EditorWindow)?.updateTitleBarAppearance()
    if let editorViewController {
      editorViewController.updateWindowColors(.current)
    } else {
      (contentViewController as? WorkspaceViewController)?.updateColors(.current)
    }
  }

  func captureTabIndex(for window: NSWindow) {
    let document = editorViewController?.document
    let tabbedWindows = window.tabbedWindows
    let tabIndex = tabbedWindows?.firstIndex(of: window)
    let sibling = tabbedWindows?.first { $0 !== window }

    // tabbedWindows is nil for truly standalone windows, but a lone tab
    // broken out of a group reports tabbedWindows.count == 1. Treat both as standalone.
    let isStandalone = tabbedWindows == nil || tabbedWindows?.count == 1

    document?.lastTabIndex = tabIndex
    document?.lastWasStandalone = isStandalone
    document?.lastSiblingWindow = sibling
  }
}
