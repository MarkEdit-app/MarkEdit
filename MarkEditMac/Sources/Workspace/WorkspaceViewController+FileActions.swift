//
//  WorkspaceViewController+FileActions.swift
//  MarkEditMac
//
//  Created by cyan on 12/21/26.
//

import AppKit
import AppKitExtensions
import MarkEditKit

extension WorkspaceViewController {
  func openItem(_ node: WorkspaceNode, target: OpenDocumentTarget) async throws {
    let url = node.url
    if node.kind == .asset {
      guard let document, let window = view.window, !isClosing else {
        throw CancellationError()
      }

      cancelPendingSelection()
      if visibleURL == nil {
        activate(nil, preview: url)
      } else {
        try await document.openTab(relativeTo: window) { tab in
          tab.activate(nil, preview: url)
        }
      }

      return
    }

    if !node.isFolder, target == .tab {
      return try await openMember(at: url, inNewTab: true)
    }

    guard let controller = NSDocumentController.shared as? AppDocumentController else {
      throw CocoaError(.fileReadUnknown)
    }

    let (document, alreadyOpen): (NSDocument, Bool)
    if node.isFolder {
      (document, alreadyOpen) = try await controller.openDocument(withContentsOf: url, display: false)
    } else {
      (document, alreadyOpen) = try await controller.openEditorDocument(at: url)
    }

    let member = document as? EditorDocument
    let canDetach = member?.workspace === self || member?.isRetainedWorkspaceMember == true
    if alreadyOpen && !canDetach {
      document.showWindows()
      return
    }

    do {
      try member?.retainDetachedFileAccess()
    } catch {
      if !alreadyOpen {
        member?.isTerminating = true
        document.close()
      }

      throw error
    }

    try await document.makeAndShowEditorWindow(target: target, relativeTo: view.window)
    member?.hostViewController?.refreshEditFocus()
  }

  func createItem(in parent: URL, isFolder: Bool) async throws -> URL {
    cancelPendingSelection()

    // A cancelled save sheet must not leave an untitled file on disk
    if !isFolder {
      try await prepareToSwitch(request: selectionID)
    }

    guard let document else {
      throw CancellationError()
    }

    let name = isFolder ? Localized.Workspace.untitledFolder : document.defaultDraftName()
    let url = try parent.availableURL(
      name: name,
      pathExtension: isFolder ? "" : AppPreferences.General.newFilenameExtension.rawValue,
      isDirectory: isFolder
    )

    if isFolder {
      try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
    } else {
      try Data().write(to: url, options: .withoutOverwriting)
    }

    return url
  }

  func renameItem(_ url: URL, to name: String) async throws -> URL {
    let destination = try url.deletingLastPathComponent().itemURL(
      named: name,
      isDirectory: url.hasDirectoryPath
    )

    try await moveItem(url, to: destination)
    return destination
  }

  func transferItems(_ drop: WorkspaceDrop) async throws {
    cancelPendingSelection()

    for url in drop.sources {
      let accessed = drop.operation != .move && url.startAccessingSecurityScopedResource()
      defer {
        if accessed {
          url.stopAccessingSecurityScopedResource()
        }
      }

      let destination = try drop.destination.availableURL(for: url)
      switch drop.operation {
      case .move:
        try await moveItem(url, to: destination)
      case .copy:
        let snapshots = try await copySnapshots(at: url)
        try await Self.copyItem(url, to: destination, snapshots: snapshots)
      case .importFiles:
        try await Self.copyItem(url, to: destination, snapshots: [])
      }
    }
  }

