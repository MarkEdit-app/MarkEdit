//
//  EditorViewController+UI.swift
//  MarkEditMac
//
//  Created by cyan on 12/27/22.
//

import AppKit
import AppKitExtensions
import QuickSearchUI
import SharedUI
import WebKit
import MarkEditKit
import Statistics

extension EditorViewController {
  var contentRectOffset: Double {
    // E.g., when the find panel shows
    contentHeight - webView.frame.height
  }

  func setUp() {
    // Show the native editor immediately without forcing a scheduled workspace preload
    let webView = document?.workspace == nil ? self.webView : webViewIfLoaded
    let wrapper = NSView(frame: CGRect(x: 0, y: 0, width: 720, height: 480))
    self.view = wrapper

    wrapper.addSubview(modernBackgroundView)
    wrapper.addSubview(findPanel)
    wrapper.addSubview(replacePanel)
    if let webView {
      wrapper.addSubview(webView)
    }

    wrapper.addSubview(statusView)

    // View order matters
    wrapper.addSubview(modernEffectView)
    wrapper.addSubview(modernDividerView)

    // The divider must be on very top
    panelDivider.alphaValue = AppDesign.dividerAlpha
    wrapper.addSubview(panelDivider)

    layoutPanels()
    layoutWebView()
    layoutStatusView()

    // Initialize the customized modern titlebar
    modernBackgroundView.translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate([
      modernBackgroundView.leadingAnchor.constraint(equalTo: wrapper.leadingAnchor),
      modernBackgroundView.trailingAnchor.constraint(equalTo: wrapper.trailingAnchor),
      modernBackgroundView.bottomAnchor.constraint(equalTo: wrapper.bottomAnchor),
      modernBackgroundView.topAnchor.constraint(equalTo: modernEffectView.bottomAnchor),
    ])

    modernEffectView.material = .titlebar
    modernEffectView.translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate([
      modernEffectView.leadingAnchor.constraint(equalTo: wrapper.leadingAnchor),
      modernEffectView.trailingAnchor.constraint(equalTo: wrapper.trailingAnchor),
      modernEffectView.topAnchor.constraint(equalTo: wrapper.topAnchor),
      modernEffectHeight,
    ])

    // To avoid duplicate dividers
    modernDividerView.alphaValue = 0

    // Initially hide panels to prevent being found by VoiceOver
    findPanel.isHidden = true
    replacePanel.isHidden = true

    // Trigger an additional layout loop to correct view (find panels) positions
    safeAreaObservation = view.observe(\.safeAreaInsets) { view, _ in
      Thread.ensureMain {
        view.needsLayout = true
      }
    }

    NotificationCenter.default.addObserver(
      self,
      selector: #selector(windowDidBecomeMain(_:)),
      name: NSWindow.didBecomeMainNotification,
      object: nil
    )

    NotificationCenter.default.addObserver(
      self,
      selector: #selector(windowDidResignMain(_:)),
      name: NSWindow.didResignMainNotification,
      object: nil
    )

    // Track popovers that use editor as the positioning container
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(popoverDidShow(_:)),
      name: NSPopover.didShowNotification,
      object: nil
    )

