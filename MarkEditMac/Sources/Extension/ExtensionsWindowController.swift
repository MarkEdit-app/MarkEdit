//
//  ExtensionsWindowController.swift
//  MarkEditMac
//
//  Created by cyan on 7/13/26.
//

import AppKit
import AppKitExtensions
import ExtensionCore
import MarkEditKit
import SwiftUI

/// Hosts the Extension Manager: an AppKit window and toolbar wrapping the extension list.
@MainActor
final class ExtensionsWindowController: NSWindowController {
  static let shared = ExtensionsWindowController(model: ExtensionsModel())
  private let model: ExtensionsModel
  private var lastWindowRect: CGRect?
  private weak var extensionsVC: ExtensionsViewController?
  private let searchField = NSSearchField()
  private var firstResponderObservation: NSKeyValueObservation?
  private var presentationID = UUID()
  private weak var updateAllItem: NSMenuItem?
  private weak var updateBehaviorMenu: NSMenu?

  func present(mode: ExtensionsModel.Mode? = nil, revealing itemID: String? = nil) {
    let requestID = UUID()
    presentationID = requestID

    if window == nil {
      loadWindow()
    }

    if !AppPreferences.Extensions.windowHasBeenOpened {
      AppPreferences.Extensions.windowHasBeenOpened = true
      ExtensionUpdater.requestMenuUpdate()
    }

    if let mode {
      model.sidebarSelection = mode
    }

    showWindow(nil)
    window?.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)

    let revealedImmediately = itemID.map { reveal(itemID: $0, in: mode) } ?? false
    let initialMode = model.mode
    let initialQuery = model.searchQuery

    Task { [weak contentController = extensionsVC] in
      // Fetch fresh every time the window opens; the conditional GET is cheap
      // and falls back to the cache when offline or unchanged.
      await model.load(forceRefresh: true)

      guard let itemID, requestID == presentationID,
            let contentController, contentController === extensionsVC,
            model.mode == initialMode, model.searchQuery == initialQuery else {
        return
      }

      if !revealedImmediately || !model.items.contains(where: { $0.id == itemID }) {
        reveal(itemID: itemID, in: mode)
      }
    }
  }

  init(model: ExtensionsModel) {
    self.model = model
    super.init(window: nil)

    model.primeFromCache()
    model.presenter = self
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func loadWindow() {
    let window = Self.createWindow()
    window.delegate = self
    self.window = window
    observeTitle(of: window)

    let splitVC = NSSplitViewController()
    splitVC.splitView.isVertical = true
    splitVC.splitView.dividerStyle = .thin
    searchField.delegate = self

    let sidebarView = ExtensionsSidebar(model: model, searchField: searchField) { [weak window] in
      guard let window, let list = window.initialFirstResponder else {
        return
      }

      window.makeFirstResponder(list)
    }

    let sidebar = NSSplitViewItem(sidebarWithViewController: NSHostingController(rootView: sidebarView))
    sidebar.canCollapse = false
    sidebar.minimumThickness = sidebarView.preferredWidth
    sidebar.maximumThickness = sidebar.minimumThickness
    splitVC.addSplitViewItem(sidebar)

    let detailVC = ExtensionsViewController(model: model)
    let detailItem = NSSplitViewItem(viewController: detailVC)
    detailItem.minimumThickness = 580
    splitVC.addSplitViewItem(detailItem)
    window.contentViewController = splitVC
    window.contentMinSize = CGSize(
      width: sidebar.minimumThickness + splitVC.splitView.dividerThickness + detailItem.minimumThickness,
      height: 200
    )

    configureToolbar()
    splitVC.view.layoutSubtreeIfNeeded()

    if let list: NSTableView = sidebar.viewController.view.firstDescendant() {
      window.initialFirstResponder = list
      firstResponderObservation = window.observe(
        \.firstResponder, options: [.initial, .new]
      ) { [weak model, weak list] window, _ in
        MainActor.assumeIsolated {
          model?.sidebarHasFocus = list != nil && window.firstResponder === list
        }
      }

      window.makeFirstResponder(list)
    }

    extensionsVC = detailVC
    if let lastWindowRect, (NSScreen.screens.contains { $0.visibleFrame.intersects(lastWindowRect) }) {
      window.setFrame(lastWindowRect, display: false)
    } else {
      window.setContentSize(Constants.initialContentSize)
      window.center()
    }
  }
}