  func duplicateItems(_ items: [WorkspaceNode]) async throws {
    let request = selectionID
    let parents = Set(items.map { outline.parent(forItem: $0) as? WorkspaceNode ?? root })
    let urls = WorkspaceNode.topLevelURLs(items.map(\.url))
    var snapshots = [URL: [CopySnapshot]]()
    for url in urls {
      snapshots[url] = try await copySnapshots(at: url)
    }

    let copies = try await NSWorkspace.shared.duplicate(urls)
    for (source, files) in snapshots where !files.isEmpty {
      guard let copy = copies[source] else {
        throw CocoaError(.fileWriteUnknown)
      }

      try await Self.applySnapshots(files, to: copy)
    }

    guard request == selectionID, !isClosing else {
      return
    }

    for parent in parents {
      loadChildren(of: parent)
    }

    for parent in parents {
      await parent.waitForLoad()
    }

    guard request == selectionID, !isClosing else {
      return
    }

    // NSWorkspace returns folder copies without a trailing slash
    let destinations = Set(copies.values.map { Array($0.path.utf8) })
    let rows = IndexSet(parents.flatMap(\.children)
      .filter { destinations.contains(Array($0.url.path.utf8)) }
      .map { outline.row(forItem: $0) }
      .filter { $0 >= 0 })

    if rows.count == destinations.count, let first = rows.first {
      outline.selectRowIndexes(rows, byExtendingSelection: false)
      outline.scrollRowToVisible(first)
    }
  }

  func trashItem(_ url: URL) async throws {
    cancelPendingSelection()
    let documents = try await prepareForTrash(at: url)
    try FileManager.default.trashItem(at: url, resultingItemURL: nil)
    updatePreviews(at: url, movingTo: nil)

    for document in documents {
      (document as? EditorDocument)?.isTerminating = true
      document.close()
    }
  }
}

// MARK: - Moving

private extension WorkspaceViewController {
  func moveItem(_ url: URL, to destination: URL) async throws {
    // Capture the relative paths before moving, while aliases still resolve
    let sourceDepth = url.resolvingSymlinksInPath().standardizedFileURL.pathComponents.count
    let documents = try openDocuments(at: url).compactMap { document -> (NSDocument, URL, URL)? in
      guard let original = document.fileURL else {
        return nil
      }

      let suffix = original.resolvingSymlinksInPath().standardizedFileURL.pathComponents.dropFirst(sourceDepth)
      return (document, original, suffix.reduce(destination) { $0.appending(path: $1) })
    }

    try await Self.coordinatedMove(
      from: url,
      to: destination
    )

    // AppKit may deliver its move notifications after the next save starts
    for (document, original, moved) in documents where document.fileURL == original {
      document.fileURL = moved.resolvingSymlinksInPath()
    }

    updatePreviews(at: url, movingTo: destination)
  }

  @concurrent
  static func coordinatedMove(from source: URL, to destination: URL) async throws {
    // Relinquishing the source waits for writes to the document or any files inside a moved folder.
    // Don't announce a replacement: an existing destination must remain untouched.
    let coordinator = NSFileCoordinator()
    var error: NSError?
    var result: Result<Void, Error> = .failure(CocoaError(.fileWriteUnknown))
    coordinator.coordinate(
      writingItemAt: source,
      options: .forMoving,
      writingItemAt: destination,
      options: [],
      error: &error
    ) { from, to in
      result = Result {
        coordinator.item(at: from, willMoveTo: to)
        try FileManager.default.moveItem(at: from, to: to)
        coordinator.item(at: from, didMoveTo: to)
      }
    }

    if let error {
      throw error
    }

    try result.get()
  }

  func updatePreviews(at url: URL, movingTo destination: URL?) {
    for tab in document?.tabs ?? [] {
      guard let preview = tab.previewURL, preview.pathComponents.starts(with: url.pathComponents) else {
        continue
      }

      let suffix = preview.pathComponents.dropFirst(url.pathComponents.count)
      tab.previewURL = destination.map { suffix.reduce($0) { $0.appending(path: $1) } }
      tab.updateDetail()
    }
  }
}

// MARK: - Copying

private extension WorkspaceViewController {
  struct CopySnapshot: Sendable {
    let relativePath: [String]
    let data: Data
  }

