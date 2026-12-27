//
//  WorkspaceViewController+Toolbar.swift
//  MarkEditMac
//
//  Created by cyan on 12/27/26.
//

import AppKit

extension WorkspaceViewController {
  func makeWorkspaceToolbar() -> NSToolbar {
    let identifier = previewURL == nil ? "WorkspaceToolbar" : "WorkspacePreviewToolbar"
    let toolbar = NSToolbar(identifier: identifier)
    toolbar.displayMode = .iconOnly
    toolbar.delegate = self
    return toolbar
  }

  func makeHistoryItem() -> NSToolbarItemGroup {
    let group = NSToolbarItemGroup(itemIdentifier: .workspaceHistory)
    group.label = Localized.Toolbar.workspaceHistory
    group.isBordered = true
    group.isNavigational = true
    group.controlRepresentation = .expanded
    group.selectionMode = .momentary
    group.target = self
    group.action = #selector(navigateHistory(_:))
    group.subitems = [historyButton(.goBack), historyButton(.goForward)]
    return group
  }
}

// MARK: - NSToolbarDelegate

extension WorkspaceViewController: NSToolbarDelegate {
  func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
    NSToolbarItem.Identifier.sidebarItems + (previewURL == nil ? [] : [.flexibleSpace, .openExternally])
  }

  func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
    toolbarDefaultItemIdentifiers(toolbar)
  }

  func toolbar(
    _ toolbar: NSToolbar,
    itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
    willBeInsertedIntoToolbar flag: Bool
  ) -> NSToolbarItem? {
    switch itemIdentifier {
    case .workspaceHistory: return makeHistoryItem()
    case .openExternally: return openExternallyItem
    default: return nil
    }
  }
}

// MARK: - NSToolbarItemValidation

extension WorkspaceViewController: NSToolbarItemValidation {
  func validateToolbarItem(_ item: NSToolbarItem) -> Bool {
    if let group = item as? NSToolbarItemGroup {
      for button in group.subitems {
        button.isEnabled = validateToolbarItem(button)
      }

      return true
    }

    switch item.itemIdentifier {
    case .goBack: return returnsToHistoryTab || document?.history.canNavigate(forward: false) == true
    case .goForward: return document?.history.canNavigate(forward: true) == true
    default: return true
    }
  }
}

// MARK: - Private

private extension WorkspaceViewController {
  var openExternallyItem: NSToolbarItem? {
    guard let previewURL else {
      return nil
    }

    let item = NSToolbarItem(itemIdentifier: .openExternally)
    item.label = externalOpenTitle(for: previewURL)
    item.target = self
    item.action = #selector(openPreviewExternally)
    item.view = NSButton(title: item.label, target: self, action: item.action)
    return item
  }

  func historyButton(_ identifier: NSToolbarItem.Identifier) -> NSMenuToolbarItem {
    let menu = NSMenu()
    menu.identifier = NSUserInterfaceItemIdentifier(identifier.rawValue)
    menu.delegate = self

    let button = NSToolbarItem.with(identifier: identifier, menu: menu)
    button.toolTip = button.label
    button.target = self
    button.action = #selector(navigateHistory(_:))
    button.showsIndicator = false
    button.isEnabled = validateToolbarItem(button)
    return button
  }

  @objc func navigateHistory(_ sender: NSToolbarItem) {
    let forward: Bool
    if let group = sender as? NSToolbarItemGroup {
      guard group.subitems.indices.contains(group.selectedIndex) else {
        return
      }

      forward = group.subitems[group.selectedIndex].itemIdentifier == .goForward
    } else {
      forward = sender.itemIdentifier == .goForward

      // [macOS 26] Disabled Forward segments can dispatch Back instead
      if #unavailable(macOS 27), !forward, let group = (sender.toolbar?.items.first {
        $0.itemIdentifier == .workspaceHistory
      }) as? NSToolbarItemGroup, group.selectedIndex == 1 {
        return
      }
    }

    let includeCurrent = !forward && returnsToHistoryTab
    guard let target = document?.history.next(forward: forward, in: root.url, includeCurrent: includeCurrent) else {
      document?.cancelHistoryNavigation()
      cancelPendingSelection()
      view.window?.toolbar?.validateVisibleItems()
      return
    }

    navigate(to: target)
  }
}
