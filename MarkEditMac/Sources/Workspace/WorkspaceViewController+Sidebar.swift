//
//  WorkspaceViewController+Sidebar.swift
//  MarkEditMac
//
//  Created by cyan on 12/21/26.
//

import AppKit
import AppKitExtensions
import MarkEditKit

extension WorkspaceViewController {
  func populateSidebar(from source: WorkspaceViewController) {
    let path = visibleURL?.standardizedFileURL.pathComponents ?? []
    root.children = source.root.copyChildren(along: path)
    outline.reloadData()
    pendingReveal?()
  }

  func makeSidebarItem() -> NSSplitViewItem {
    configureOutline()

    let scroll = NSScrollView(frame: CGRect(
      x: 0,
      y: 0,
      width: 230,
      height: view.bounds.height
    ))

    scroll.hasVerticalScroller = true
    scroll.drawsBackground = false
    scroll.documentView = outline
    outline.sizeLastColumnToFit()

    let sidebar = NSViewController()
    sidebar.view = scroll

    let item = NSSplitViewItem(sidebarWithViewController: sidebar)
    item.minimumThickness = 150
    item.maximumThickness = 420
    item.preferredThicknessFraction = 0.24
    item.canCollapseFromWindowResize = false

    searchField.controlSize = .large
    searchField.delegate = self

    let accessory = NSSplitViewItemAccessoryViewController()
    accessory.view = searchField
    if #available(macOS 26.1, *) {
      accessory.preferredScrollEdgeEffectStyle = .soft
    }

    item.addTopAlignedAccessoryViewController(accessory)
    return item
  }

  func reveal(
    _ url: URL?,
    rename: Bool = false,
    expand: Bool = false,
    fromHistory: Bool = false
  ) {
    pendingReveal = nil
    let selected = outline.item(atRow: outline.selectedRow) as? WorkspaceNode
    guard fromHistory || rename || outline.numberOfSelectedRows > 1 || selected?.url != url else {
      return
    }

    let wasUpdating = isUpdatingOutline
    isUpdatingOutline = true
    defer {
      isUpdatingOutline = wasUpdating
    }

    guard let url else {
      outline.deselectAll(nil)
      return
    }

    // Resolve parent aliases, but match a symlink's own name in the sidebar
    let parent = url.deletingLastPathComponent().relativePath(from: root.url)
    var parts = parent == "." ? [] : parent.components(separatedBy: "/")
    parts.append(url.lastPathComponent)
    pendingReveal = { [weak self] in
      self?.reveal(url, rename: rename, expand: expand, fromHistory: fromHistory)
    }

    var node = root
    for (index, part) in parts.enumerated() {
      guard let child = (node.children.first { $0.url.lastPathComponent == part }) else {
        return
      }

      if let searchMatches, searchMatches[child.url] == nil {
        if fromHistory {
          clearSearch()
          return
        }

        outline.deselectAll(nil)
        return
      }

      if child.isFolder
          && (index < parts.count - 1 || rename || expand)
          && !outline.isItemExpanded(child) {
        if fromHistory, searchMatches != nil {
          child.searchExpansion = .expanded
        }

        outline.expandItem(child)
      }

      node = child
    }

    let row = outline.row(forItem: node)
    if row >= 0 {
      outline.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
      outline.scrollRowToVisible(row)
      pendingReveal = nil

      if rename {
        outline.editColumn(0, row: row, with: nil, select: true)
      }
    }
  }

  func refresh() {
    refreshTask?.cancel()
    refreshTask = Task { [weak self] in
      try? await Task.sleep(for: .milliseconds(200))
      guard let self, document != nil, !Task.isCancelled else {
        return
      }

      reconcilePreview()
      loadChildren(of: root, refreshExpanded: true)

      // Frequent disk changes shouldn't keep restarting a slow search
      guard let search = searchTask else {
        return
      }

      await search.value
      if !Task.isCancelled, search == searchTask {
        updateSearch()
      }
    }
  }

  func loadChildren(of node: WorkspaceNode, refreshExpanded: Bool = false, animated: Bool = true) {
    let url = node.url
    let showHidden = AppPreferences.General.showHiddenFiles
    node.load?.cancel()
    node.load = Task(priority: .userInitiated) { [weak self, weak node] in
      do {
        let items = try await WorkspaceNode.contents(at: url, showHidden: showHidden)
        guard let self, document != nil, let node, !Task.isCancelled else {
          return
        }

        // Match exact name bytes: some volumes allow canonically equivalent sibling names
        let previous = Dictionary(uniqueKeysWithValues: node.children.map {
          (Array($0.url.lastPathComponent.utf8), $0)
        })

        let children = items.map { entry in
          if let child = previous[Array(entry.url.lastPathComponent.utf8)], child.kind == entry.kind {
            return child
          }

          return WorkspaceNode(url: entry.url, kind: entry.kind)
        }

        updateChildren(
          children,
          of: node,
          animated: animated
        )

        if searchMatches != nil, node === root || outline.isItemExpanded(node) {
          updateSearchExpansion(in: node)
        }

        // Reconcile parents first so expanded folders aren't scanned at their old paths after a move
        if refreshExpanded {
          for child in node.displayedChildren where child.isFolder && outline.isItemExpanded(child) {
            loadChildren(of: child, refreshExpanded: true)
          }
        }

        pendingReveal?()
      } catch {
        if !Task.isCancelled, let self, document != nil,
           let node, node === root || outline.row(forItem: node) >= 0 {
          presentError(error)
        }
      }
    }
  }
}

