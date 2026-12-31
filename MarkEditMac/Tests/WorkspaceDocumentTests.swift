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
  func testTextBundleOpensBodyAndPreservesOtherFiles() async throws {
    try await withWorkspace { parent, folder in
      let bundle = folder.appending(path: "Article.textbundle", directoryHint: .isDirectory)
      let body = bundle.appending(path: "text.md")
      try FileManager.default.createDirectory(at: bundle, withIntermediateDirectories: false)
      try Data().write(to: body)

      let source = folder.appending(path: "photo.tiff")
      let bytes = try XCTUnwrap(NSApp.applicationIconImage.tiffRepresentation)
      try bytes.write(to: source)
      let extras = ["info.json", "text.html", "custom.data"]
      for name in extras {
        try Data(name.utf8).write(to: bundle.appending(path: name))
      }

      let link = folder.appending(path: "article.txt")
      try FileManager.default.createSymbolicLink(at: link, withDestinationURL: bundle)
      let controller = try XCTUnwrap(NSDocumentController.shared as? AppDocumentController)
      try await controller.openDocument(at: URL(filePath: link.path), target: .window, relativeTo: nil)
      let workspace = try XCTUnwrap(controller.document(for: bundle) as? WorkspaceDocument)
      defer { workspace.close() }
      workspace.makeWindowControllers()
      workspace.showWindows()

      let tab = try XCTUnwrap(workspace.tabs.first)
      XCTAssertNotIdentical(tab.view.window?.firstResponder, tab.outline)
      try await waitForWorkspace { tab.visibleURL == body && tab.currentEditor?.pendingResetCount == 0 }

      let editor = try XCTUnwrap(tab.currentEditor)
      XCTAssertIdentical(tab.view.window?.firstResponder, editor.webView)
      editor.editorWebView(try XCTUnwrap(editor.webView as? EditorWebView), didDrop: [source])
      try await waitForWorkspace { editor.document?.isOutdated == true }

      let image = bundle.appending(path: "assets/photo.tiff")
      tab.selectFile(image, preview: true)

      try await waitForWorkspace { tab.previewView?.previewItem?.previewItemURL == image }
      XCTAssertEqual(try String(contentsOf: body, encoding: .utf8), "![photo.tiff](assets/photo.tiff)")
      XCTAssertEqual(try Data(contentsOf: image), bytes)

      for name in extras {
        XCTAssertEqual(try Data(contentsOf: bundle.appending(path: name)), Data(name.utf8))
      }

      let items = try await WorkspaceNode.contents(at: folder, showHidden: false)
      XCTAssertEqual(items.first { $0.url.standardizedFileURL == bundle }?.kind, .folder)
      XCTAssertNil(parent.visibleURL)

      try await parent.openMember(at: body)
      XCTAssertEqual(parent.visibleURL, body)
    }
  }

  func testReopenClosedWorkspaceTabAndFolder() async throws {
    try await withWorkspace { tab, folder in
      let workspace = try XCTUnwrap(tab.document)
      let first = folder.appending(path: "Notes.md")
      let second = folder.appending(path: "Second.md")
      try await tab.openMember(at: second)
      try await tab.openMember(at: first, inNewTab: true)

      let sibling = try XCTUnwrap(workspace.tabs.first { $0 !== tab }?.view.window)
      sibling.performClose(nil)
      try await waitForWorkspace { workspace.tabs.count == 1 }

      let renamed = folder.appending(path: "Renamed.md")
      try FileManager.default.moveItem(at: first, to: renamed)
      try XCTUnwrap(NSApp.appDelegate).reopenClosedTab(nil)
      try await waitForWorkspace { workspace.tabs.contains { $0.visibleURL == renamed } }
      XCTAssertEqual(tab.visibleURL, second)

      workspace.close()
      XCTAssertEqual(EditorClosedTabHistory.shared.pop()?.url.standardizedFileURL, tab.root.url.standardizedFileURL)
      XCTAssertFalse(EditorClosedTabHistory.shared.hasEntries)
    }
  }

  func testWorkspaceCloseReviewKeepsOriginalFile() async throws {
    try await withWorkspace(confirmChanges: true) { tab, folder in
      let workspace = try XCTUnwrap(tab.document)
      let window = try XCTUnwrap(tab.view.window)
      let visible = folder.appending(path: "Second.md")
      try await tab.openMember(at: folder.appending(path: "Notes.md"))
      _ = try await editCurrentFile(in: tab)
      try await tab.openMember(at: visible)
      try await workspace.openTab(relativeTo: window)
      window.performClose(nil)

      try await waitForWorkspace {
        window.attachedSheet != nil || workspace.tabs.count == 1
      }

      if let sheet = window.attachedSheet {
        try XCTUnwrap(sheet.defaultButtonCell?.controlView as? NSButton).performClick(nil)
        try await waitForWorkspace { workspace.tabs.count == 1 }
      }

      XCTAssertEqual(EditorClosedTabHistory.shared.pop()?.url.standardizedFileURL, visible.standardizedFileURL)
    }
  }

  func testRapidWorkspaceReopens() async throws {
    try await withWorkspace { tab, folder in
      let delegate = try XCTUnwrap(NSApp.appDelegate)
      let workspace = try XCTUnwrap(tab.document)
      let urls = ["Notes.md", "Second.md"].map { folder.appending(path: $0) }
      for url in urls {
        EditorClosedTabHistory.shared.push(url, workspace: workspace)
      }

      delegate.reopenClosedTab(nil)
      delegate.reopenClosedTab(nil)
      try await waitForWorkspace { tab.view.window?.tabbedWindows?.count == 3 }
      XCTAssertEqual(Set(workspace.tabs.compactMap(\.visibleURL)), Set(urls))
    }
  }

  func testQuickSearchOpensWorkspaceFilesInPlaceAndFoldersSeparately() async throws {
    try await withWorkspace { tab, folder in
      let controller = try XCTUnwrap(NSDocumentController.shared as? AppDocumentController)
      let window = try XCTUnwrap(tab.view.window)
      let file = folder.appending(path: "Notes.md")
      XCTAssertTrue(window.makeFirstResponder(tab.outline))

      try await controller.openDocument(at: file, target: .automatic, relativeTo: window)
      XCTAssertEqual(tab.visibleURL, file)
      XCTAssertIdentical(window.firstResponder, tab.currentEditor?.webView)

      try await controller.openDocument(at: folder, target: .automatic, relativeTo: window)
      let nested = try XCTUnwrap(controller.document(for: folder) as? WorkspaceDocument)
      defer { nested.close() }
      XCTAssertNotIdentical(nested, tab.document)
      XCTAssertEqual(tab.visibleURL, file)
    }
  }

  func testWorkspaceHistoryNavigation() async throws {
    try await withWorkspace(confirmChanges: true) { tab, folder in
      let notes = folder.appending(path: "Notes.md")
      let second = folder.appending(path: "Second.md")
      let third = folder.appending(path: "Third.md")
      try Data("Third".utf8).write(to: third)

      try await tab.openMember(at: notes)
      let editor = try await editCurrentFile(in: tab)
      try await tab.openMember(at: second)
      try await tab.openMember(at: third)

      let back = try tab.historyButton(.goBack)
      XCTAssertTrue(back.isEnabled)
      XCTAssertFalse(try tab.historyButton(.goForward).isEnabled)

      back.menu.delegate?.menuNeedsUpdate?(back.menu)
      XCTAssertEqual(back.menu.items.map(\.title), ["Second.md", "Notes.md"])
      XCTAssertTrue(try XCTUnwrap(back.menu.items.last).performAction())

      try await waitForWorkspace { tab.visibleURL?.standardizedFileURL == notes.standardizedFileURL }
      XCTAssertIdentical(tab.currentEditor, editor)
      let text = try await editor.bridge.core.getEditorText()
      XCTAssertEqual(text, "!Notes.md")

      let forward = try tab.historyButton(.goForward)
      forward.menu.delegate?.menuNeedsUpdate?(forward.menu)
      XCTAssertEqual(forward.menu.items.map(\.title), ["Second.md", "Third.md"])

      try tab.navigateHistory(.goForward)
      try await waitForWorkspace { tab.visibleURL?.standardizedFileURL == second.standardizedFileURL }

      try await tab.openMember(at: notes)
      XCTAssertFalse(try tab.historyButton(.goForward).isEnabled)

      let previous = try tab.historyButton(.goBack)
      previous.menu.delegate?.menuNeedsUpdate?(previous.menu)
      XCTAssertEqual(previous.menu.items.map(\.title), ["Second.md", "Notes.md"])
    }
  }

  func testWorkspaceHistoryFollowsEarlierVisitsAfterReplacement() async throws {
    try await withWorkspace { tab, folder in
      let first = folder.appending(path: "Notes.md")
      let second = folder.appending(path: "Second.md")
      let moved = folder.appending(path: "Moved.md")
      try await tab.openMember(at: first)
      try await tab.openMember(at: second)
      try Data("replacement".utf8).write(to: first, options: .atomic)
      try await tab.openMember(at: first)
      try FileManager.default.moveItem(at: first, to: moved)

      let back = try tab.historyButton(.goBack)
      back.menu.delegate?.menuNeedsUpdate?(back.menu)
      XCTAssertEqual(back.menu.items.map(\.title), ["Second.md", "Moved.md"])
    }
  }

  func testWorkspaceHistoryIgnoresBackgroundWindowCompletion() async throws {
    try await withWorkspace { tab, folder in
      let workspace = try XCTUnwrap(tab.document)
      let window = try XCTUnwrap(tab.view.window)
      let first = folder.appending(path: "Notes.md")
      let second = folder.appending(path: "Second.md")
      let third = folder.appending(path: "Third.md")
      try Data().write(to: third)
      try await tab.openMember(at: first)
      try await tab.openMember(at: second, inNewTab: true)

      let group = try XCTUnwrap(window.tabGroup)
      let sibling = try XCTUnwrap(group.selectedWindow)
      let other = try XCTUnwrap(sibling.contentViewController as? WorkspaceViewController)
      group.removeWindow(sibling)
      workspace.didSelectTab(tab)

      // A background selection can finish after the detached window loses focus
      try await other.openMember(at: third)
      XCTAssertEqual(other.visibleURL, third)
      let back = try tab.historyButton(.goBack)
      back.menu.delegate?.menuNeedsUpdate?(back.menu)
      XCTAssertEqual(back.menu.items.map(\.title), ["Second.md", "Notes.md"])
    }
  }

  func testWorkspaceHistoryRecordsTabSwitchesButNotHistoryJumps() async throws {
    try await withWorkspace { tab, folder in
      let first = folder.appending(path: "Notes.md")
      let second = folder.appending(path: "Second.md")
      try await tab.openMember(at: first)
      try await tab.openMember(at: second, inNewTab: true)
      let window = try XCTUnwrap(tab.view.window)
      let group = try XCTUnwrap(window.tabGroup)
      let sibling = try XCTUnwrap(group.selectedWindow)
      let other = try XCTUnwrap(sibling.contentViewController as? WorkspaceViewController)
      let editor = try XCTUnwrap(other.currentEditor)

      group.selectedWindow = window
      try tab.navigateHistory(.goBack)
      try await waitForWorkspace { group.selectedWindow === sibling }
      XCTAssertIdentical(other.currentEditor, editor)
      XCTAssertTrue(try other.historyButton(.goForward).isEnabled)

      try other.navigateHistory(.goForward)
      try await waitForWorkspace { group.selectedWindow === window }
      XCTAssertFalse(try tab.historyButton(.goForward).isEnabled)
    }
  }

  func testWorkspaceHistoryCancelsPendingNavigationInAnotherTab() async throws {
    try await withWorkspace(confirmChanges: true) { tab, folder in
      let workspace = try XCTUnwrap(tab.document)
      let first = folder.appending(path: "Notes.md")
      let second = folder.appending(path: "Second.md")
      let third = folder.appending(path: "Third.md")
      let fourth = folder.appending(path: "Fourth.md")
      try Data().write(to: third)
      try Data().write(to: fourth)

      try await tab.openMember(at: first)
      let edited = try await editCurrentFile(in: tab)
      try await tab.openMember(at: second)
      try await tab.openMember(at: third, inNewTab: true)
      let other = try XCTUnwrap(workspace.tabs.first { $0 !== tab })
      try await other.openMember(at: fourth)
      try other.navigateHistory(.goBack)
      try await waitForWorkspace { other.visibleURL?.standardizedFileURL == third.standardizedFileURL }
      try FileManager.default.removeItem(at: fourth)
      XCTAssertTrue(try other.historyButton(.goForward).isEnabled)

      // The hidden editor's owner has accepted a jump, then Forward finds only a missing file
      let destination = try XCTUnwrap(workspace.history.destinations(forward: false, in: tab.root.url).last)
      tab.selectFile(first, historyID: destination.id)
      let request = tab.selectionID
      try other.navigateHistory(.goForward)
      XCTAssertNotEqual(tab.selectionID, request)
      XCTAssertFalse(try other.historyButton(.goForward).isEnabled)
      XCTAssertEqual(tab.visibleURL, second)

      // A sidebar selection must cancel the handoff before the new file finishes opening
      tab.selectFile(first, historyID: destination.id)
      other.selectFile(second)
      XCTAssertNil(tab.pendingHistoryID)

      // Retrying through the menu must reuse the hidden editor and keep the Forward branch
      let back = try other.historyButton(.goBack)
      back.menu.delegate?.menuNeedsUpdate?(back.menu)
      XCTAssertTrue(try XCTUnwrap(back.menu.items.last).performAction())

      let window = try XCTUnwrap(tab.view.window)
      try await waitForWorkspace { tab.currentEditor === edited && window.tabGroup?.selectedWindow === window }
      let text = try await edited.bridge.core.getEditorText()
      XCTAssertEqual(text, "!Notes.md")

      let forward = try tab.historyButton(.goForward)
      forward.menu.delegate?.menuNeedsUpdate?(forward.menu)
      XCTAssertEqual(forward.menu.items.map(\.title), ["Second.md", "Third.md"])
    }
  }

  func testWorkspaceHistoryReturnsToEmptyTabUntilItOpensAFile() async throws {
    try await withWorkspace { tab, folder in
      let window = try XCTUnwrap(tab.view.window)
      let workspace = try XCTUnwrap(tab.document)
      try await tab.openMember(at: folder.appending(path: "Notes.md"))
      try await workspace.openTab(relativeTo: window)

      let group = try XCTUnwrap(window.tabGroup)
      let empty = try XCTUnwrap(group.selectedWindow?.contentViewController as? WorkspaceViewController)
      let back = try empty.historyButton(.goBack)
      XCTAssertTrue(back.isEnabled)
      back.menu.delegate?.menuNeedsUpdate?(back.menu)
      XCTAssertEqual(back.menu.items.map(\.title), ["Notes.md"])

      try empty.navigateHistory(.goBack)
      try await waitForWorkspace { group.selectedWindow === window }
      XCTAssertNil(empty.visibleURL)

      let forward = try tab.historyButton(.goForward)
      XCTAssertTrue(forward.isEnabled)
      forward.menu.delegate?.menuNeedsUpdate?(forward.menu)

      let item = try XCTUnwrap(forward.menu.items.first)
      XCTAssertEqual(item.title, workspace.displayName)
      XCTAssertEqual(item.toolTip, tab.root.url.path)
      XCTAssertNotNil(item.image)

      try tab.navigateHistory(.goForward)
      try await waitForWorkspace { group.selectedWindow === empty.view.window }
      XCTAssertNil(empty.visibleURL)

      try await empty.openMember(at: folder.appending(path: "Second.md"))
      try empty.navigateHistory(.goBack)
      try await waitForWorkspace { group.selectedWindow === window }
      let updated = try tab.historyButton(.goForward)
      updated.menu.delegate?.menuNeedsUpdate?(updated.menu)
      XCTAssertEqual(updated.menu.items.map(\.title), ["Second.md"])
      XCTAssertEqual(empty.visibleURL?.lastPathComponent, "Second.md")
    }
  }

  func testWorkspaceHistorySkipsUnavailableFiles() async throws {
    try await withWorkspace { tab, folder in
      let first = folder.appending(path: "Notes.md")
      let second = folder.appending(path: "Second.md")
      let renamed = folder.appending(path: "Renamed.md")
      let removed = folder.appending(path: "Removed.md")
      let image = folder.appending(path: "Photo.tiff")
      try Data().write(to: removed)
      try XCTUnwrap(NSApp.applicationIconImage.tiffRepresentation).write(to: image)

      try await tab.openMember(at: first)
      try await tab.openMember(at: second)
      try await tab.openMember(at: removed)
      tab.selectFile(image, preview: true)
      try await waitForWorkspace { tab.previewURL == image }

      try FileManager.default.moveItem(at: first, to: renamed)
      try FileManager.default.removeItem(at: removed)

      let package = folder.appending(path: "Example.app/Contents", directoryHint: .isDirectory)
      try FileManager.default.createDirectory(at: package, withIntermediateDirectories: true)
      try FileManager.default.moveItem(at: second, to: package.appending(path: "Second.md"))

      let back = try tab.historyButton(.goBack)
      back.menu.delegate?.menuNeedsUpdate?(back.menu)
      XCTAssertEqual(back.menu.items.map(\.title), ["Renamed.md"])

      try tab.navigateHistory(.goBack)
      try await waitForWorkspace { tab.visibleURL?.standardizedFileURL == renamed.standardizedFileURL }

      try tab.navigateHistory(.goForward)
      try await waitForWorkspace { tab.previewURL?.standardizedFileURL == image.standardizedFileURL }
    }
  }

  func testWorkspaceLinkSavesAndClosesPreviousFile() async throws {
    try await withWorkspace { tab, folder in
      let first = folder.appending(path: "Notes.md")
      let second = folder.appending(path: "Second.md")
      try await tab.openMember(at: first)
      let editor = try await editCurrentFile(in: tab)

      EditorModuleCore(delegate: editor).notifyLinkClicked(link: "Second.md")
      try await waitForWorkspace { tab.visibleURL == second }
      XCTAssertFalse(EditorClosedTabHistory.shared.hasEntries)
      XCTAssertNil(NSDocumentController.shared.document(for: first))
      XCTAssertEqual(try String(contentsOf: first, encoding: .utf8), "!Notes.md")
    }
  }

  func testWorkspaceLinkIgnoresFragmentButKeepsEncodedHash() async throws {
    try await withWorkspace { tab, folder in
      let file = tab.root.url.appending(path: "Setup #1.md")
      try Data().write(to: file)
      try await tab.openMember(at: folder.appending(path: "Notes.md"))
      let editor = try XCTUnwrap(tab.currentEditor)
      EditorModuleCore(delegate: editor).notifyLinkClicked(link: "../Setup%20%231.md#install")
      try await waitForWorkspace { tab.visibleURL?.standardizedFileURL == file.standardizedFileURL }
    }
  }

  func testWorkspaceRapidSelectionReleasesSupersededEditors() async throws {
    try await withWorkspace { tab, folder in
      let first = folder.appending(path: "Notes.md")
      let second = folder.appending(path: "Second.md")
      try await tab.openMember(at: first)
      weak let previous = tab.currentEditor
      XCTAssertNotNil(previous)

      tab.selectFile(second)
      tab.selectFile(first)
      try await tab.openMember(at: second)
      try await waitForWorkspace { previous == nil }
      XCTAssertEqual(tab.visibleURL, second)
    }
  }

  func testWorkspaceRetainsUnsavedFileUntilSaveAll() async throws {
    try await withWorkspace(confirmChanges: true) { tab, folder in
      let first = folder.appending(path: "Notes.md")
      let second = folder.appending(path: "Second.md")
      try await tab.openMember(at: first)
      let editor = try await editCurrentFile(in: tab)

      try await tab.openMember(at: second)
      XCTAssertEqual(try String(contentsOf: first, encoding: .utf8), "Notes.md")
      try await tab.openMember(at: first)
      XCTAssertIdentical(tab.currentEditor, editor)
      let canUndo = await editor.document?.undoRedoState.canUndo
      XCTAssertTrue(try XCTUnwrap(canUndo))

      try await tab.openMember(at: second)
      NSDocumentController.shared.saveAllDocuments(nil)
      try await waitForWorkspace { NSDocumentController.shared.document(for: first) == nil }
      XCTAssertEqual(try String(contentsOf: first, encoding: .utf8), "!Notes.md")
    }
  }

  func testWorkspaceKeepsEditsMadeDuringAutosave() async throws {
    try await withWorkspace(confirmChanges: true) { tab, folder in
      let file = folder.appending(path: "Notes.md")
      try await tab.openMember(at: file)
      let editor = try await editCurrentFile(in: tab)
      let member = try XCTUnwrap(editor.document)
      _ = await member.synchronizeText()

      let saved = expectation(description: "Autosave completes")
      member.autosave(withImplicitCancellability: false) { error in
        XCTAssertNil(error)
        saved.fulfill()
      }

      // A long line delays the edit notification until after the save finishes
      let edit = String(repeating: "a", count: 1200)
      editor.prependTextContent(edit)
      await fulfillment(of: [saved], timeout: 5)
      try await tab.openMember(at: folder.appending(path: "Second.md"))
      try await tab.openMember(at: file)

      let text = try await tab.currentEditor?.bridge.core.getEditorText()
      XCTAssertEqual(text, edit + "!Notes.md")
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
      try await document.save(to: destination, ofType: XCTUnwrap(document.fileType), for: .saveAsOperation)
      try await waitForWorkspace { document.workspace == nil && document.windowForSheet?.isVisible == true }

      XCTAssertIdentical(document.windowForSheet?.activeEditor, editor)
      XCTAssertNil(tab.currentEditor)
      XCTAssertEqual(try String(contentsOf: destination, encoding: .utf8), "!Notes.md")
      let canUndo = await document.undoRedoState.canUndo
      XCTAssertTrue(canUndo)
    }
  }
}

