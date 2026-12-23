//
//  WorkspaceDocumentTests.swift
//  MarkEditMacTests
//
//  Created by cyan on 12/20/26.
//

import AppKit
import AppKitExtensions
import MarkEditKit
import QuickLookUI
import XCTest
@testable import MarkEdit

extension EditorDocumentTests {
  func testWorkspaceLinkSavesAndClosesPreviousFile() async throws {
    try await withWorkspace { tab, folder in
      let first = folder.appending(path: "Notes.md")
      let second = folder.appending(path: "Second.md")
      let window = try XCTUnwrap(tab.view.window)
      window.makeFirstResponder(tab.outline)
      tab.outline.selectRowIndexes(IndexSet(integer: 2), byExtendingSelection: false)
      try await waitForWorkspace { tab.visibleURL == first }
      XCTAssertIdentical(window.firstResponder, tab.outline)

      let editor = try await editCurrentFile(in: tab)
      EditorModuleCore(delegate: editor).notifyLinkClicked(link: "Second.md")
      try await waitForWorkspace { tab.visibleURL == second }

      XCTAssertIdentical(window.activeEditor, tab.currentEditor)
      XCTAssertNil(NSDocumentController.shared.document(for: first))
      XCTAssertEqual(try String(contentsOf: first, encoding: .utf8), "!Notes.md")
    }
  }

  func testWorkspaceRapidSelectionReleasesSupersededEditors() async throws {
    try await withWorkspace { tab, folder in
      let first = folder.appending(path: "Notes.md")
      let second = folder.appending(path: "Second.md")
      try await tab.openMember(at: first)
      weak let contentController = tab.currentEditor?.webView.configuration.userContentController
      XCTAssertNotNil(contentController)

      tab.selectFile(second)
      tab.selectFile(first)
      try await tab.openMember(at: second)
      try await waitForWorkspace { contentController == nil }
      XCTAssertEqual(tab.visibleURL, second)
      XCTAssertNil(NSDocumentController.shared.document(for: first))
    }
  }

  func testWorkspaceRetainsUnsavedFileUntilSaveAll() async throws {
    try await withWorkspace(confirmChanges: true) { tab, folder in
      let first = folder.appending(path: "Notes.md")
      let second = folder.appending(path: "Second.md")
      let window = try XCTUnwrap(tab.view.window)
      try await tab.openMember(at: first)
      let editor = try await editCurrentFile(in: tab)

      try await tab.openMember(at: second)
      XCTAssertNil(window.attachedSheet)
      XCTAssertTrue(window.isDocumentEdited)
      XCTAssertEqual(try String(contentsOf: first, encoding: .utf8), "Notes.md")

      try await tab.openMember(at: first)
      XCTAssertIdentical(tab.currentEditor, editor)
      let canUndo = await editor.document?.canUndo
      XCTAssertTrue(try XCTUnwrap(canUndo))

      try await tab.openMember(at: second)
      NSDocumentController.shared.saveAllDocuments(nil)
      try await waitForWorkspace { NSDocumentController.shared.document(for: first) == nil }
      XCTAssertFalse(window.isDocumentEdited)
      XCTAssertEqual(try String(contentsOf: first, encoding: .utf8), "!Notes.md")
    }
  }

  func testWorkspaceKeepsEditsMadeDuringAutosave() async throws {
    for column in [80, 1200] {
      try await withWorkspace(confirmChanges: true) { tab, folder in
        let file = folder.appending(path: "Notes.md")
        let original = String(repeating: "a", count: column)
        try Data(original.utf8).write(to: file)
        try await tab.openMember(at: file)

        let editor = try await editCurrentFile(in: tab)
        let member = try XCTUnwrap(editor.document)
        let snapshot = await member.synchronizeText()
        XCTAssertEqual(snapshot, "!" + original)

        let saved = expectation(description: "Autosave completes")
        member.autosave(withImplicitCancellability: false) { error in
          XCTAssertNil(error)
          saved.fulfill()
        }

        // The long line delays the edit notification until after the save finishes
        _ = try await editor.webView.evaluateJavaScript("""
          const end = window.editor.state.doc.length;
          window.editor.dispatch({changes: {from: end, insert: "Z"}, selection: {anchor: end + 1}});
          void 0;
          """)

        await fulfillment(of: [saved], timeout: 5)
        try await tab.openMember(at: folder.appending(path: "Second.md"))
        try await tab.openMember(at: file)

        let returned = try XCTUnwrap(tab.currentEditor)
        let text = try await returned.bridge.core.getEditorText()
        XCTAssertEqual(text, "!" + original + "Z")
      }
    }
  }