  @concurrent
  static func copyItem(_ url: URL, to destination: URL, snapshots: [CopySnapshot]) async throws {
    let manager = FileManager.default
    guard url.hasDirectoryPath || !snapshots.isEmpty else {
      return try manager.copyItem(at: url, to: destination)
    }

    // Publish only a complete copy, on the destination's volume
    let staging = try manager.url(
      for: .itemReplacementDirectory,
      in: .userDomainMask,
      appropriateFor: destination,
      create: true
    )

    defer {
      do {
        try manager.removeItem(at: staging)
      } catch {
        Logger.log(.error, "Failed to remove temporary copy directory: \(error.localizedDescription)")
      }
    }

    let copy = staging.appending(path: destination.lastPathComponent)
    try manager.copyItem(at: url, to: copy)
    try await applySnapshots(snapshots, to: copy)
    try manager.moveItem(at: copy, to: destination)
  }

  @concurrent
  static func applySnapshots(_ snapshots: [CopySnapshot], to copy: URL) async throws {
    guard !snapshots.isEmpty else {
      return
    }

    // Resolve aliases above the copy, but never follow a symlink inside it
    let parent = copy.deletingLastPathComponent().resolvingSymlinksInPath()
    let root = parent.appending(path: copy.lastPathComponent)
    for snapshot in snapshots {
      let file = snapshot.relativePath.reduce(root) { $0.appending(path: $1) }
      guard file.resolvingSymlinksInPath() == file,
            try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
        throw CocoaError(.fileWriteUnknown)
      }

      try snapshot.data.write(to: file, options: .atomic)
    }
  }

  func copySnapshots(at url: URL) async throws -> [CopySnapshot] {
    let files = try openDocuments(at: url).compactMap { $0 as? EditorDocument }
    await waitForFileAccess(files)

    // Capture the editor text without saving the source or changing its Undo baseline
    let root = url.resolvingSymlinksInPath().standardizedFileURL.pathComponents
    var snapshots = [CopySnapshot]()
    for file in files where file.hasPendingWorkspaceChanges {
      guard let textURL = file.fileURL else {
        throw CocoaError(.fileReadUnknown)
      }

      let data = try await file.snapshotData()
      let path = textURL.resolvingSymlinksInPath().standardizedFileURL.pathComponents
      guard file.fileURL == textURL, path.starts(with: root) else {
        throw CocoaError(.fileReadUnknown)
      }

      let relativePath = Array(path.dropFirst(root.count))
      snapshots.append(CopySnapshot(relativePath: relativePath, data: data))
    }

    return snapshots
  }
}

// MARK: - Private

private extension WorkspaceViewController {
  func openDocuments(at url: URL) throws -> [NSDocument] {
    // File actions on a link must not affect the document it points to
    if try url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == true {
      return []
    }

    // Include files popped out into their own windows
    let path = url.resolvingSymlinksInPath().standardizedFileURL.pathComponents
    return NSDocumentController.shared.documents.filter {
      $0.fileURL?.resolvingSymlinksInPath().standardizedFileURL.pathComponents.starts(with: path) == true
    }
  }

  func prepareForTrash(at url: URL) async throws -> [NSDocument] {
    let documents = try openDocuments(at: url)
    let files = documents.compactMap { $0 as? EditorDocument }
    for file in files where file.hasPendingWorkspaceChanges {
      file.prepareForWorkspaceAutosave()
      try await file.autosave(withImplicitCancellability: false)
    }

    await waitForFileAccess(files)
    guard !(files.contains { $0.isOutdated || $0.hasUnautosavedChanges || $0.hasDifferentAutosavedFile }) else {
      throw CocoaError(.fileWriteUnknown)
    }

    // Close individual files before a nested workspace that owns them
    return files + documents.compactMap { $0 as? WorkspaceDocument }
  }

  func waitForFileAccess(_ files: [EditorDocument]) async {
    // Autosave completion can precede the removal of AppKit's temporary version backups
    for file in files {
      await withCheckedContinuation { continuation in
        file.performAsynchronousFileAccess { finish in
          finish()
          continuation.resume()
        }
      }
    }
  }
}