// MARK: - Tabs and Sidebar

extension EditorDocumentTests {
  func testWorkspaceReusesEditedTabAndClosesOnlyItsFile() async throws {
    try await withWorkspace { tab, folder in
      let window = try XCTUnwrap(tab.view.window)
      let second = folder.appending(path: "Second.md")
      try await tab.openMember(at: folder.appending(path: "Notes.md"))

      let original = try XCTUnwrap(tab.currentEditor)
      try await waitForWorkspace { tab.displayedNames.contains("Second.md") }
      XCTAssertTrue(window.makeFirstResponder(tab.outline))

      try await tab.openMember(at: second, inNewTab: true)
      let group = try XCTUnwrap(window.tabGroup)
      let sibling = try XCTUnwrap(group.selectedWindow)
      let other = try XCTUnwrap(sibling.contentViewController as? WorkspaceViewController)
      XCTAssertEqual(other.outline.selectedNodes.first?.url.standardizedFileURL, second.standardizedFileURL)

      let state = try await other.currentEditor?.bridge.core.getEditorState()
      XCTAssertEqual(state?.hasFocus, false)
      XCTAssertIdentical(sibling.firstResponder, other.outline)

      let edited = try await editCurrentFile(in: other)
      group.selectedWindow = window
      XCTAssertTrue(window.makeFirstResponder(tab.outline))

      let controller = try XCTUnwrap(NSDocumentController.shared as? AppDocumentController)
      try await controller.openDocument(at: second, target: .automatic, relativeTo: window)
      try await waitForWorkspace { group.selectedWindow === sibling }
      XCTAssertIdentical(window.firstResponder, tab.outline)
      XCTAssertIdentical(sibling.activeEditor, edited)

      sibling.performClose(nil)
      try await waitForWorkspace { NSDocumentController.shared.document(for: second) == nil }
      XCTAssertEqual(try String(contentsOf: second, encoding: .utf8), "!Second.md")
      XCTAssertIdentical(window.activeEditor, original)
    }
  }