  func testWorkspaceKeepsEditorWhenVerificationFails() async throws {
    try await withWorkspace(confirmChanges: true) { tab, folder in
      let file = folder.appending(path: "Notes.md")
      try await tab.openMember(at: file)

      let editor = try await editCurrentFile(in: tab)
      let member = try XCTUnwrap(editor.document)
      _ = await member.synchronizeText()
      _ = try await editor.webView.evaluateJavaScript("""
        window.webModules.core.getEditorText = () => { throw new Error("Test verification failure"); };
        void 0;
        """)

      try await member.autosave(withImplicitCancellability: false)
      try await tab.openMember(at: folder.appending(path: "Second.md"))
      XCTAssertIdentical(member.workspace, tab)
      XCTAssertTrue(member.isDocumentEdited)
    }
  }

  func testWorkspaceAutosaveDoesNotMarkANewerEditClean() async throws {
    try await withWorkspace(confirmChanges: true) { tab, folder in
      let file = folder.appending(path: "Notes.md")
      try await tab.openMember(at: file)

      let editor = try await editCurrentFile(in: tab)
      let document = try XCTUnwrap(editor.document)
      let newerText = try await editor.bridge.core.getEditorText()

      // Deliver the newer snapshot after AppKit writes the file but before the save completion
      let observation = document.observe(\.fileModificationDate) { document, _ in
        guard Thread.isMainThread else {
          return XCTFail("File date updated off main")
        }

        MainActor.assumeIsolated {
          document.isOutdated = true
          document.updateChangeCount(.changeDone)
          document.stringValue = newerText
          document.isOutdated = false
        }
      }

      try await document.save(to: file, ofType: XCTUnwrap(document.fileType), for: .autosaveInPlaceOperation)
      observation.invalidate()
      await document.waitForWorkspaceSave()
      XCTAssertEqual(document.stringValue, newerText)
      XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "Notes.md")

      editor.bridge.history.undo()
      try await waitForWorkspace { !document.isDocumentEdited }
      editor.bridge.history.redo()
      try await waitForWorkspace { document.isDocumentEdited }
      let text = try await editor.bridge.core.getEditorText()
      XCTAssertEqual(text, "!Notes.md")
    }
  }

  func testWorkspaceSaveAsOutsidePreservesEditorAndUndo() async throws {
    try await withWorkspace { tab, folder in
      let destination = tab.root.url.deletingLastPathComponent().appending(path: "\(UUID().uuidString).md")
      defer { try? FileManager.default.removeItem(at: destination) }

      try await tab.openMember(at: folder.appending(path: "Notes.md"))
      let editor = try await editCurrentFile(in: tab)
      let document = try XCTUnwrap(editor.document)
      defer { document.close() }

      try await document.autosave(withImplicitCancellability: false)
      try await document.save(to: destination, ofType: try XCTUnwrap(document.fileType), for: .saveAsOperation)
      try await waitForWorkspace { document.workspace == nil && document.windowForSheet?.isVisible == true }

      XCTAssertIdentical(document.windowForSheet?.activeEditor, editor)
      XCTAssertNil(editor.view.layerBackgroundColor)
      XCTAssertNil(tab.currentEditor)
      XCTAssertEqual(try String(contentsOf: destination, encoding: .utf8), "!Notes.md")
      let canUndo = await document.canUndo
      XCTAssertTrue(canUndo)
    }
  }
}

// MARK: - Tabs