// MARK: - NSWindowDelegate

extension ExtensionsWindowController: NSWindowDelegate {
  func windowWillClose(_ notification: Notification) {
    guard let window = notification.object as? NSWindow else {
      return
    }

    lastWindowRect = window.frame
    firstResponderObservation = nil
    window.contentViewController = nil
    window.toolbar = nil
    extensionsVC = nil
    updateAllItem = nil
    updateBehaviorMenu = nil
    self.window = nil
  }
}

// MARK: - Responder Chain

extension ExtensionsWindowController {
  @IBAction func startFind(_ sender: Any?) {
    searchField.selectText(sender)
  }
}

// MARK: - NSMenuDelegate

extension ExtensionsWindowController: NSMenuDelegate {
  func menuNeedsUpdate(_ menu: NSMenu) {
    let count = model.installableUpdateCount
    updateAllItem?.isEnabled = count > 0 && extensionsVC?.isBusyRefreshing() != true
    updateAllItem?.title = count > 0 ? "\(Localized.Extension.updateAll) (\(count))" : Localized.Extension.updateAll
    refreshUpdateSettingChecks()
  }
}

// MARK: - NSToolbarDelegate

extension ExtensionsWindowController: NSToolbarDelegate {
  func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
    [.flexibleSpace, .actions]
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
    case .actions:
      let item = NSMenuToolbarItem(itemIdentifier: .actions)
      item.image = NSImage(systemSymbolName: Icons.ellipsisCircle)
      item.label = Localized.Extension.actions
      item.toolTip = Localized.Extension.actions
      item.menu = createActionsMenu()
      return item
    default:
      return nil
    }
  }
}

// MARK: - NSSearchFieldDelegate

extension ExtensionsWindowController: NSSearchFieldDelegate {
  func controlTextDidChange(_ notification: Notification) {
    model.searchQuery = searchField.stringValue
  }

  func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
    guard selector == #selector(cancelOperation(_:)) else {
      return false
    }

    if control.stringValue.isEmpty, let window = control.window {
      return window.makeFirstResponder(window.initialFirstResponder)
    }

    control.stringValue = ""
    model.searchQuery = ""
    return true
  }
}

// MARK: - Private

private extension ExtensionsWindowController {
  enum Constants {
    static let initialContentSize = CGSize(width: 980, height: 720)
    static let officialWebsiteURL = "https://markedit-app.github.io/extensions/"
    static let contributingURL = "https://github.com/MarkEdit-app/extensions#contributing"
  }

  func observeTitle(of window: NSWindow) {
    withObservationTracking {
      let title = model.sidebarSelection?.title ?? Localized.Extension.windowTitle
      if window.title != title {
        window.title = title
      }
    } onChange: { [weak self, weak window] in
      Task { @MainActor in
        guard let window else {
          return
        }

        self?.observeTitle(of: window)
      }
    }
  }

  @discardableResult
  func reveal(itemID: String, in mode: ExtensionsModel.Mode?) -> Bool {
    guard let destination = mode ?? model.browseMode(for: itemID) else {
      return false
    }

    model.sidebarSelection = destination
    guard model.items.contains(where: { $0.id == itemID }) else {
      return false
    }

    extensionsVC?.reveal(itemID: itemID)
    return true
  }

  static func createWindow() -> NSWindow {
    let window = NSWindow(
      contentRect: CGRect(origin: .zero, size: Constants.initialContentSize),
      styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
      backing: .buffered,
      defer: false
    )

    window.isReleasedWhenClosed = false
    return window
  }