  func testWorkspacePreviewInNewTabPreservesEditedFile() async throws {
    try await withWorkspace { tab, folder in
      let image = folder.appending(path: "Photo.tiff")
      try XCTUnwrap(NSApp.applicationIconImage.tiffRepresentation).write(to: image)
      try await tab.openMember(at: folder.appending(path: "Notes.md"))
      let editor = try await editCurrentFile(in: tab)

      try await tab.openItem(WorkspaceNode(url: image, kind: .asset), target: .tab)
      let preview = try XCTUnwrap(tab.document?.tabs.first { $0 !== tab })
      XCTAssertEqual(preview.previewView?.previewItem?.previewItemURL, image)
      XCTAssertIdentical(tab.currentEditor, editor)
      XCTAssertEqual(try String(contentsOf: folder.appending(path: "Notes.md"), encoding: .utf8), "Notes.md")
    }
  }

  func testWorkspacePreviewFollowsMoveAfterAtomicReplacement() async throws {
    try await withWorkspace { tab, folder in
      let image = folder.appending(path: "Photo.tiff")
      let moved = folder.appending(path: "Renamed.tiff")
      let data = try XCTUnwrap(NSApp.applicationIconImage.tiffRepresentation)
      try data.write(to: image)
      tab.activate(nil, preview: image)

      try data.write(to: image, options: .atomic)
      tab.reconcilePreview()

      try FileManager.default.moveItem(at: image, to: moved)
      tab.reconcilePreview()

      XCTAssertEqual(
        tab.previewView?.previewItem?.previewItemURL?.standardizedFileURL,
        moved.standardizedFileURL
      )

      try await tab.openMember(at: folder.appending(path: "Notes.md"))
      try data.write(to: moved, options: .atomic)
      try tab.navigateHistory(.goBack)
      try await waitForWorkspace { tab.previewURL?.standardizedFileURL == moved.standardizedFileURL }
    }
  }

