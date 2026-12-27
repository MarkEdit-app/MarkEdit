//
//  WorkspaceViewController+Navigation.swift
//  MarkEditMac
//
//  Created by cyan on 12/20/26.
//

import AppKit
import AppKitExtensions
import MarkEditCore
import MarkEditKit

extension WorkspaceViewController {
  func rootDidMove(to newURL: URL) {
    guard !isClosing else {
      return
    }

    cancelPendingSelection()
    searchTask?.cancel()
    pendingReveal = nil
    root.move(to: newURL, previewURL: &previewURL)
    outline.setAccessibilityLabel(newURL.lastPathComponent)
    refresh()
    if previewURL != nil {
      updateDetail()
    } else {
      view.window?.windowController?.synchronizeWindowTitleWithDocumentName()
    }
  }

  func memberDidMove(_ member: EditorDocument) async {
    guard !isClosing, member.workspace === self,
          let url = member.fileURL, let fileURL = document?.fileURL else {
      return
    }

    // During a root move AppKit can deliver the member's new URL first
    guard FileManager.default.fileExists(atPath: fileURL.path) else {
      return
    }

    refresh()
    if containsFile(url) {
      guard currentEditor?.document === member else {
        return
      }

      if document?.historyTab === self {
        document?.history.updateCurrentURL(url)
      }

      view.window?.windowController?.synchronizeWindowTitleWithDocumentName()
      if pendingURL == nil {
        reveal(url)
      }
    } else {
      do {
        try await member.makeAndShowEditorWindow(target: .window, relativeTo: view.window)
        member.hostViewController?.refreshEditFocus()
      } catch is CancellationError {
        // The document closed during presentation
      } catch {
        presentError(error)
      }
    }
  }

  func containsFile(_ url: URL) -> Bool {
    guard let root = document?.fileURL,
          url.isFileURL, url.host?.isEmpty != false else {
      return false
    }

    let file = url.resolvingSymlinksInPath().standardizedFileURL
    return !file.hasDirectoryPath
      && WorkspaceNode.isMember(file, of: root)
      && FileManager.default.fileExists(atPath: file.path)
      && !file.isBinaryFile
  }

  func memberURL(for link: String, from document: EditorDocument) -> URL? {
    guard currentEditor?.document === document,
          let base = document.folderURL,
          let url = URL(string: link, relativeTo: base)?.absoluteURL,
          url.fragment == nil, url.query == nil, containsFile(url) else {
      return nil
    }

    return url
  }
}

// MARK: - Navigation

extension WorkspaceViewController {
  @IBAction func newDocument(_ sender: Any?) {
    // An untitled document has no location in the workspace.
    // Open it in its own window even when tabs are preferred.
    performAction(refreshSidebar: false) { workspace in
      let document = try NSDocumentController.shared.openUntitledDocumentAndDisplay(false)
      try await document.makeAndShowEditorWindow(
        target: .window,
        relativeTo: workspace.view.window
      )
    }
  }

  func cancelPendingSelection() {
    selectionID += 1
    pendingURL = nil
    pendingFocusURL = nil
    pendingHistoryIndex = nil
  }

  func selectFile(_ url: URL, preview: Bool = false, historyIndex: Int? = nil) {
    cancelPendingSelection()
    if let historyIndex {
      document?.cancelHistoryNavigation()
      pendingHistoryIndex = historyIndex
    }

    let request = selectionID
    Task {
      defer {
        if request == selectionID {
          pendingHistoryIndex = nil
        }
      }

      do {
        if preview {
          try await prepareToSwitch(request: request)
          activate(nil, preview: url)
        } else {
          try await openMember(at: url, request: request)
        }
      } catch is CancellationError {
        // Superseded by a more recent selection or cancelled in the save sheet
      } catch {
        guard request == selectionID else {
          return
        }

        reveal(visibleURL)
        presentError(error)
      }
    }
  }

  func openMember(at url: URL, inNewTab: Bool = false, reuseEmptyTab: Bool = true) async throws {
    cancelPendingSelection()
    try await openMember(at: url, request: selectionID, inNewTab: inNewTab, reuseEmptyTab: reuseEmptyTab)
  }

  func showMember(_ document: EditorDocument) {
    view.window?.makeKeyAndOrderFront(nil)
    if currentEditor?.document === document {
      cancelPendingSelection()
      reveal(document.fileURL)
    } else if document.workspace === self, let url = document.fileURL {
      selectFile(url)
    }
  }

  func activate(_ editor: EditorViewController?, preview: URL? = nil) {
    let historyIndex = pendingHistoryIndex
    cancelPendingSelection()
    let previous = currentEditor?.document
    currentEditor = editor
    previewURL = preview

    document?.recordVisit(in: self, at: historyIndex)
    updateDetail()
    updateEditedState()

    if historyIndex != nil {
      view.window?.makeKeyAndOrderFront(nil)
    }

    if let previous {
      closeIfInactive(previous)
    }
  }

