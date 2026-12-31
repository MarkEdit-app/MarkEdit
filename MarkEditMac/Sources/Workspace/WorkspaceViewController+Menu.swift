//
//  WorkspaceViewController+Menu.swift
//  MarkEditMac
//
//  Created by cyan on 12/21/26.
//

import AppKit
import AppKitExtensions
import MarkEditKit

extension WorkspaceViewController: NSMenuDelegate {
  func menuNeedsUpdate(_ menu: NSMenu) {
    menu.removeAllItems()

    let identifier = menu.identifier.map {
      NSToolbarItem.Identifier($0.rawValue)
    }

    if identifier == .goBack || identifier == .goForward {
      updateHistoryMenu(menu, forward: identifier == .goForward)
      return
    }

    let row = outline.clickedRow
    let clicked = outline.item(atRow: row) as? WorkspaceNode
    let items: [WorkspaceNode]

    if let clicked {
      items = outline.isRowSelected(row) ? outline.selectedNodes : [clicked]
    } else {
      items = []
    }

    // Services can request the selection after AppKit clears clickedRow
    outline.contextMenuNodes = items

    if !items.isEmpty {
      menu.addItem(withTitle: Localized.Workspace.showInFinder) {
        NSWorkspace.shared.activateFileViewerSelecting(items.map(\.url))
      }

      if items.count == 1, let clicked {
        addOpenItems(for: clicked, to: menu)
      }

      menu.addItem(.separator())
      let trashItem = menu.addItem(withTitle: Localized.Workspace.moveToTrash) { [weak self] in
        self?.moveToTrash(items)
      }

      trashItem.keyEquivalent = "\u{08}"
      trashItem.keyEquivalentModifierMask = .command

      menu.addItem(withTitle: Localized.Workspace.duplicate) { [weak self] in
        self?.performAction { workspace in
          try await workspace.duplicateItems(items)
        }
      }

      guard items.count == 1 else {
        return
      }

      menu.addItem(.separator())
    }

    let parent = destinationFolder(for: clicked)
    menu.addItem(withTitle: Localized.Workspace.newFile) { [weak self] in
      self?.createItem(in: parent, isFolder: false)
    }

    menu.addItem(withTitle: Localized.Workspace.newFolder) { [weak self] in
      self?.createItem(in: parent, isFolder: true)
    }
  }
}

// MARK: - Sidebar Actions

extension WorkspaceViewController {
  func addOpenItems(for node: WorkspaceNode, to menu: NSMenu) {
    func addItem(_ title: String, target: OpenDocumentTarget) {
      menu.addItem(withTitle: title) { [weak self] in
        self?.openSidebarItem(node, target: target)
      }
    }

    let existing = windowDisplaying(node)
    if let existing, existing !== view.window {
      let isTab = view.window?.tabbedWindows?.contains(existing) == true
      let title = isTab ? Localized.Workspace.switchToTab : Localized.Workspace.bringWindowToFront
      menu.addItem(withTitle: title) { [weak existing] in
        existing?.makeKeyAndOrderFront(nil)
      }
    } else {
      if existing == nil {
        addItem(Localized.Workspace.openInNewTab, target: .tab)
      }

      if node.kind != .asset {
        addItem(Localized.Workspace.openInNewWindow, target: .window)
      }
    }

    if node.kind == .asset {
      menu.addItem(withTitle: externalOpenTitle(for: node.url)) { [weak self] in
        self?.openExternally(node.url)
      }
    }
  }

  func openSidebarItem(_ node: WorkspaceNode, target: OpenDocumentTarget) {
    if let existing = windowDisplaying(node), existing !== view.window || target == .tab {
      existing.makeKeyAndOrderFront(nil)
      return
    }

    performAction(refreshSidebar: false) { workspace in
      try await workspace.openItem(node, target: target)
    }
  }

  func performAction(
    refreshSidebar: Bool = true,
    _ action: @escaping @MainActor (WorkspaceViewController) async throws -> Void
  ) {
    guard document != nil else {
      return
    }

    Task {
      defer {
        // A multi-item operation may have changed the folder before failing
        if refreshSidebar {
          document?.tabs.forEach { $0.refresh() }
        }
      }

      do {
        try await action(self)
      } catch is CancellationError {
        // A more recent selection superseded the open request
      } catch {
        presentError(error)
      }
    }
  }

  func renameItem(_ node: WorkspaceNode, to name: String) {
    let url = node.url
    guard name != url.lastPathComponent else {
      return
    }

    let expanded = outline.isItemExpanded(node)
    performAction { workspace in
      do {
        let destination = try await workspace.renameItem(url, to: name)
        if workspace.outline.item(atRow: workspace.outline.selectedRow) as? WorkspaceNode === node {
          workspace.reveal(destination, expand: expanded)
        }
      } catch {
        workspace.outline.reloadItem(node)
        throw error
      }
    }
  }

  func moveToTrash(_ items: [WorkspaceNode]) {
    performAction { workspace in
      for url in WorkspaceNode.topLevelURLs(items.map(\.url)) {
        try await workspace.trashItem(url)
      }
    }
  }
}

// MARK: - Private

private extension WorkspaceViewController {
  func windowDisplaying(_ node: WorkspaceNode) -> NSWindow? {
    if node.kind == .asset {
      if previewURL == node.url {
        return view.window
      }

      return NSApp.windows.first {
        ($0.contentViewController as? WorkspaceViewController)?.previewURL == node.url
      }
    }

    let document = NSDocumentController.shared.document(for: node.url.resolvingSymlinksInPath())
    if let member = document as? EditorDocument {
      // A hidden editor awaiting a save decision still has a sheet window, but no visible tab
      return member.hostViewController?.view.window
    }

    return document?.windowForSheet
  }

  func createItem(in parent: WorkspaceNode, isFolder: Bool) {
    performAction { workspace in
      let url = try await workspace.createItem(in: parent.url, isFolder: isFolder)
      if !isFolder {
        try await workspace.openMember(at: url)
      }

      workspace.reveal(url, rename: true)
      workspace.loadChildren(of: parent)
    }
  }

  func updateHistoryMenu(_ menu: NSMenu, forward: Bool) {
    guard let document else {
      return
    }

    let revision = document.history.revision
    let destinations = document.history.destinations(forward: forward, in: root.url)
    let urls = destinations.compactMap(\.location.url)

    for destination in destinations {
      let url = destination.location.url ?? root.url
      let title = destination.location.url?.displayTitle(among: urls)
        ?? document.displayName
        ?? root.url.localizedName

      let item = menu.addItem(withTitle: title) { [weak self] in
        guard let self, let document = self.document, document.history.revision == revision,
              let target = document.history.destination(id: destination.id, in: root.url) else {
          return
        }

        navigate(to: target)
      }

      item.toolTip = url.path
      item.image = NSWorkspace.shared.icon(forFile: url.path).resized(
        with: CGSize(width: 16, height: 16)
      )

      item.ensureImageVisibility()
    }
  }
}