    addLocalMonitorForEvents()
  }

  func configureToolbar() {
    if view.window?.toolbar?.delegate !== self {
      let toolbar = NSToolbar(identifier: ApplicationEnvironment.isRunningTests ? ApplicationEnvironment.testIdentifier : "EditorToolbar")
      toolbar.displayMode = .iconOnly
      toolbar.delegate = self
      toolbar.allowsUserCustomization = true
      toolbar.autosavesConfiguration = !AppCustomization.isSafeMode && !ApplicationEnvironment.isRunningTests

      view.window?.toolbar = toolbar
      view.window?.toolbar?.validateVisibleItems()
    }

    updateExtensionToolbarItems()
    view.window?.acceptsMouseMovedEvents = true
    view.window?.appearance = AppTheme.current.resolvedAppearance

    updateWindowColors(.current)
    resetCustomToolbarItems()
  }

  func updateWindowColors(_ theme: AppTheme) {
    let workspace = view.window?.contentViewController as? WorkspaceViewController
    let backgroundColor = webBackgroundColor ?? theme.windowBackground

    if workspace == nil {
      view.window?.backgroundColor = backgroundColor
      view.window?.titlebarView?.layerBackgroundColor = backgroundColor
    }

    let prefersTintedToolbar = theme.prefersTintedColors || backgroundColor.isTintedColor
    (view.window as? EditorWindow)?.toolbarTintColor = prefersTintedToolbar ? backgroundColor : nil

    let isMainWindow = view.window?.isMainWindow ?? false
    let isFullscreen = view.window?.styleMask.contains(.fullScreen) ?? false
    let reduceTransparency = !isMainWindow || AppDesign.reduceTransparency || isFullscreen
    let baseColor = backgroundColor.withAlphaComponent(reduceTransparency ? 1.0 : 0.01)

    if let workspace {
      // Paint only the editor's portion of the shared titlebar
      view.layerBackgroundColor = baseColor
      workspace.updateColors(theme, backgroundColor: backgroundColor)
    } else {
      view.window?.backgroundColor = baseColor
      view.window?.titlebarView?.layerBackgroundColor = baseColor
    }

    modernBackgroundView.layerBackgroundColor = backgroundColor
    modernEffectView.isHidden = reduceTransparency

    // The effect view is hidden when transparency is reduced, so the material only matters otherwise
    let material = AppRuntimeConfig.toolbarTranslucency.material
    modernEffectView.backdropBlur = material.backdropBlur

    let alphaValue = prefersTintedToolbar ? material.tintedOpacity : material.plainOpacity
    modernEffectView.tintColor = backgroundColor.withAlphaComponent(alphaValue).resolvedColor()

    statusView.setBackgroundColor(backgroundColor)
    findPanel.setBackgroundColor(backgroundColor)
    replacePanel.setBackgroundColor(backgroundColor)
  }

  func updateVisibleTransientTintColors(for theme: AppTheme) {
    let tintColor = transientTintColor(for: theme)
    completionContext.tintColor = tintColor

    for case let window as QuickSearchWindow in NSApp.windows {
      guard window !== NSApp.appDelegate?.quickSearchController?.window else {
        continue
      }

      window.appearance = theme.resolvedAppearance
    }

    NSApp.appDelegate?.updateQuickSearchAppearance()
    for case let controller as StatisticsController in presentedViewControllers ?? [] {
      controller.view.layerBackgroundColor = tintColor
    }
  }

  func transientTintColor(for theme: AppTheme) -> NSColor? {
    let backgroundColor = webBackgroundColor ?? theme.windowBackground
    guard theme.isDark && (theme.prefersTintedColors || backgroundColor.isTintedColor) else {
      return nil
    }

    return backgroundColor.withAlphaComponent(0.3).resolvedColor()
  }

  func layoutPanels(animated: Bool = false) {
    // findPanel is added before replacePanel to ensure the key view loop,
    // but we want findPanel visually above the replacePanel to play UI tricks.
    if let findPanelLayer = findPanel.layer, let superLayer = findPanelLayer.superlayer {
      findPanelLayer.removeFromSuperlayer()
      superLayer.insertSublayer(findPanelLayer, above: replacePanel.layer)
    }

    findPanel.update(animated).frame = findPanelRect
    replacePanel.update(animated).frame = replacePanelRect
    panelDivider.update(animated).frame = panelDividerRect

    replacePanel.layoutInfo = (
      findPanel.searchField.frame,
      findPanel.findButtons.frame.union(findPanel.doneButton.frame)
    )

    modernEffectHeight.constant = view.safeAreaInsets.top + panelDivider.frame.height
    modernDividerView.update(animated).alphaValue = findPanel.mode == .hidden ? 0 : AppDesign.dividerAlpha

    // The position of this divider should be fixed
    modernDividerView.frame = CGRect(
      x: 0,
      y: contentHeight - modernDividerView.length,
      width: view.frame.width,
      height: modernDividerView.length
    )
  }

  func layoutWebView(animated: Bool = false) {
    guard let webView = webViewIfLoaded else {
      return
    }

    // Move the view instead of changing its height,
    // because resizing would introduce unnecessary updates,
    // which results in sluggish animation.
    let height = contentHeight
    let offset = panelDividerRect.minY - height

    webView.update(animated).frame = CGRect(
      x: 0,
      y: offset + findPanelHeight,
      width: view.bounds.width,
      height: height - findPanelHeight
    )
  }

  func layoutStatusView() {
    // To fit better for the huge corner radius
    let margin: Double = 16

    statusView.frame = CGRect(
      x: view.bounds.width - statusView.frame.width - margin,
      y: bottomPanelHeight + margin + 2, // Vertical margins are intentionally larger to visually look the same
      width: statusView.frame.width,
      height: statusView.frame.height
    )

    view.mirrorImmediateSubviewIfNeeded(statusView)
  }

  func handleMouseMoved(_ event: NSEvent) {
    guard view.window?.isKeyWindow == true else {
      return
    }

    // WKWebView contentEditable keeps showing i-beam, fix that
    if NSCursor.current != NSCursor.arrow {
      let location = event.locationInWindow.y
      if location > contentHeight && location < view.frame.height {
        NSCursor.arrow.push()
      }
    }

    let trackingRect = {
      var bounds = view.bounds
      bounds.size.height = contentHeight - findPanelHeight
      return bounds
    }()

    // WebKit doesn't update hover state reliably, e.g., "mouseup" outside the window,
    // propagate a native event to help update the UI.
    let mouseExitedWindow = !trackingRect.contains(event.locationInWindow)
    if mouseExitedWindow != self.mouseExitedWindow && AppPreferences.Editor.showLineNumbers {
      let clientX = event.locationInWindow.x
      let clientY = event.locationInWindow.y

      if mouseExitedWindow {
        bridge.core.handleMouseExited(clientX: clientX, clientY: clientY)
      }

      self.mouseExitedWindow = mouseExitedWindow
    }
  }

  func startTextEditing() {
    if view.window?.makeFirstResponder(webView) == true, document?.workspace != nil, hasFinishedLoading {
      bridge.core.restoreFocus()
    }
  }

  func refreshEditFocus() {
    startTextEditing()
    if hasFinishedLoading {
      bridge.selection.refreshEditFocus()
    }
  }

  func resignFindPanelFocus() {
    guard isFindPanelFirstResponder else {
      return
    }

    startTextEditing()
  }

  func removeFloatingUIElements() {
    if completionContext.isPanelVisible {
      cancelCompletion()
    }

    // Checked first because this is called on every scroll end, the spell checker is out of process
    if NSSpellChecker.hasVisibleCorrectionPanel {
      NSSpellChecker.shared.declineCorrectionIndicator(for: webView)
    }

    presentedPopover?.close()
  }

  @discardableResult
  func removePresentedPopovers(contentClass: AnyClass) -> Bool {
    guard let presented = (presentedViewControllers?.filter { $0.isKind(of: contentClass) }) else {
      return false
    }

    guard !presented.isEmpty else {
      return false
    }

    presented.forEach { dismiss($0) }
    return true
  }

  func updateUserDefinedMenus(_ menu: NSMenu) {
    let items = menu.items.compactMap {
      $0 as? UserDefinedMenuItem
    }

    items.forEach { item in
      guard let stateGetterID = item.stateGetterID else {
        return
      }

      Task {
        if let state = try? await bridge.api.getMenuItemState(id: stateGetterID) {
          item.isEnabled = view.window != nil && (state.isEnabled ?? true)
          item.setOn(state.isSelected ?? false)
        }
      }
    }
  }

  func resetUserDefinedMenuItems() {
    guard isViewLoaded, view.window?.isKeyWindow == true else {
      return Logger.log(.debug, "Menu items are for the key window")
    }

    guard let menu = NSApp.appDelegate?.mainExtensionsMenu else {
      return Logger.assertFail("Missing main extensions menu")
    }

    // Remove existing ones, always recreate a new item
    for item in menu.items where item.identifier?.rawValue.hasPrefix(EditorMenuItem.uniquePrefix) == true {
      menu.removeItem(item)
    }

    for spec in userDefinedMenuItems {
      let item = createMenuItem(spec: spec.item, handler: bridge.api.handleMainMenuAction)
      item.identifier = NSUserInterfaceItemIdentifier("\(EditorMenuItem.uniquePrefix).\(spec.id)")

      // Preferably, make it the last one before the special divider
      if let index = (menu.items.firstIndex { $0.identifier?.rawValue == EditorMenuItem.specialDivider }) {
        menu.insertItem(item, at: index)
      } else {
        menu.addItem(item)
      }
    }

    resetCustomToolbarItems()
  }

  func resetCustomToolbarItems() {
    let toolbarItems = view.window?.toolbar?.items.compactMap {
      $0 as? NSMenuToolbarItem
    }

    let specsDict: [String: WebMenuItem] = Dictionary(
      userDefinedMenuItems.compactMap {
        guard let title = $0.item.title else {
          return nil
        }

        return (title, $0.item)
      }
    ) { first, _ in first }

    toolbarItems?.forEach { toolbarItem in
      guard let title = customItem(with: toolbarItem.itemIdentifier)?.menuName else {
        return
      }

      if let spec = specsDict[title] {
        let menuItem = createMenuItem(
          spec: spec,
          handler: bridge.api.handleMainMenuAction
        )

        menuItem.setEnabledRecursively(isEnabled: true)
        toolbarItem.menu = menuItem.submenu ?? NSMenu()
      } else if let submenu = NSApp.mainMenu?.firstMenuNamed(title)?.submenu?.copiedMenu {
        toolbarItem.menu = submenu
      } else {
        Logger.log(.error, "Missing menu named: \(title)")
      }

      updateUserDefinedMenus(toolbarItem.menu)
    }
  }

  func createMenuIcon(spec: WebMenuItem) -> NSImage? {
    spec.icon.flatMap {
      createMenuIcon($0)
    } ?? spec.fallbackIcon.flatMap {
      NSImage(systemSymbolName: $0)
    }
  }

  func createMenuIcon(_ icon: String) -> NSImage? {
    if let image = NSImage(systemSymbolName: icon) {
      return image
    }

    if let data = Data(base64Encoded: icon, options: .ignoreUnknownCharacters) {
      return NSImage(data: data)
    }

    return nil
  }

  func createMenuItem(
    spec: WebMenuItem,
    handler: @escaping (String, ((Result<Void, WKWebView.InvokeError>) -> Void)?) -> Void
  ) -> NSMenuItem {
    if spec.separator {
      return .separator()
    } else if let children = spec.children {
      let item = UserDefinedMenuItem(title: spec.title ?? "")
      item.ensureTitleVisibility()
      item.image = createMenuIcon(spec: spec)
      item.submenu = createMenu(items: children, handler: handler)
      return item
    } else if let title = spec.title {
      let item = UserDefinedMenuItem(title: title)
      item.ensureTitleVisibility()
      if let actionID = spec.actionID {
        item.addAction { handler(actionID, nil) }
      }

      item.stateGetterID = spec.stateGetterID
      item.image = createMenuIcon(spec: spec)
      item.keyEquivalent = spec.key ?? ""
      item.keyEquivalentModifierMask = .init(stringValues: spec.modifiers ?? [])
      return item
    } else {
      Logger.assertFail("Invalid spec of menu item: \(spec)")
      return UserDefinedMenuItem()
    }
  }

  func createMenu(
    items: [WebMenuItem],
    handler: @escaping (String, ((Result<Void, WKWebView.InvokeError>) -> Void)?) -> Void
  ) -> NSMenu {
    let menu = NSMenu()
    for spec in items {
      menu.addItem(createMenuItem(spec: spec, handler: handler))
    }

    menu.delegate = self
    return menu
  }

  // MARK: - Exposed to user scripts

  func addMainMenuItems(items: [(id: String, item: WebMenuItem)]) {
    userDefinedMenuItems.removeAll { old in
      items.contains { new in old.id == new.id }
    }

    userDefinedMenuItems.append(contentsOf: items.map {
      EditorMenuItem(id: $0.id, item: $0.item)
    })

    resetUserDefinedMenuItems()
  }

  func showContextMenu(items: [WebMenuItem], location: CGPoint, highlightedIndex: Int?) {
    let menu = createMenu(items: items, handler: bridge.api.handleContextMenuAction)
    menu.identifier = EditorWebView.userDefinedContextMenuID

    let highlightedItem: NSMenuItem? = {
      guard let highlightedIndex, menu.items.indices.contains(highlightedIndex) else {
        return nil
      }

      menu.update()
      let item = menu.items[highlightedIndex]
      return item.isEnabled && !item.isSeparatorItem ? item : nil
    }()

    let popUp = { (item: NSMenuItem?) in
      NSCursor.arrow.push()
      menu.popUp(positioning: item, at: location, in: self.webView)
    }

    guard let item = highlightedItem as? UserDefinedMenuItem,
          let stateGetterID = item.stateGetterID else {
      return popUp(highlightedItem)
    }

    Task {
      var itemToHighlight: NSMenuItem?
      do {
        let state = try await bridge.api.getMenuItemState(id: stateGetterID)
        itemToHighlight = state.isEnabled == false ? nil : item
      } catch {
        Logger.log(.error, "Failed to retrieve context menu item state: \(error)")
      }

      guard view.window != nil else {
        return Logger.log(.debug, "Context menu dismissed because its editor is no longer in a window")
      }

      popUp(itemToHighlight)
    }
  }

  func showAlert(title: String?, message: String?, buttons: [String]?) async -> NSApplication.ModalResponse {
    let alert = NSAlert()
    alert.messageText = title ?? ""
    alert.informativeText = message ?? ""

    buttons?.forEach {
      alert.addButton(withTitle: $0)
    }

    return await presentSheetModal(alert)
  }

  func showTextBox(title: String?, placeholder: String?, defaultValue: String?) async -> String? {
    let alert = NSAlert()
    alert.messageText = title ?? ""
    alert.addButton(withTitle: Localized.General.done)
    alert.addButton(withTitle: Localized.General.cancel)

    let textField = NSTextField.alertCapableTextField
    textField.placeholderString = placeholder
    textField.stringValue = defaultValue ?? ""
    alert.accessoryView = textField
    alert.window.initialFirstResponder = textField

    let response = await presentSheetModal(alert)
    return response == .alertFirstButtonReturn ? textField.stringValue : nil
  }

  func showSavePanel(data: Data, fileName: String?) async -> Bool {
    let savePanel = NSSavePanel()
    savePanel.nameFieldStringValue = fileName ?? ""
    savePanel.isExtensionHidden = false
    savePanel.titlebarAppearsTransparent = true

    guard await presentSheetModal(savePanel) == .OK, let url = savePanel.url else {
      // Cancelled
      return false
    }

    do {
      try data.write(to: url, options: .atomic)
      return true
    } catch {
      Logger.log(.error, "Failed to save the file")
      return false
    }
  }
}