extension EditorDocumentTests {
  func testNewTabKeepsWorkspaceWithoutCreatingAnUntitledFile() async throws {
    try await withWorkspace { tab, folder in
      let window = try XCTUnwrap(tab.view.window)
      try await tab.openMember(at: folder.appending(path: "Notes.md"))
      XCTAssertTrue(window.tryToPerform(#selector(EditorWindowController.createNewTab(_:)), with: nil))
      try await waitForWorkspace { window.tabbedWindows?.count == 2 }

      let other = try XCTUnwrap(window.tabGroup?.selectedWindow?.contentViewController as? WorkspaceViewController)
      XCTAssertIdentical(other.document, tab.document)
      XCTAssertNil(other.currentEditor)
      XCTAssertTrue(NSDocumentController.shared.editorDocuments.allSatisfy { $0.fileURL != nil })
    }
  }

  func testWorkspaceReusesEditedTabAndClosesOnlyItsFile() async throws {
    try await withWorkspace { tab, folder in
      let window = try XCTUnwrap(tab.view.window)
      let second = folder.appending(path: "Second.md")
      try await tab.openMember(at: folder.appending(path: "Notes.md"))
      let original = try XCTUnwrap(tab.currentEditor)
      try await tab.openMember(at: second, inNewTab: true)
      let group = try XCTUnwrap(window.tabGroup)
      let sibling = try XCTUnwrap(group.selectedWindow)
      let other = try XCTUnwrap(sibling.contentViewController as? WorkspaceViewController)
      let edited = try await editCurrentFile(in: other)

      group.selectedWindow = window
      try await waitForWorkspace { tab.document?.isDocumentEdited == false }

      let menu = NSMenu()
      tab.addOpenItems(for: WorkspaceNode(url: second, kind: .document), to: menu)
      XCTAssertEqual(menu.items.map(\.title), [Localized.Workspace.switchToTab])

      try await tab.openMember(at: second)
      try await waitForWorkspace { group.selectedWindow === sibling && other.document?.isDocumentEdited == true }
      XCTAssertIdentical(sibling.activeEditor, edited)

      sibling.performClose(nil)
      try await waitForWorkspace { NSDocumentController.shared.document(for: second) == nil }
      XCTAssertEqual(try String(contentsOf: second, encoding: .utf8), "!Second.md")
      XCTAssertIdentical(window.activeEditor, original)
    }
  }

  func testWorkspacePreviewOpensInItsOwnTabAndSwitchesBackToIt() async throws {
    try await withWorkspace { tab, folder in
      let image = folder.appending(path: "Photo.tiff")
      try XCTUnwrap(NSApp.applicationIconImage.tiffRepresentation).write(to: image)
      try await tab.openMember(at: folder.appending(path: "Notes.md"))
      let editor = try await editCurrentFile(in: tab)
      let window = try XCTUnwrap(tab.view.window)
      let node = WorkspaceNode(url: image, kind: .asset)

      let menu = NSMenu()
      tab.addOpenItems(for: node, to: menu)
      XCTAssertNil(menu.item(withTitle: Localized.Workspace.openInNewWindow))
      let open = try XCTUnwrap(menu.item(withTitle: Localized.Workspace.openInNewTab))
      menu.performActionForItem(at: menu.index(of: open))

      try await waitForWorkspace { window.tabbedWindows?.count == 2 }
      let group = try XCTUnwrap(window.tabGroup)
      let preview = try XCTUnwrap(tab.document?.tabs.first { $0 !== tab })
      XCTAssertEqual(preview.previewView?.previewItem?.previewItemURL, image)
      XCTAssertIdentical(tab.currentEditor, editor)

      group.selectedWindow = window
      menu.removeAllItems()
      tab.addOpenItems(for: node, to: menu)

      let activate = try XCTUnwrap(menu.item(withTitle: Localized.Workspace.switchToTab))
      menu.performActionForItem(at: menu.index(of: activate))
      XCTAssertIdentical(group.selectedWindow, preview.view.window)
      XCTAssertEqual(group.windows.count, 2)
    }
  }

  func testWorkspaceOpenActionsFollowFileIntoStandaloneWindow() async throws {
    try await withWorkspace { tab, folder in
      let node = WorkspaceNode(url: folder.appending(path: "Notes.md"), kind: .document)
      try await tab.openMember(at: node.url)
      let document = try XCTUnwrap(tab.currentEditor?.document)
      let menu = NSMenu()
      tab.addOpenItems(for: node, to: menu)
      XCTAssertEqual(menu.items.map(\.title), [Localized.Workspace.openInNewWindow])

      try await tab.openItem(node, target: .window)
      defer { document.close() }
      menu.removeAllItems()
      tab.addOpenItems(for: node, to: menu)
      XCTAssertEqual(menu.items.map(\.title), [Localized.Workspace.bringWindowToFront])
    }
  }

  func testWorkspaceTransfersHiddenEditorForExplicitTargets() async throws {
    try await withWorkspace(confirmChanges: true) { tab, folder in
      let node = WorkspaceNode(url: folder.appending(path: "Notes.md"), kind: .document)
      let second = folder.appending(path: "Second.md")
      try await tab.openMember(at: node.url)
      let editor = try await editCurrentFile(in: tab)
      try await tab.openMember(at: second)

      let workspace = try XCTUnwrap(tab.document)
      try await workspace.openTab(relativeTo: XCTUnwrap(tab.view.window))
      let other = try XCTUnwrap(workspace.tabs.first { $0 !== tab })
      try await other.openItem(node, target: .tab)
      XCTAssertIdentical(other.currentEditor, editor)
      XCTAssertEqual(tab.visibleURL, second)

      other.activate(nil)
      let third = folder.appending(path: "Third.md")
      try Data("Third".utf8).write(to: third)
      other.selectFile(third)

      try await tab.openItem(node, target: .window)
      let document = try XCTUnwrap(editor.document)
      defer { document.close() }
      try await waitForWorkspace {
        other.visibleURL == third
      }

      XCTAssertNil(document.workspace)
      XCTAssertIdentical(document.windowForSheet?.activeEditor, editor)
      XCTAssertTrue(document.isDocumentEdited)
    }
  }
}

// MARK: - Sidebar

extension EditorDocumentTests {
  func testWorkspaceSidebarDoesNotForwardUndoOrRedoToEditor() async throws {
    try await withWorkspace { tab, folder in
      try await tab.openMember(at: folder.appending(path: "Notes.md"))
      let editor = try XCTUnwrap(tab.currentEditor)
      let window = try XCTUnwrap(tab.view.window)
      XCTAssertTrue(window.makeFirstResponder(tab.outline))

      for action in ["undo:", "redo:"] {
        let target = tab.supplementalTarget(forAction: NSSelectorFromString(action), sender: nil)
        XCTAssertNotIdentical(target as? EditorViewController, editor)
      }

      let saveTarget = tab.supplementalTarget(forAction: #selector(NSDocument.save(_:)), sender: nil)
      XCTAssertIdentical(saveTarget as? EditorDocument, editor.document)
    }
  }

  func testWorkspaceDoubleClickFocusesOnlyTheRequestedFile() async throws {
    try await withWorkspace { tab, folder in
      let outline = tab.outline
      let window = try XCTUnwrap(outline.window)
      let doubleClick = try XCTUnwrap(outline.doubleAction)
      window.makeFirstResponder(outline)

      // Deliver both clicks before the asynchronous open can finish
      outline.selectRowIndexes(IndexSet(integer: 2), byExtendingSelection: false)
      outline.sendAction(doubleClick, to: outline.target)
      try await waitForWorkspace { tab.visibleURL == folder.appending(path: "Notes.md") }
      let editor = try XCTUnwrap(tab.currentEditor)
      XCTAssertIdentical(window.firstResponder, editor.webView)

      // Let WebKit finish the first focus request before moving focus back to the sidebar
      try await waitForWorkspace { editor.pendingResetCount == 0 }
      let focused = try await editor.webView.evaluateJavaScript("document.activeElement === window.editor.contentDOM")
      XCTAssertEqual(focused as? Bool, true)

      window.makeFirstResponder(outline)
      outline.selectRowIndexes(IndexSet(integer: 3), byExtendingSelection: false)
      outline.sendAction(doubleClick, to: outline.target)
      outline.selectRowIndexes(IndexSet(integer: 1), byExtendingSelection: false)
      outline.selectRowIndexes(IndexSet(integer: 3), byExtendingSelection: false)
      try await waitForWorkspace { tab.visibleURL == folder.appending(path: "Second.md") }
      XCTAssertIdentical(window.firstResponder, outline)
    }
  }

  func testWorkspaceNewFileUsesPreferredExtension() async throws {
    let original = AppPreferences.General.newFilenameExtension
    AppPreferences.General.newFilenameExtension = .txt
    defer { AppPreferences.General.newFilenameExtension = original }

    try await withWorkspace { tab, folder in
      let url = try await tab.createItem(in: folder, isFolder: false)
      XCTAssertEqual(url.pathExtension, "txt")
    }
  }

  func testWorkspaceRestoresSidebarControlsWhenShowingLegacyToolbar() async throws {
    try await withWorkspace { tab, folder in
      try await tab.openMember(at: folder.appending(path: "Notes.md"))
      let window = try XCTUnwrap(tab.view.window as? EditorWindow)
      let toolbar = try XCTUnwrap(window.toolbar)
      window.toolbarMode = .hidden
      toolbar.itemIdentifiers = [.toggleBold]
      window.toolbarMode = .normal
      XCTAssertEqual(window.toolbar?.itemIdentifiers, WorkspaceViewController.sidebarItems + [.toggleBold])
    }
  }

  func testWorkspaceNewFolderCanCancelRename() async throws {
    try await withWorkspace { tab, folder in
      let url = try await tab.createItem(in: folder, isFolder: true)
      let parent = try XCTUnwrap(tab.outline.item(atRow: 1) as? WorkspaceNode)
      tab.reveal(url, rename: true)
      tab.loadChildren(of: parent)
      try await waitForWorkspace { tab.view.window?.firstResponder is NSTextView }

      let editor = try XCTUnwrap(tab.view.window?.firstResponder as? NSTextView)
      let field = try XCTUnwrap(editor.delegate as? NSTextField)
      editor.insertText("Changed", replacementRange: editor.selectedRange())
      editor.doCommand(by: #selector(NSResponder.cancelOperation(_:)))

      XCTAssertIdentical(tab.view.window?.firstResponder, tab.outline)
      XCTAssertEqual(field.stringValue, url.lastPathComponent)
    }
  }

  func testWorkspaceRenameKeepsSymlinkSelectedInsteadOfTarget() async throws {
    try await withWorkspace { tab, folder in
      let link = folder.appending(path: "Link.md")
      try FileManager.default.createSymbolicLink(at: link, withDestinationURL: folder.appending(path: "Notes.md"))
      tab.refresh()

      let outline = tab.outline
      try await waitForWorkspace { outline.numberOfRows == 5 }

      let node = try XCTUnwrap(outline.item(atRow: 2) as? WorkspaceNode)
      outline.selectRowIndexes(IndexSet(integer: 2), byExtendingSelection: false)
      try await waitForWorkspace { tab.previewURL == node.url }

      tab.reveal(node.url, rename: true)
      let editor = try XCTUnwrap(outline.window?.firstResponder as? NSTextView)
      editor.insertText("Shortcut", replacementRange: editor.selectedRange())
      editor.insertNewline(nil)

      let renamed = folder.appending(path: "Shortcut.md")
      try await waitForWorkspace {
        (outline.item(atRow: 4) as? WorkspaceNode)?.url.lastPathComponent == renamed.lastPathComponent
      }

      XCTAssertEqual(
        (outline.item(atRow: outline.selectedRow) as? WorkspaceNode)?.url.lastPathComponent,
        renamed.lastPathComponent
      )
    }
  }

  func testWorkspaceRefreshPreservesNestedSelectionWithoutReexpandingFolders() async throws {
    try await withWorkspace { tab, folder in
      let outline = tab.outline
      try await tab.openMember(at: folder.appending(path: "Notes.md"))
      let expanded = XCTNSNotificationExpectation(name: NSOutlineView.itemWillExpandNotification, object: outline)
      expanded.isInverted = true

      try Data().write(to: folder.appending(path: "Before.md"))
      tab.refresh()
      try await waitForWorkspace { outline.selectedRow == 3 }
      outline.collapseItem(outline.item(atRow: 1))
      tab.refresh()
      await fulfillment(of: [expanded], timeout: 0.5)
      XCTAssertEqual(outline.numberOfRows, 2)
    }
  }

  func testWorkspaceDropInsertsLinkInCurrentEditor() async throws {
    try await withWorkspace { tab, folder in
      try await tab.openMember(at: folder.appending(path: "Notes.md"))
      let editor = try XCTUnwrap(tab.currentEditor)
      let outline = tab.outline

      let node = try XCTUnwrap(outline.item(atRow: 3) as? WorkspaceNode)
      let file = try XCTUnwrap(tab.outlineView(outline, pasteboardWriterForItem: node) as? NSURL)

      let webView = try XCTUnwrap(editor.webView as? EditorWebView)
      editor.editorWebView(webView, didDrop: [file as URL])
      try await waitForWorkspace { editor.document?.isOutdated == true }
      let text = try await editor.bridge.core.getEditorText()
      XCTAssertEqual(text, "[Second.md](Second.md)Notes.md")
      XCTAssertIdentical(tab.currentEditor, editor)
      XCTAssertEqual(outline.selectedRow, 2)
    }
  }

  func testWorkspaceRenameDoesNotReplaceAnotherOpenFile() async throws {
    try await withWorkspace { tab, folder in
      let source = folder.appending(path: "Notes.md")
      let existing = folder.appending(path: "Second.md")
      try await tab.openMember(at: source)
      let original = try XCTUnwrap(tab.currentEditor?.document)
      try await tab.openMember(at: existing, inNewTab: true)

      do {
        _ = try await tab.renameItem(source, to: existing.lastPathComponent)
        XCTFail("Rename replaced a different document")
      } catch let error as CocoaError {
        XCTAssertEqual(error.code, .fileWriteFileExists)
      }

      XCTAssertEqual(original.fileURL, source)
      XCTAssertEqual(try String(contentsOf: source, encoding: .utf8), "Notes.md")
      XCTAssertEqual(try String(contentsOf: existing, encoding: .utf8), "Second.md")
      XCTAssertNotNil(NSDocumentController.shared.document(for: existing))
    }
  }

  func testWorkspaceMoveWaitsForOutstandingFileAccess() async throws {
    try await withWorkspace { tab, folder in
      let source = folder.appending(path: "Notes.md")
      try await tab.openMember(at: source)
      let member = try XCTUnwrap(tab.currentEditor?.document)
      let finished = expectation(description: "Outstanding write")

      member.performAsynchronousFileAccess { finish in
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
          do {
            try Data("Latest".utf8).write(to: source, options: .atomic)
          } catch {
            XCTFail("Write failed: \(error)")
          }

          finish()
          finished.fulfill()
        }
      }

      let destination = try await tab.renameItem(source, to: "Moved.md")
      await fulfillment(of: [finished], timeout: 3)
      XCTAssertEqual(member.fileURL?.resolvingSymlinksInPath(), destination.resolvingSymlinksInPath())
      XCTAssertFalse(FileManager.default.fileExists(atPath: source.path))
      XCTAssertEqual(try String(contentsOf: destination, encoding: .utf8), "Latest")
    }
  }

  func testWorkspaceMoveKeepsLiveEditsWithoutReplacingExistingFile() async throws {
    try await withWorkspace { tab, folder in
      let source = folder.appending(path: "Notes.md")
      let existing = tab.root.url.appending(path: "Notes.md")
      let moved = tab.root.url.appending(path: "Notes 2.md")
      try Data("existing".utf8).write(to: existing)
      try await tab.openMember(at: source)
      let editor = try await editCurrentFile(in: tab)

      let drop = try XCTUnwrap(
        WorkspaceDrop(urls: [source], into: tab.root.url, root: tab.root.url, operation: .move)
      )

      try await tab.transferItems(drop)
      try await editor.document?.autosave(withImplicitCancellability: false)

      XCTAssertIdentical(tab.currentEditor, editor)
      XCTAssertEqual(try String(contentsOf: existing, encoding: .utf8), "existing")
      XCTAssertEqual(try String(contentsOf: moved, encoding: .utf8), "!Notes.md")
    }
  }

  func testWorkspaceCopyIncludesPendingEditsWithoutReplacingExistingFile() async throws {
    try await withWorkspace(confirmChanges: true) { source, folder in
      try await withWorkspace { destination, target in
        let file = folder.appending(path: "Notes.md")
        try await source.openMember(at: file)
        let editor = try await editCurrentFile(in: source)

        let drop = try XCTUnwrap(
          WorkspaceDrop(urls: [file], into: target, root: destination.root.url, operation: .copy)
        )

        try await destination.transferItems(drop)
        XCTAssertIdentical(source.currentEditor, editor)
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "Notes.md")
        XCTAssertEqual(editor.document?.isDocumentEdited, true)
        XCTAssertEqual(try String(contentsOf: target.appending(path: "Notes.md"), encoding: .utf8), "Notes.md")
        XCTAssertEqual(try String(contentsOf: target.appending(path: "Notes 2.md"), encoding: .utf8), "!Notes.md")
      }
    }
  }

  func testWorkspaceFolderDuplicateIncludesLiveEditsButNotTemporaryBackups() async throws {
    try await withWorkspace(confirmChanges: true) { tab, folder in
      try await tab.openMember(at: folder.appending(path: "Notes.md"))
      _ = try await editCurrentFile(in: tab)
      try await tab.openMember(at: folder.appending(path: "Second.md"), inNewTab: true)
      let sibling = try XCTUnwrap(tab.document?.tabs.first { $0 !== tab })
      _ = try await editCurrentFile(in: sibling)
      try Data("Keep me".utf8).write(to: folder.appending(path: "Notes~.md"))

      let copies = try await tab.duplicateItems([folder])
      let copy = try XCTUnwrap(copies[folder])
      XCTAssertEqual(try String(contentsOf: folder.appending(path: "Notes.md"), encoding: .utf8), "Notes.md")
      XCTAssertEqual(
        try FileManager.default.contentsOfDirectory(atPath: copy.path).sorted(),
        ["Notes.md", "Notes~.md", "Second.md"]
      )

      XCTAssertEqual(try String(contentsOf: copy.appending(path: "Notes.md"), encoding: .utf8), "!Notes.md")
      XCTAssertEqual(try String(contentsOf: copy.appending(path: "Second.md"), encoding: .utf8), "!Second.md")
      XCTAssertEqual(try String(contentsOf: copy.appending(path: "Notes~.md"), encoding: .utf8), "Keep me")
    }
  }

  func testWorkspacePreviewFollowsExternalMoveAndDeletion() async throws {
    try await withWorkspace { tab, folder in
      let image = tab.root.url.appending(path: "Photo.tiff")
      let moved = folder.appending(path: "Renamed.tiff")
      try XCTUnwrap(NSApp.applicationIconImage.tiffRepresentation).write(to: image)
      tab.selectFile(image, preview: true)
      try await waitForWorkspace { tab.previewURL == image }

      try FileManager.default.moveItem(at: image, to: moved)
      try await waitForWorkspace { tab.previewView?.previewItem?.previewItemURL == moved }
      XCTAssertEqual(tab.view.window?.representedURL, moved)

      try FileManager.default.removeItem(at: moved)
      try await waitForWorkspace { tab.previewView == nil }
      XCTAssertEqual(tab.view.window?.representedURL, tab.root.url)
    }
  }
}

// MARK: - Private

private extension EditorDocumentTests {
  func withWorkspace(
    confirmChanges: Bool = false,
    _ action: (WorkspaceViewController, URL) async throws -> Void
  ) async throws {
    let preferences = ApplicationEnvironment.preferences
    let original = preferences.persistentDomain(forName: ApplicationEnvironment.testIdentifier)?[NSCloseAlwaysConfirmsChanges]

    if confirmChanges {
      preferences.set(true, forKey: NSCloseAlwaysConfirmsChanges)
    }

    defer {
      if confirmChanges {
        preferences.set(original, forKey: NSCloseAlwaysConfirmsChanges)
      }
    }

    let root = ApplicationEnvironment.documentsDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    let folder = root.appending(path: "Docs/Chapter", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }

    for name in ["Notes.md", "Second.md"] {
      try Data(name.utf8).write(to: folder.appending(path: name))
    }

    let (document, _) = try await NSDocumentController.shared.openDocument(withContentsOf: root, display: false)
    defer { document.close() }

    document.makeWindowControllers()
    document.showWindows()

    let tab = try XCTUnwrap(document.windowForSheet?.contentViewController as? WorkspaceViewController)
    let outline = tab.outline
    try await waitForWorkspace { outline.numberOfRows == 1 }
    outline.expandItem(try XCTUnwrap(outline.item(atRow: 0)))
    try await waitForWorkspace { outline.numberOfRows == 2 }
    outline.expandItem(try XCTUnwrap(outline.item(atRow: 1)))
    try await waitForWorkspace { outline.numberOfRows == 4 }
    try await action(tab, folder)
  }

  func editCurrentFile(in tab: WorkspaceViewController) async throws -> EditorViewController {
    let editor = try XCTUnwrap(tab.currentEditor)
    try await waitForWorkspace { editor.pendingResetCount == 0 }
    editor.prependTextContent("!")
    try await waitForWorkspace { editor.document?.isOutdated == true }
    return editor
  }

  func waitForWorkspace(file: StaticString = #filePath, line: UInt = #line, _ condition: () -> Bool) async throws {
    let deadline = ContinuousClock.now + .seconds(4)
    while !condition(), ContinuousClock.now < deadline {
      try await Task.sleep(for: .milliseconds(10))
    }

    XCTAssertTrue(condition(), file: file, line: line)
  }
}
