//
//  WorkspaceOutlineView.swift
//  MarkEditMac
//
//  Created by cyan on 12/21/26.
//

import AppKit

final class WorkspaceOutlineView: NSOutlineView {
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
}
