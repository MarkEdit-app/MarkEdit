//
//  WorkspaceViewController+DragDrop.swift
//  MarkEditMac
//
//  Created by cyan on 12/21/26.
//

import AppKit
import AppKitExtensions

extension WorkspaceViewController {
  func outlineView(
    _ outlineView: NSOutlineView,
    pasteboardWriterForItem item: Any
  ) -> (any NSPasteboardWriting)? {
    guard let node = item as? WorkspaceNode else {
      return nil
    }

    return node.url as NSURL
  }

  func outlineView(
    _ outlineView: NSOutlineView,
    draggingSession session: NSDraggingSession,
    willBeginAt screenPoint: NSPoint,
    forItems draggedItems: [Any]
  ) {
    outline.draggedItem = draggedItems.first as? WorkspaceNode
  }

  func outlineView(
    _ outlineView: NSOutlineView,
    validateDrop info: any NSDraggingInfo,
    proposedItem item: Any?,
    proposedChildIndex index: Int
  ) -> NSDragOperation {
    let folder = destinationFolder(for: item as? WorkspaceNode)
    guard let drop = drop(info, into: folder) else {
      return []
    }

    // The outline is sorted by name, so highlight the folder, not an insertion position
    outline.setDropItem(folder === root ? nil : folder, dropChildIndex: NSOutlineViewDropOnItemIndex)
    return drop.operation.dragOperation
  }

  func outlineView(
    _ outlineView: NSOutlineView,
    acceptDrop info: any NSDraggingInfo,
    item: Any?,
    childIndex index: Int
  ) -> Bool {
    let folder = destinationFolder(for: item as? WorkspaceNode)
    guard let drop = drop(info, into: folder) else {
      return false
    }

    performAction { workspace in
      try await workspace.transferItems(drop)
      if folder !== workspace.root, !workspace.outline.isItemExpanded(folder) {
        workspace.outline.update(!AppDesign.reduceMotion).expandItem(folder)
      }
    }

    return true
  }

  func destinationFolder(for node: WorkspaceNode?) -> WorkspaceNode {
    guard let node else {
      return root
    }

    return node.isFolder ? node : (outline.parent(forItem: node) as? WorkspaceNode ?? root)
  }
}

// MARK: - Private

private extension WorkspaceViewController {
  func drop(_ info: any NSDraggingInfo, into folder: WorkspaceNode) -> WorkspaceDrop? {
    let mask = info.draggingSourceOperationMask
    let operation: WorkspaceDrop.Operation
    if let source = info.draggingSource as? WorkspaceOutlineView {
      operation = source === outline && mask.contains(.move) ? .move : .copy
    } else {
      operation = .importFiles
    }

    guard mask.contains(operation.dragOperation), let urls = info.draggingPasteboard.fileURLs else {
      return nil
    }

    return WorkspaceDrop(urls: urls, into: folder.url, root: root.url, operation: operation)
  }
}

// MARK: - WorkspaceDrop

struct WorkspaceDrop {
  enum Operation {
    case move, copy, importFiles

    var dragOperation: NSDragOperation {
      self == .move ? .move : .copy
    }
  }

  let sources: [URL]
  let destination: URL
  let operation: Operation

  init?(urls: [URL], into folder: URL, root: URL, operation: Operation) {
    let rootPath = root.resolvingSymlinksInPath().standardizedFileURL.pathComponents
    let target = folder.resolvingSymlinksInPath().standardizedFileURL.pathComponents
    guard target.starts(with: rootPath) else {
      return nil
    }

    let moving = operation == .move
    var sources = [URL]()

    for url in WorkspaceNode.topLevelURLs(urls) {
      guard url.isFileURL, !url.lastPathComponent.isEmpty, url.lastPathComponent != "/" else {
        return nil
      }

      // Resolve the parent only: a dragged symlink is an item, not its target
      let parent = url.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL.pathComponents
      guard !target.starts(with: parent + [url.lastPathComponent]),
            !moving || parent.starts(with: rootPath) else {
        return nil
      }

      if !moving || parent != target {
        sources.append(url)
      }
    }

    guard !sources.isEmpty else {
      return nil
    }

    destination = folder
    self.sources = sources
    self.operation = operation
  }
}