  func testWorkspaceFilterKeepsHierarchyAndSearchesDiskOnly() async throws {
    try await withWorkspace(confirmChanges: true) { tab, folder in
      let notes = folder.appending(path: "Notes.md")
      let second = folder.appending(path: "Second.md")
      try Data("A garden of ORCHIDS".utf8).write(to: second)

      try await tab.openMember(at: notes)
      let editor = try XCTUnwrap(tab.currentEditor)
      editor.prependTextContent("Orchid")
      try await waitForWorkspace { editor.document?.isOutdated == true }

      let parent = try XCTUnwrap(tab.root.children.first)
      try await waitForWorkspace { tab.outline.selectedRow >= 0 }
      XCTAssertTrue(try XCTUnwrap(tab.view.window).makeFirstResponder(tab.searchField))

      await tab.filterTree("orchid")
      XCTAssertEqual(tab.displayedNames, ["Docs", "Second.md"])
      XCTAssertIdentical(tab.outline.parent(forItem: tab.outline.item(atRow: 1)) as? WorkspaceNode, parent)
      XCTAssertIdentical(tab.currentEditor, editor)
      XCTAssertNotNil(tab.searchField.currentEditor())
      XCTAssertEqual(try String(contentsOf: notes, encoding: .utf8), "Notes.md")

      await tab.filterTree("docs")
      XCTAssertEqual(tab.displayedNames, ["Docs", "Notes.md", "Second.md"])

      await tab.filterTree("docs/Se")
      XCTAssertEqual(tab.displayedNames, ["Docs", "Second.md"])

      await tab.filterTree(tab.root.url.lastPathComponent)
      XCTAssertEqual(tab.outline.numberOfRows, 0)

      tab.clearSearch()
      XCTAssertEqual(tab.displayedNames, ["Docs", "Notes.md", "Second.md"])
      XCTAssertIdentical(tab.currentEditor, editor)
      XCTAssertEqual(tab.outline.selectedNodes.first?.url.standardizedFileURL, notes.standardizedFileURL)
    }
  }