  func memberDidSave(_ member: EditorDocument) {
    updateEditedState()
    guard !isClosing, !member.isOutdated, pendingURL != member.fileURL else {
      return
    }

    closeIfInactive(member)
  }

  func removeMember(_ document: EditorDocument) {
    if currentEditor?.document === document {
      currentEditor = nil
      updateDetail()
    }

    editors.removeAll { $0.document === document }
    document.workspace = nil
    updateEditedState()
  }

  func updateEditedState() {
    document?.updateEditedState()
  }
}

// MARK: - History

extension WorkspaceViewController {
  var returnsToHistoryTab: Bool {
    // An empty tab has no history entry of its own, so Back starts at the last visible file
    guard visibleURL == nil, let tab = document?.historyTab, tab !== self, !tab.isClosing else {
      return false
    }

    return tab.visibleURL != nil
  }

  func navigate(to target: WorkspaceHistory.Destination) {
    guard let document else {
      return
    }

    if let tab = (document.tabs.first { $0.visibleURL?.standardizedFileURL == target.url }),
       let window = tab.view.window, !tab.isClosing {
      cancelPendingSelection()
      if tab !== self {
        tab.cancelPendingSelection()
      }

      // Commit before AppKit reports the tab change so it doesn't start a new branch
      document.recordVisit(in: tab, at: target.index)
      window.makeKeyAndOrderFront(nil)
      return
    }

    selectFile(target.url, preview: target.preview, historyIndex: target.index)
  }
}

// MARK: - Private

private extension WorkspaceViewController {
  func openMember(at url: URL, request: Int, inNewTab: Bool = false, reuseEmptyTab: Bool = true) async throws {
    guard request == selectionID, !isClosing,
          let workspace = document, view.window?.attachedSheet == nil else {
      throw CancellationError()
    }

    guard containsFile(url), let controller = NSDocumentController.shared as? AppDocumentController else {
      throw CocoaError(.fileReadNoPermission)
    }

    let target = url.resolvingSymlinksInPath()
    pendingURL = target
    defer {
      if request == selectionID {
        pendingURL = nil
      }
    }

    let (document, alreadyOpen) = try await controller.openEditorDocument(at: url)
    guard !isClosing, request == selectionID || pendingURL == target else {
      if !alreadyOpen && document.workspace == nil && document.windowControllers.isEmpty {
        document.isTerminating = true
        document.close()
      }

      throw CancellationError()
    }

    if alreadyOpen && document.workspace !== self {
      guard request == selectionID else {
        throw CancellationError()
      }

      if let pendingHistoryIndex, let owner = document.workspace, owner.document === workspace {
        owner.selectFile(target, historyIndex: pendingHistoryIndex)
        return
      }

      if inNewTab, document.isRetainedWorkspaceMember, let editor = document.hostViewController {
        takeEditor(editor, for: document)
      } else {
        reveal(visibleURL)
        document.showWindows()
        return
      }
    }

    if !alreadyOpen {
      let editor = EditorPreloader.shared.takeViewController()
      takeEditor(editor, for: document)
      document.bindEditor(editor)
    }

    guard let editor = document.hostViewController else {
      throw CocoaError(.fileReadUnknown)
    }

    defer {
      // A newer selection of the same file may still be waiting for this editor
      if request == selectionID || pendingURL != target {
        closeIfInactive(document)
      }
    }

    await editor.waitUntilEditorReset()
    try Task.checkCancellation()

    guard !isClosing, request == selectionID, document.workspace === self else {
      throw CancellationError()
    }

    // As with standalone windows, a slow reset can finish after presentation
    if editor.pendingResetCount == 0 && !editor.lastResetSucceeded {
      throw CocoaError(.fileReadUnknown)
    }

    if editor !== currentEditor {
      if inNewTab, !reuseEmptyTab || currentEditor != nil || previewURL != nil {
        guard let window = view.window else {
          throw CancellationError()
        }

        return try await workspace.openTab(relativeTo: window) { tab in
          tab.takeEditor(editor, for: document)
          tab.activate(editor)
        }
      }

      try await prepareToSwitch(request: request)
    }

    guard document.workspace === self else {
      throw CancellationError()
    }

    let shouldFocus = pendingFocusURL == target
    activate(editor)

    if shouldFocus, view.window?.firstResponder === outline {
      editor.refreshEditFocus()
    }
  }

  func takeEditor(_ editor: EditorViewController, for document: EditorDocument) {
    document.workspace?.removeMember(document)
    editors.append(editor)
    document.workspace = self
  }

  func closeIfInactive(_ member: EditorDocument) {
    guard member.workspace === self,
          currentEditor?.document !== member, !member.needsWorkspaceReview else {
      return
    }

    member.close()
  }
}
