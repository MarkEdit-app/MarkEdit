//
//  WorkspaceViewController+Search.swift
//  MarkEditMac
//
//  Created by cyan on 12/26/26.
//

import AppKit

final class WorkspaceSearchField: NSSearchField {
  @IBAction func startFind(_ sender: Any?) {
    selectText(sender)
  }
}

extension WorkspaceViewController {
  func clearSearch(keepingVisible items: [WorkspaceNode] = []) {
    guard !searchField.stringValue.isEmpty || searchMatches != nil else {
      return
    }

    // Keep the destination folders open when selecting newly duplicated items
    for item in items {
      var node = item
      while let parent = outline.parent(forItem: node) as? WorkspaceNode {
        parent.wasExpandedBeforeSearch = true
        node = parent
      }
    }

    searchField.stringValue = ""
    updateSearch()
  }

  func updateSearch() {
    guard (searchField.currentEditor() as? NSTextView)?.hasMarkedText() != true else {
      return
    }

    searchTask?.cancel()
    let query = searchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !query.isEmpty else {
      searchTask = nil

      applySearch(nil)
      if let searchOrigin,
         searchOrigin.visibleURL != visibleURL || searchOrigin.hadSelection && outline.numberOfSelectedRows == 0 {
        reveal(visibleURL)
      }

      searchOrigin = nil
      return
    }

    let url = root.url
    let showHidden = AppPreferences.General.showHiddenFiles
    let encoding = AppPreferences.General.defaultTextEncoding

    searchTask = Task { [weak self] in
      do {
        try await Task.sleep(for: .milliseconds(150))
        let matches = try await WorkspaceNode.search(
          query,
          in: url,
          showHidden: showHidden,
          encoding: encoding
        )

        await self?.waitForRename()
        guard let self, !Task.isCancelled, document != nil, root.url == url else {
          return
        }

        applySearch(matches)
      } catch is CancellationError {
        // A newer query superseded this one
      } catch {
        if !Task.isCancelled, self?.document != nil {
          self?.presentError(error)
        }
      }
    }
  }

  func updateSearchExpansion(in parent: WorkspaceNode) {
    let wasUpdating = isUpdatingOutline
    isUpdatingOutline = true
    defer {
      isUpdatingOutline = wasUpdating
    }

    for child in parent.displayedChildren where child.isFolder {
      let expanded = switch child.searchExpansion {
      case .automatic: child.wasExpandedBeforeSearch || searchMatches?[child.url] == .ancestor
      case .expanded: true
      case .collapsed: false
      }

      if expanded, !outline.isItemExpanded(child) {
        outline.expandItem(child)
      }

      // AppKit remembers expanded descendants even when their parent is collapsed
      if expanded || searchMatches == nil {
        updateSearchExpansion(in: child)
      }

      if !expanded, outline.isItemExpanded(child) {
        outline.collapseItem(child)
      }
    }
  }
}

// MARK: - NSSearchFieldDelegate

extension WorkspaceViewController: NSSearchFieldDelegate {
  func controlTextDidChange(_ notification: Notification) {
    updateSearch()
  }

  func control(
    _ control: NSControl,
    textView: NSTextView,
    doCommandBy selector: Selector
  ) -> Bool {
    guard !textView.hasMarkedText() else {
      return false
    }

    switch selector {
    case #selector(cancelOperation(_:)):
      clearSearch()
    case #selector(moveDown(_:)):
      break
    default:
      return false
    }

    return view.window?.makeFirstResponder(outline) == true
  }
}

// MARK: - Private

private extension WorkspaceViewController {
  func applySearch(_ matches: [URL: WorkspaceNode.SearchMatch]?) {
    guard matches != searchMatches else {
      return
    }

    let selection = outline.selectedNodes
    if searchMatches == nil {
      searchOrigin = (visibleURL, selection.count == 1 && selection.first?.isFolder == false)
    }

    func filterChildren(of node: WorkspaceNode) {
      node.applyFilter(matches)

      for child in node.children where child.isFolder {
        if searchMatches == nil {
          child.wasExpandedBeforeSearch = outline.isItemExpanded(child)
        }

        if matches == nil {
          child.searchExpansion = .automatic
        }

        filterChildren(of: child)
      }
    }

    isUpdatingOutline = true
    filterChildren(of: root)
    searchMatches = matches
    outline.reloadData()
    updateSearchExpansion(in: root)

    var rows = selection
      .map { outline.row(forItem: $0) }
      .filter { $0 >= 0 }

    // A lone selected file must be clickable if it isn't already displayed
    if selection.count > 1, rows.count == 1, let row = rows.first,
       let node = outline.item(atRow: row) as? WorkspaceNode, !node.isFolder,
       node.url.standardizedFileURL != visibleURL?.standardizedFileURL {
      rows.removeAll()
    }

    outline.selectRowIndexes(IndexSet(rows), byExtendingSelection: false)
    isUpdatingOutline = false

    // A rename can update the tree before the new name has been searched
    if let pendingReveal {
      reveal(pendingReveal.url, rename: pendingReveal.rename, expand: pendingReveal.expand)
    }
  }

  // Reloading the outline ends inline editing and commits the unfinished filename
  func waitForRename() async {
    while !Task.isCancelled,
          let editor = outline.window?.firstResponder as? NSTextView,
          editor.isDescendant(of: outline) {
      let notifications = NotificationCenter.default.notifications(
        named: NSText.didEndEditingNotification,
        object: editor
      )

      _ = await notifications.makeAsyncIterator().next()
    }
  }
}