  func testWorkspaceFilterExpandsAncestorsAndRestoresFolders() async throws {
    try await withWorkspace { tab, folder in
      let nested = folder.appending(path: "Archive", directoryHint: .isDirectory)
      try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
      try Data("orchid".utf8).write(to: nested.appending(path: "Plan.md"))

      await tab.root.waitForLoad()
      await tab.filterTree("archive")
      try await waitForWorkspace { tab.displayedNames == ["Docs", "Archive"] }
      XCTAssertNil(tab.visibleURL)
      XCTAssertEqual(tab.outline.numberOfSelectedRows, 0)

      await tab.filterTree("orchid")
      try await waitForWorkspace { tab.displayedNames == ["Docs", "Archive", "Plan.md"] }

      let archive = try XCTUnwrap(tab.outline.item(atRow: 1) as? WorkspaceNode)
      tab.outline.collapseItem(archive)
      await tab.filterTree("no results")
      await tab.filterTree("plan")
      XCTAssertEqual(tab.displayedNames, ["Docs", "Archive"])

      tab.clearSearch()
      XCTAssertEqual(tab.displayedNames, ["Docs"])

      await tab.filterTree("orchid")
      try await waitForWorkspace { tab.displayedNames == ["Docs", "Archive", "Plan.md"] }
      tab.clearSearch()
      XCTAssertEqual(tab.displayedNames, ["Docs"])

      let docs = try XCTUnwrap(tab.root.children.first)
      tab.outline.expandItem(docs)
      await docs.waitForLoad()
      XCTAssertFalse(tab.outline.isItemExpanded(archive))

      await tab.filterTree("archive")
      tab.outline.collapseItem(docs)
      tab.clearSearch()
      XCTAssertTrue(tab.outline.isItemExpanded(docs))
    }
  }