// MARK: - NSOutlineView

extension WorkspaceViewController: NSOutlineViewDataSource, NSOutlineViewDelegate {
  func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
    ((item as? WorkspaceNode) ?? root).displayedChildren.count
  }

  func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
    ((item as? WorkspaceNode) ?? root).displayedChildren[index]
  }

  func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
    (item as? WorkspaceNode)?.isFolder == true
  }

  func outlineViewItemWillExpand(_ notification: Notification) {
    guard let node = notification.workspaceNode else {
      return
    }

    if searchMatches != nil, !isUpdatingOutline {
      node.searchExpansion = .expanded
    }

    loadChildren(of: node)
  }

  func outlineViewItemWillCollapse(_ notification: Notification) {
    guard !isUpdatingOutline else {
      return
    }

    if searchMatches != nil, let node = notification.workspaceNode {
      node.searchExpansion = .collapsed
    }

    pendingReveal = nil
    cancelPendingSelection()
  }

  func outlineView(
    _ outlineView: NSOutlineView,
    viewFor tableColumn: NSTableColumn?,
    item: Any
  ) -> NSView? {
    guard let node = item as? WorkspaceNode else {
      return nil
    }

    let cell = outline.makeView(
      withIdentifier: WorkspaceCellView.reuseID,
      owner: self
    ) as? WorkspaceCellView ?? WorkspaceCellView()

    cell.configure(with: node, in: outline) { [weak self] name in
      self?.renameItem(node, to: name)
    }

    return cell
  }

  func outlineView(_ outlineView: NSOutlineView, shouldSelectItem item: Any) -> Bool {
    // Don't replace the current selection on the first click of an Option-double-click
    outline.eventModifiers != .option || (item as? WorkspaceNode)?.kind == .asset
  }

  func outlineViewSelectionDidChange(_ notification: Notification) {
    guard !isUpdatingOutline else {
      return
    }

    pendingReveal = nil
    if outline.eventModifiers == nil {
      selectRow()
    } else {
      cancelPendingSelection()
    }
  }
}

// MARK: - Private

private extension WorkspaceNode {
  func copyChildren(along path: [String]) -> [WorkspaceNode] {
    children.map { node in
      // Copy only the listings needed for the first reveal,
      // each tab refreshes its own nodes.
      let copy = WorkspaceNode(url: node.url, kind: node.kind)
      if !node.children.isEmpty, path.starts(with: node.url.standardizedFileURL.pathComponents) {
        copy.children = node.copyChildren(along: path)
      }

      return copy
    }
  }
}

private extension Notification {
  /// The item being expanded or collapsed, stored under AppKit's documented "NSObject" key.
  var workspaceNode: WorkspaceNode? {
    userInfo?["NSObject"] as? WorkspaceNode
  }
}