// MARK: - Private

private extension EditorViewController {
  final class UserDefinedMenuItem: NSMenuItem {
    var stateGetterID: String?

    override var image: NSImage? {
      didSet {
        ensureImageVisibility()
      }
    }
  }

  var contentHeight: Double {
    view.bounds.height - view.safeAreaInsets.top
  }

  var findPanelHeight: Double {
    switch findPanel.mode {
    case .hidden: return 0
    case .find: return findPanel.frame.height
    case .replace: return findPanel.frame.height + replacePanel.frame.height
    }
  }

  var findPanelRect: CGRect {
    CGRect(
      x: 0,
      y: contentHeight - (findPanel.mode == .hidden ? 0 : findPanel.frame.height),
      width: view.bounds.width,
      height: findPanel.frame.height
    )
  }

  var replacePanelRect: CGRect {
    CGRect(
      x: findPanelRect.minX,
      y: findPanelRect.minY - (findPanel.mode == .replace ? replacePanel.frame.height : 0),
      width: findPanel.frame.width,
      height: findPanel.frame.height - findPanel.searchField.frame.minY
    )
  }

  var panelDividerRect: CGRect {
    let offset: Double = {
      if findPanel.mode == .hidden {
        return contentHeight - panelDivider.length
      }

      return (findPanel.mode == .replace ? replacePanelRect : findPanelRect).minY
    }()

    return CGRect(
      x: 0,
      y: offset,
      width: view.frame.width,
      height: panelDivider.length
    )
  }

  @objc func windowDidBecomeMain(_ notification: Notification) {
    guard (notification.object as? NSWindow) == view.window else {
      return
    }

    updateWindowColors(.current)

    if AppRuntimeConfig.nativeSearchQuerySync {
      updateNativeSearchQuery()
    }
  }

  @objc func windowDidResignMain(_ notification: Notification) {
    guard (notification.object as? NSWindow) == view.window else {
      return
    }

    updateWindowColors(.current)
  }

  @objc func popoverDidShow(_ notification: Notification) {
    guard let popover = notification.object as? NSPopover else {
      return
    }

    guard popover.sourceView?.belongs(to: view) == true else {
      return
    }

    presentedPopover = popover
  }
}
