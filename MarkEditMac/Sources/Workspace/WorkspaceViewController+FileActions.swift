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

    if alreadyOpen && (document as? EditorDocument)?.workspace !== self {
      document.showWindows()
      return
    }

    try await document.makeAndShowEditorWindow(target: target, relativeTo: view.window)
    (document as? EditorDocument)?.hostViewController?.refreshEditFocus()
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
    let url = try availableURL(
      in: parent,
      name: name,
      pathExtension: isFolder ? "" : "md",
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
    let destination = try itemURL(
      in: url.deletingLastPathComponent(),
      name: name,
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

      if drop.operation == .copy {
        _ = try await prepareDocuments(at: url)
      }

      let destination = try availableURL(for: url, in: drop.destination)
      if drop.operation == .move {
        try await moveItem(url, to: destination)
      } else {
        try await copyItem(url, to: destination)
      }
    }
  }

  @discardableResult
  func duplicateItems(_ urls: [URL]) async throws -> [URL: URL] {
    for url in urls {
      _ = try await prepareDocuments(at: url)
    }

    return try await NSWorkspace.shared.duplicate(urls)
  }

  func trashItem(_ url: URL) async throws {
    cancelPendingSelection()
    let documents = try await prepareDocuments(at: url)
    try FileManager.default.trashItem(at: url, resultingItemURL: nil)
    updatePreviews(at: url, movingTo: nil)

    for document in documents {
      (document as? EditorDocument)?.isTerminating = true
      document.close()
    }
  }
}

// MARK: - Private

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

    // Unlike NSDocument.move, FileManager refuses to overwrite an existing destination
    try await Task.detached(priority: .userInitiated) {
      try FileManager.default.moveItem(at: url, to: destination)
    }.value

    for (document, original, moved) in documents where document.fileURL == original {
      document.fileURL = moved.resolvingSymlinksInPath()
    }

    updatePreviews(at: url, movingTo: destination)
  }

  func copyItem(_ url: URL, to destination: URL) async throws {
    try await Task.detached(priority: .userInitiated) {
      let manager = FileManager.default
      guard url.hasDirectoryPath else {
        return try manager.copyItem(at: url, to: destination)
      }

      // Publish only a complete directory, on the destination's volume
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
      try manager.moveItem(at: copy, to: destination)
    }.value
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

  func prepareDocuments(at url: URL) async throws -> [NSDocument] {
    let documents = try openDocuments(at: url)
    let files = documents.compactMap { $0 as? EditorDocument }
    for file in files where file.hasPendingWorkspaceChanges {
      file.prepareForWorkspaceAutosave()
      try await file.autosave(withImplicitCancellability: false)
    }

    // Autosave completion can precede the removal of AppKit's temporary version backups
    for file in files {
      await withCheckedContinuation { continuation in
        file.performAsynchronousFileAccess { finish in
          finish()
          continuation.resume()
        }
      }
    }

    guard !files.contains(where: { $0.isOutdated || $0.hasUnautosavedChanges || $0.hasDifferentAutosavedFile }) else {
      throw CocoaError(.fileWriteUnknown)
    }

    // Close individual files before a nested workspace that owns them
    return files + documents.compactMap { $0 as? WorkspaceDocument }
  }

  func itemURL(in parent: URL, name: String, isDirectory: Bool) throws -> URL {
    guard !name.isEmpty, !name.contains("/"), !name.contains("\0"), name != ".", name != ".." else {
      throw CocoaError(.fileWriteInvalidFileName)
    }

    return parent.appending(path: name, directoryHint: isDirectory ? .isDirectory : .notDirectory)
  }

  func availableURL(for url: URL, in parent: URL) throws -> URL {
    let values = try url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey])
    let isDirectory = values.isDirectory == true && values.isSymbolicLink != true
    let folder = isDirectory && values.isPackage != true && url.pathExtension.lowercased() != "textbundle"

    return try availableURL(
      in: parent,
      name: folder ? url.lastPathComponent : url.deletingPathExtension().lastPathComponent,
      pathExtension: folder ? "" : url.pathExtension,
      isDirectory: isDirectory
    )
  }

  func availableURL(in parent: URL, name: String, pathExtension: String, isDirectory: Bool) throws -> URL {
    let suffix = pathExtension.isEmpty ? "" : ".\(pathExtension)"
    var index = 1
    while true {
      let filename = (index == 1 ? name : "\(name) \(index)") + suffix
      let url = try itemURL(in: parent, name: filename, isDirectory: isDirectory)
      if !FileManager.default.fileExists(atPath: url.path),
         (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink != true {
        return url
      }

      index += 1
    }
  }
}
