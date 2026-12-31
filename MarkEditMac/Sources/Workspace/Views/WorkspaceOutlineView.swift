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
  var contextMenuNodes: [WorkspaceNode]?
  var eventModifiers: NSEvent.ModifierFlags?

  var selectedNodes: [WorkspaceNode] {
    selectedRowIndexes.compactMap { item(atRow: $0) as? WorkspaceNode }
  }

  // AppKit can deliver a delayed rename even after the drag has ended.
  // Ignore it until the next click or keystroke.
  weak var draggedItem: WorkspaceNode?

  override func mouseDown(with event: NSEvent) {
    draggedItem = nil
    eventModifiers = event.userModifierFlags
    defer {
      eventModifiers = nil
    }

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

// MARK: - Services

extension WorkspaceOutlineView: @MainActor NSServicesMenuRequestor {
  override func didCloseMenu(_ menu: NSMenu, with event: NSEvent?) {
    super.didCloseMenu(menu, with: event)

    // AppKit dismisses the menu before dispatching the chosen service
    DispatchQueue.main.async {
      self.contextMenuNodes = nil
    }
  }

  override func validRequestor(
    forSendType sendType: NSPasteboard.PasteboardType?,
    returnType: NSPasteboard.PasteboardType?
  ) -> Any? {
    if sendType == .fileURL, returnType == nil, (contextMenuNodes?.count ?? numberOfSelectedRows) > 0 {
      return self
    }

    return super.validRequestor(forSendType: sendType, returnType: returnType)
  }

  func writeSelection(to pasteboard: NSPasteboard, types: [NSPasteboard.PasteboardType]) -> Bool {
    let nodes = contextMenuNodes ?? selectedNodes
    guard types.contains(.fileURL), !nodes.isEmpty else {
      return false
    }

    pasteboard.clearContents()
    return pasteboard.writeObjects(nodes.map { $0.url as NSURL })
  }
}