  func configureToolbar() {
    let toolbar = NSToolbar(identifier: "ExtensionsToolbar")
    toolbar.displayMode = .iconOnly
    toolbar.allowsUserCustomization = false
    toolbar.allowsDisplayModeCustomization = false
    toolbar.delegate = self

    window?.toolbar = toolbar
    window?.toolbarStyle = .unified
  }

  func createActionsMenu() -> NSMenu {
    let menu = NSMenu()
    menu.autoenablesItems = false
    menu.delegate = self

    let refreshItem = menu.addItem(withTitle: Localized.Extension.refresh) { [weak self] in
      self?.extensionsVC?.refreshAnimated()
    }

    refreshItem.keyEquivalent = "r"
    refreshItem.keyEquivalentModifierMask = .command

    updateAllItem = menu.addItem(withTitle: Localized.Extension.updateAll) { [weak self] in
      guard let self else {
        return
      }

      model.sidebarSelection = .updates
      self.extensionsVC?.updateAllAnimated()
    }

    let updateBehaviorItem = NSMenuItem()
    updateBehaviorItem.title = Localized.Extension.updateBehavior
    updateBehaviorItem.submenu = createUpdateBehaviorMenu()
    updateBehaviorMenu = updateBehaviorItem.submenu
    menu.addItem(updateBehaviorItem)

    menu.addItem(.separator())
    menu.addItem(
      withTitle: Localized.Extension.installFromURL,
      action: #selector(promptInstallFromURL)
    )

    menu.addItem(withTitle: Localized.Extension.openScriptsFolder) { [weak self] in
      self?.model.openScriptsFolder()
    }

    menu.addItem(.separator())
    menu.addItem(withTitle: Localized.Extension.officialWebsite) {
      NSWorkspace.shared.safelyOpenURL(string: Constants.officialWebsiteURL)
    }

    menu.addItem(withTitle: Localized.Extension.submitExtension) {
      NSWorkspace.shared.safelyOpenURL(string: Constants.contributingURL)
    }

    return menu
  }

  func createUpdateBehaviorMenu() -> NSMenu {
    let menu = NSMenu()
    let options: [(ExtensionConfig.UpdateBehavior, String)] = [
      (.never, Localized.Extension.behaviorNever),
      (.quiet, Localized.Extension.behaviorQuiet),
      (.notify, Localized.Extension.behaviorNotify),
      (.automatic, Localized.Extension.behaviorAutomatic),
    ]

    for (value, title) in options {
      let item = menu.addItem(withTitle: title) { [weak self] in
        ExtensionConfig.setUpdateBehavior(value)
        self?.refreshUpdateSettingChecks()
      }

      item.representedObject = value.rawValue
    }

    return menu
  }

  /// Checks the option matching the persisted update behavior.
  func refreshUpdateSettingChecks() {
    let behavior = ExtensionConfig.updateBehavior.rawValue
    updateBehaviorMenu?.items.forEach {
      $0.setOn(($0.representedObject as? String) == behavior)
    }
  }

  @objc func promptInstallFromURL() {
    let alert = NSAlert()
    alert.messageText = Localized.Extension.installFromURLTitle
    alert.informativeText = Localized.Extension.unreviewedWarning
    alert.addButton(withTitle: Localized.Extension.installButton)
    alert.addButton(withTitle: Localized.General.cancel)

    let textField = NSTextField.alertCapableTextField
    textField.placeholderString = "https://"
    alert.accessoryView = textField
    alert.window.initialFirstResponder = textField

    Task {
      guard let window else {
        return
      }

      guard await alert.beginSheetModal(for: window) == .alertFirstButtonReturn else {
        return
      }

      guard let url = URL(string: textField.stringValue), url.scheme?.isEmpty == false else {
        return
      }

      await model.installExtension(from: url)
    }
  }
}

// MARK: - Toolbar Identifiers

private extension NSToolbarItem.Identifier {
  static let actions = Self("app.markedit.extension.actions")
}