  func testWorkspaceFilterFindsCollapsedMatchesAndClearsForDuplicate() async throws {
    try await withWorkspace { tab, folder in
      let nested = folder.appending(path: "Archive", directoryHint: .isDirectory)
      try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
      try Data("body".utf8).write(to: nested.appending(path: "Old Plan.md"))
      try Data("plan".utf8).write(to: folder.appending(path: "image.png"))

      await tab.root.waitForLoad()
      await tab.filterTree("pLAN")
      try await waitForWorkspace { tab.displayedNames == ["Docs", "Archive", "Old Plan.md"] }

      let file = try XCTUnwrap(tab.outline.item(atRow: 2) as? WorkspaceNode)
      try await tab.duplicateItems([file])
      XCTAssertTrue(tab.searchField.stringValue.isEmpty)

      let copy = try XCTUnwrap(tab.outline.selectedNodes.first)
      XCTAssertNotEqual(copy.url, file.url)
      XCTAssertEqual(copy.url.deletingLastPathComponent(), file.url.deletingLastPathComponent())
      try await waitForWorkspace { tab.visibleURL?.standardizedFileURL == copy.url.standardizedFileURL }
    }
  }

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
}

// MARK: - File Actions

extension EditorDocumentTests {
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

  func testWorkspaceCopyIncludesPendingEditsWithoutSavingOriginal() async throws {
    try await withWorkspace(confirmChanges: true) { tab, folder in
      let source = folder.appending(path: "Notes.md")
      try await tab.openMember(at: source)
      let editor = try await editCurrentFile(in: tab)

      let drop = try XCTUnwrap(
        WorkspaceDrop(urls: [source], into: tab.root.url, root: tab.root.url, operation: .copy)
      )

      try await tab.transferItems(drop)
      let copy = tab.root.url.appending(path: "Notes.md")
      XCTAssertEqual(try String(contentsOf: copy, encoding: .utf8), "!Notes.md")
      XCTAssertEqual(try String(contentsOf: source, encoding: .utf8), "Notes.md")
      XCTAssertEqual(editor.document?.isDocumentEdited, true)
    }
  }