private extension WorkspaceViewController {
  func configureOutline() {
    let column = NSTableColumn(identifier: .init("File"))
    column.resizingMask = .autoresizingMask

    outline.addTableColumn(column)
    outline.outlineTableColumn = column
    outline.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
    outline.autoresizingMask = [.width]
    outline.headerView = nil
    outline.style = .sourceList
    outline.backgroundColor = .clear
    outline.rowSizeStyle = .custom
    outline.rowHeight = 24
    outline.setAccessibilityLabel(root.url.lastPathComponent)
    outline.target = self
    outline.action = #selector(selectRow)
    outline.doubleAction = #selector(activateRow)
    outline.allowsMultipleSelection = true
    outline.onMoveToTrash = { [weak self] items in
      self?.moveToTrash(items)
    }

    outline.registerForDraggedTypes([.fileURL])
    outline.setDraggingSourceOperationMask([.copy, .move], forLocal: true)
    outline.setDraggingSourceOperationMask([], forLocal: false)
    outline.menu = NSMenu()
    outline.menu?.delegate = self
    outline.dataSource = self
    outline.delegate = self
  }

  @objc func selectRow() {
    guard outline.numberOfSelectedRows == 1,
          let node = outline.item(atRow: outline.selectedRow) as? WorkspaceNode, !node.isFolder else {
      cancelPendingSelection()
      return
    }

    if let modifiers = outline.eventModifiers,
       modifiers == .command || (modifiers == .option && node.kind != .asset) ||
       outline.clickedRow != outline.selectedRow ||
       node.url.standardizedFileURL == visibleURL?.standardizedFileURL {
      return
    }

    selectFile(node.url, preview: node.kind == .asset)
  }

  @objc func activateRow() {
    // Command-click toggles the clicked row, so it may no longer be selected
    if let clicked = outline.item(atRow: outline.clickedRow) as? WorkspaceNode {
      switch outline.eventModifiers {
      case .command:
        return openSidebarItem(clicked, target: .tab)
      case .option where clicked.kind != .asset:
        return openSidebarItem(clicked, target: .window)
      default:
        break
      }
    }

    guard outline.numberOfSelectedRows == 1,
          let node = outline.item(atRow: outline.selectedRow) as? WorkspaceNode else {
      return
    }

    if node.isFolder {
      if outline.isItemExpanded(node) {
        outline.update(!AppDesign.reduceMotion).collapseItem(node)
      } else {
        outline.update(!AppDesign.reduceMotion).expandItem(node)
      }
    } else if node.kind == .document {
      let url = node.url.resolvingSymlinksInPath()
      if currentEditor?.document?.fileURL == url {
        currentEditor?.refreshEditFocus()
      } else {
        pendingFocusURL = url
      }
    }
  }

  func updateChildren(_ children: [WorkspaceNode], of node: WorkspaceNode, animated: Bool) {
    let previous = node.displayedChildren
    node.children = children
    node.applyFilter(searchMatches)

    guard node === root || outline.isItemExpanded(node) else {
      return
    }

    // Reloading an expanded parent can collapse and re-expand its descendants, triggering another load
    let changes = node.displayedChildren.difference(from: previous)
    guard !changes.isEmpty else {
      return
    }

    var removed = IndexSet()
    var inserted = IndexSet()
    for change in changes {
      switch change {
      case let .remove(index, _, _):
        removed.insert(index)
      case let .insert(index, _, _):
        inserted.insert(index)
      }
    }

    isUpdatingOutline = true
    defer {
      isUpdatingOutline = false
    }

    // Animate additions and removals, but not the initial listing or a rename's paired changes
    let parent = node === root ? nil : node
    let animate = animated && !AppDesign.reduceMotion && (removed.isEmpty || inserted.isEmpty)

    outline.performBatchUpdates {
      if !removed.isEmpty {
        outline.removeItems(
          at: removed,
          inParent: parent,
          withAnimation: animate ? [.effectFade, .slideUp] : []
        )
      }

      if !inserted.isEmpty {
        outline.insertItems(
          at: inserted,
          inParent: parent,
          withAnimation: animate ? [.effectFade, .slideDown] : []
        )
      }
    }
  }
}
