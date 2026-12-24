//
//  WorkspaceOutlineView.swift
//  MarkEditMac
//
//  Created by cyan on 12/21/26.
//

import AppKit
import AppKitExtensions

final class WorkspaceOutlineView: NSOutlineView {
  var onMoveToTrash: (([WorkspaceNode]) -> Void)?

  var selectedNodes: [WorkspaceNode] {
    selectedRowIndexes.compactMap { item(atRow: $0) as? WorkspaceNode }
  }

  // AppKit can deliver a delayed rename even after the drag has ended.
  // Ignore it until the next click or keystroke.
  weak var draggedItem: WorkspaceNode?

  override func mouseDown(with event: NSEvent) {
    draggedItem = nil
    super.mouseDown(with: event)
  }

  override func keyDown(with event: NSEvent) {
    draggedItem = nil
    super.keyDown(with: event)
  }

  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    guard event.keyCode == .kVK_Delete, event.userModifierFlags == .command,
          window?.firstResponder === self, numberOfSelectedRows > 0, let onMoveToTrash else {
      return super.performKeyEquivalent(with: event)
    }

    if !event.isARepeat {
      onMoveToTrash(selectedNodes)
    }

    return true
  }
}