  func testWorkspaceFolderDuplicateIncludesLiveEdits() async throws {
    try await withWorkspace(confirmChanges: true) { tab, folder in
      let source = folder.appending(path: "Notes.md")
      try await tab.openMember(at: source)
      _ = try await editCurrentFile(in: tab)

      await tab.root.waitForLoad()
      let node = try XCTUnwrap(tab.root.children.first)
      try await tab.duplicateItems([node])

      let copy = try XCTUnwrap((tab.outline.item(atRow: tab.outline.selectedRow) as? WorkspaceNode)?.url)
      XCTAssertEqual(tab.visibleURL, source)
      XCTAssertEqual(try String(contentsOf: source, encoding: .utf8), "Notes.md")
      XCTAssertEqual(try String(contentsOf: copy.appending(path: "Notes.md"), encoding: .utf8), "!Notes.md")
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
    let history = EditorHistory.closedTabs
    EditorHistory.closedTabs = []
    preferences.set(confirmChanges, forKey: NSCloseAlwaysConfirmsChanges)

    defer {
      EditorHistory.closedTabs = history
      preferences.set(original, forKey: NSCloseAlwaysConfirmsChanges)
    }

    let root = ApplicationEnvironment.documentsDirectory.appending(
      path: UUID().uuidString,
      directoryHint: .isDirectory
    )

    let folder = root.appending(path: "Docs", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer {
      try? FileManager.default.removeItem(at: root)
    }

    for name in ["Notes.md", "Second.md"] {
      try Data(name.utf8).write(to: folder.appending(path: name))
    }

    let (document, _) = try await NSDocumentController.shared.openDocument(withContentsOf: root, display: false)
    defer { document.close() }

    document.makeWindowControllers()
    document.showWindows()

    let tab = try XCTUnwrap(document.windowForSheet?.contentViewController as? WorkspaceViewController)
    try await action(tab, folder)
  }

  func editCurrentFile(in tab: WorkspaceViewController) async throws -> EditorViewController {
    let editor = try XCTUnwrap(tab.currentEditor)
    try await waitForWorkspace { editor.pendingResetCount == 0 }
    editor.prependTextContent("!")

    try await waitForWorkspace {
      editor.document?.isOutdated == true
    }

    return editor
  }

  func waitForWorkspace(
    file: StaticString = #filePath,
    line: UInt = #line,
    _ condition: () -> Bool
  ) async throws {
    let deadline = ContinuousClock.now + .seconds(4)
    while !condition(), ContinuousClock.now < deadline {
      try await Task.sleep(for: .milliseconds(10))
    }

    XCTAssertTrue(condition(), file: file, line: line)
  }
}

private extension WorkspaceViewController {
  var displayedNames: [String] {
    (0..<outline.numberOfRows).compactMap { row in
      (outline.item(atRow: row) as? WorkspaceNode)?.url.lastPathComponent
    }
  }

  func filterTree(_ query: String) async {
    searchField.stringValue = query
    controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: searchField))
    await searchTask?.value
  }

  func historyButton(_ identifier: NSToolbarItem.Identifier) throws -> NSMenuToolbarItem {
    let toolbar = try XCTUnwrap(view.window?.toolbar)
    toolbar.validateVisibleItems()

    let item = toolbar.items.first { $0.itemIdentifier == .workspaceHistory }
    let group = try XCTUnwrap(item as? NSToolbarItemGroup)
    let button = group.subitems.first { $0.itemIdentifier == identifier }
    return try XCTUnwrap(button as? NSMenuToolbarItem)
  }

  func navigateHistory(_ identifier: NSToolbarItem.Identifier) throws {
    let button = try historyButton(identifier)
    let action = try XCTUnwrap(button.action)
    XCTAssertTrue(NSApp.sendAction(action, to: button.target, from: button))
  }
}
