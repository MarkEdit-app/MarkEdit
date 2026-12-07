//
//  ExtensionsViewController.swift
//  MarkEditMac
//
//  Created by cyan on 7/14/26.
//

import AppKit
import AppKitExtensions
import ExtensionCore
import SharedUI
import SwiftUI
import Observation

@Observable
@MainActor
final class ExtensionsListInteraction {
  var updatePopoverItemID: String?
  var inlineUpdateItemIDs: Set<String> = []
}

/// Hosts the extension list in an AppKit `NSTableView` (SwiftUI cells) for native
/// titlebar separators, drag-to-reorder, and row animations.
@MainActor
final class ExtensionsViewController: NSViewController {
  static let defaultContentRect = CGRect(x: 0, y: 0, width: 780, height: 580)

  let model: ExtensionsModel
  let scrollView = NSScrollView()
  let tableView = NSTableView()
  let listInteraction = ExtensionsListInteraction()
  let rowMeasurer = TableCellWrapper.Measurer()
  let rowMargin: Double = 20

  var displayedItems: [ExtensionsModel.Item] = [] {
    didSet {
      let displayedIDs = Set(displayedItems.map(\.id))
      rowMetrics = rowMetrics.filter { displayedIDs.contains($0.key) }
    }
  }

  var rowMetrics: [String: RowMetrics] = [:]
  var rowLayoutWidth: Double = 0
  var trailingControlWidths: [TrailingControlKey: Double] = [:]

  private var displayedMode: ExtensionsModel.Mode?
  private var displayedQuery: String
  private var pendingReveal: (id: String, destination: ExtensionsModel.Mode?)?
  private var isRunningProgressOverlay = false
  private var isPullRefreshing = false
  private var displayedRelaunch = false
  private var isAnimatingRelaunch = false
  private var highlightTask: Task<Void, Never>?

  private lazy var stateController = NSHostingController(
    rootView: ExtensionsStateView(model: model)
  )

  private lazy var relaunchController = NSHostingController(
    rootView: ExtensionsInfoBar(model: model)
  )

  init(model: ExtensionsModel) {
    self.model = model
    self.displayedMode = model.sidebarSelection
    self.displayedQuery = model.searchQuery
    super.init(nibName: nil, bundle: nil)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  deinit {
    NotificationCenter.default.removeObserver(self)
  }

  override func loadView() {
    view = NSView(frame: Self.defaultContentRect)
    configureTableView()
    configureAccessoryViews()
  }

  override func viewDidLoad() {
    super.viewDidLoad()
    displayedItems = model.loadingMessage == nil ? model.items : []
    displayedRelaunch = model.pendingRelaunch
    layoutContents()

    scrollView.layoutSubtreeIfNeeded()
    rowLayoutWidth = rowContentWidth
    tableView.reloadData()

    updateStateController()
    observeModelChanges()
  }

  override func viewDidLayout() {
    super.viewDidLayout()
    guard !isAnimatingRelaunch else {
      return
    }

    layoutContents()
    updateRowLayout()
  }
}

// MARK: - NSTableViewDataSource

extension ExtensionsViewController: NSTableViewDataSource {
  func numberOfRows(in tableView: NSTableView) -> Int {
    displayedItems.count
  }

  func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
    guard model.canReorderItems, row < displayedItems.count else {
      return nil
    }

    let item = NSPasteboardItem()
    item.setString(displayedItems[row].id, forType: .string)
    return item
  }

  func tableView(
    _ tableView: NSTableView,
    validateDrop info: any NSDraggingInfo,
    proposedRow row: Int,
    proposedDropOperation dropOperation: NSTableView.DropOperation
  ) -> NSDragOperation {
    guard model.canReorderItems,
          dropOperation == .above,
          info.draggingSource as? NSTableView === tableView else {
      return []
    }

    return .move
  }

  func tableView(
    _ tableView: NSTableView,
    acceptDrop info: any NSDraggingInfo,
    row: Int,
    dropOperation: NSTableView.DropOperation
  ) -> Bool {
    guard model.canReorderItems,
          let identifier = info.draggingPasteboard.string(forType: .string),
          let source = (displayedItems.firstIndex { $0.id == identifier })
    else {
      return false
    }

    let destination = source < row ? row - 1 : row
    guard destination != source else {
      return false
    }

    let moved = displayedItems.remove(at: source)
    displayedItems.insert(moved, at: destination)

    tableView.performBatchUpdates {
      tableView.moveRow(at: source, to: destination)
    }

    model.reorderInstalled(orderedIDs: displayedItems.map(\.id))
    return true
  }
}

// MARK: - NSTableViewDelegate

extension ExtensionsViewController: NSTableViewDelegate {
  func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
    false
  }

  func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
    guard displayedItems.indices.contains(row) else {
      return tableView.rowHeight
    }

    return fittingHeight(for: displayedItems[row])
  }

  func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
    let cell = tableView.makeView(withIdentifier: Constants.cellIdentifier, owner: self) as? TableCellWrapper ?? {
      let view = TableCellWrapper()
      view.identifier = Constants.cellIdentifier
      return view
    }()

    let item = displayedItems[row]
    cell.configure(rowContent(for: item) { [weak self] in
      guard let self, let row = self.displayedItems.firstIndex(where: { $0.id == item.id }) else {
        return
      }

      self.reloadRows(IndexSet(integer: row))
    })

    return cell
  }

  func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
    let rowView = tableView.makeView(withIdentifier: Constants.rowIdentifier, owner: self) as? TableRowWrapper ?? {
      let view = TableRowWrapper(horizontalMargin: rowMargin)
      view.identifier = Constants.rowIdentifier
      return view
    }()

    // Opaque fill so animating rows don't show each other's text through the crossfade
    rowView.backgroundColor = .windowBackgroundColor
    return rowView
  }
}

// MARK: - NSMenuDelegate

extension ExtensionsViewController: NSMenuDelegate {
  func menuNeedsUpdate(_ menu: NSMenu) {
    menu.removeAllItems()

    let clickedRow = tableView.clickedRow
    guard clickedRow >= 0, clickedRow < displayedItems.count else {
      return
    }

    let clickedItem = displayedItems[clickedRow]
    if clickedItem.canShowThemeSettings {
      menu.addItem(withTitle: Localized.Extension.reveal) { [model] in
        model.revealInstalledFile(clickedItem)
      }
    }

    guard !model.showsInstalledControls(for: clickedItem) else {
      return
    }

    if !menu.items.isEmpty {
      menu.addItem(.separator())
    }

    let registryLink = "https://markedit-app.github.io/extensions/#\(clickedItem.id)"
    menu.addItem(withTitle: Localized.Extension.copyRegistryLink) {
      NSPasteboard.general.overwrite(string: registryLink)
    }.toolTip = registryLink

    let installLink = "markedit://install-extension?id=\(clickedItem.id)"
    menu.addItem(withTitle: Localized.Extension.copyInstallLink) {
      NSPasteboard.general.overwrite(string: installLink)
    }.toolTip = installLink

    guard clickedItem.installed != nil else {
      return
    }

    menu.addItem(.separator())
    let item = menu.addItem(
      withTitle: Localized.Extension.uninstall,
      action: #selector(uninstallExtension(_:)),
      keyEquivalent: ""
    )

    item.representedObject = clickedItem.id
    item.target = self
  }
}

// MARK: - Refresh

extension ExtensionsViewController {
  func isBusyRefreshing() -> Bool {
    isRunningProgressOverlay || isPullRefreshing || model.loadingMessage != nil || model.phase == .loading
  }

  /// Explicit "Refresh": animate every row out, reconcile and refetch, then animate the fresh rows in.
  func refreshAnimated() {
    runWithProgressOverlay(message: Localized.Extension.refreshing) { [model] in
      await model.load(forceRefresh: true)
    }
  }

  /// Pull refresh keeps the list visible and uses only the native refresh indicator.
  @available(macOS 27.0, *)
  @objc private func pullToRefresh(_ sender: NSRefreshController) {
    guard !isPullRefreshing else {
      return
    }

    guard !isRunningProgressOverlay, !model.isBusy, model.phase != .loading else {
      sender.endRefreshing()
      return
    }

    isPullRefreshing = true
    updateStateController()

    Task { @MainActor [weak self, weak sender, model] in
      defer {
        sender?.endRefreshing()
        self?.isPullRefreshing = false
        self?.updateStateController()
      }

      await model.load(forceRefresh: true)
      self?.applyModelChanges()
    }
  }

  func updateAllAnimated() {
    runWithProgressOverlay(message: Localized.Extension.updating) { [model] in
      await model.updateAllExtensions()
    }
  }

  /// Adopts the current model snapshot before revealing a deep-linked item.
  func reveal(itemID: String) {
    guard model.loadingMessage == nil else {
      pendingReveal = (itemID, model.sidebarSelection)
      return
    }

    pendingReveal = nil
    let items = model.items
    let shouldReload = displayedMode != model.sidebarSelection ||
      displayedQuery != model.searchQuery ||
      displayedItems != items

    if shouldReload {
      displayedMode = model.sidebarSelection
      displayedQuery = model.searchQuery
      displayedItems = items
      tableView.reloadData()
    }

    scrollToItem(id: itemID)
  }
}

// MARK: - Private

private extension ExtensionsViewController {
  enum Constants {
    static let rowIdentifier = NSUserInterfaceItemIdentifier("ExtensionsRow")
    static let cellIdentifier = NSUserInterfaceItemIdentifier("ExtensionsRowCell")
    static let topContentInset: Double = 2 // [macOS 27] Prevent clipping of the blue ring on right-click
    static let overScrollInset: Double = 20
    static let overlayOpticalOffset: Double = 20
    static let minimumOverlayDuration: TimeInterval = 1.2
    static let highlightDuration: Duration = .seconds(1.5)
  }

  /// Height of the relaunch bar's SwiftUI content (forces a layout pass first).
  var relaunchBarHeight: Double {
    relaunchController.view.needsLayout = true
    relaunchController.view.layoutSubtreeIfNeeded()
    return relaunchController.view.fittingSize.height
  }

  func configureTableView() {
    let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("ExtensionsColumn"))
    column.resizingMask = .autoresizingMask
    tableView.addTableColumn(column)

    tableView.headerView = nil
    tableView.style = .plain
    tableView.backgroundColor = .clear
    tableView.selectionHighlightStyle = .none
    tableView.usesAutomaticRowHeights = false
    tableView.intercellSpacing = .zero
    tableView.dataSource = self
    tableView.delegate = self
    tableView.registerForDraggedTypes([.string])
    tableView.setDraggingSourceOperationMask(.move, forLocal: true)

    let menu = NSMenu()
    menu.delegate = self
    tableView.menu = menu

    scrollView.documentView = tableView
    scrollView.automaticallyAdjustsContentInsets = false
    scrollView.hasVerticalScroller = true
    scrollView.drawsBackground = true
    scrollView.backgroundColor = .windowBackgroundColor
    view.addSubview(scrollView)

    if #available(macOS 27.0, *) {
      let refreshController = NSRefreshController()
      refreshController.target = self
      refreshController.action = #selector(pullToRefresh(_:))
      scrollView.refreshController = refreshController
    }

    let contentView = scrollView.contentView
    contentView.postsBoundsChangedNotifications = true
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(scrollViewBoundsDidChange),
      name: NSView.boundsDidChangeNotification,
      object: contentView
    )
  }

  @objc func scrollViewBoundsDidChange(_ notification: Notification) {
    if listInteraction.updatePopoverItemID != nil {
      listInteraction.updatePopoverItemID = nil
    }

    guard !listInteraction.inlineUpdateItemIDs.isEmpty else {
      return
    }

    let inlineRows = IndexSet(listInteraction.inlineUpdateItemIDs.compactMap { id in
      displayedItems.firstIndex { $0.id == id }
    })

    listInteraction.inlineUpdateItemIDs.removeAll()
    if !inlineRows.isEmpty {
      reloadRows(inlineRows)
    }
  }

  func configureAccessoryViews() {
    addChild(relaunchController)
    view.addSubview(relaunchController.view)

    addChild(stateController)
    view.addSubview(stateController.view)
  }

  /// Re-arms observation of the model and applies the latest snapshot to the table.
  func observeModelChanges() {
    withObservationTracking {
      _ = model.sidebarSelection
      _ = model.items
      _ = model.phase
      _ = model.hasLoadedIndex
      _ = model.pendingRelaunch
      _ = model.loadingMessage
    } onChange: { [weak self] in
      Task { @MainActor in
        self?.applyModelChanges()
        self?.observeModelChanges()
      }
    }
  }

  func applyModelChanges() {
    // A whole-page overlay task animates the table itself, ignore the intermediate model changes
    guard !isRunningProgressOverlay else {
      return
    }

    let newItems = model.loadingMessage == nil ? model.items : []
    if model.sidebarSelection != displayedMode || model.searchQuery != displayedQuery {
      displayedMode = model.sidebarSelection
      displayedQuery = model.searchQuery
      listInteraction.updatePopoverItemID = nil
      listInteraction.inlineUpdateItemIDs.removeAll()
      displayedItems = newItems
      tableView.reloadData()

      if !newItems.isEmpty {
        scrollToRow(at: 0)
      }
    } else if newItems != displayedItems {
      animateDifference(to: newItems)
    }

    updateRelaunchBar()
    updateStateController()
    view.needsLayout = true

    if let pendingReveal, model.loadingMessage == nil {
      self.pendingReveal = nil
      if pendingReveal.destination == model.sidebarSelection {
        scrollToItem(id: pendingReveal.id)
      }
    }
  }

  /// Animates row insertions and removals; surviving rows update themselves in place.
  func animateDifference(to newItems: [ExtensionsModel.Item]) {
    let oldItems = displayedItems
    let oldIDs = Set(oldItems.map(\.id))
    displayedItems = newItems
    tableView.animateRows(from: oldItems, to: newItems)

    let resizedRows = IndexSet(newItems.indices.filter { index in
      oldIDs.contains(newItems[index].id) && needResizeRow(at: index, for: newItems[index])
    })

    reloadRows(resizedRows)
  }

  func scrollToItem(id: String) {
    guard let index = (displayedItems.firstIndex { $0.id == id }) else {
      return
    }

    scrollToRow(at: index)
    flashHighlight(itemID: id)
  }

  func scrollToRow(at index: Int) {
    tableView.needsLayout = true
    tableView.layoutSubtreeIfNeeded()

    let rowRect = tableView.rect(ofRow: index)
    let boundsOrigin = CGPoint(x: 0, y: rowRect.origin.y - scrollView.contentInsets.top)
    scrollView.contentView.setBoundsOrigin(boundsOrigin)
    scrollView.reflectScrolledClipView(scrollView.contentView)
  }

  /// Frame-based layout so content imposes no Auto Layout fitting size, keeping the window resizable.
  func layoutContents(animated: Bool = false) {
    let bounds = view.bounds
    let relaunchHeight = displayedRelaunch ? relaunchBarHeight : 0
    let relaunchFrame = CGRect(x: 0, y: 0, width: bounds.width, height: relaunchHeight)

    // The list fills the whole area; the translucent bar overlays its bottom edge
    let scrollFrame = CGRect(x: 0, y: 0, width: bounds.width, height: bounds.height)
    let topInset = view.safeAreaInsets.top

    // Bottom inset gives over-scroll room and lets the last row clear the overlay bar
    scrollView.contentInsets = NSEdgeInsets(
      top: topInset + Constants.topContentInset,
      left: 0,
      bottom: Constants.overScrollInset + relaunchHeight,
      right: 0
    )

    // Cancel the over-scroll breathing room
    scrollView.scrollerInsets = displayedRelaunch ? NSEdgeInsets(
      top: 0,
      left: 0,
      bottom: -Constants.overScrollInset,
      right: 0
    ) : NSEdgeInsets()

    // Center the state overlay, nudged up by an optical offset. It spans the full width
    // (SwiftUI centers the box) so long messages aren't clipped by a stale, narrower frame.
    let visibleHeight = max(0, bounds.height - topInset - relaunchHeight)
    let stateHeight = stateController.view.fittingSize.height
    let stateFrame = CGRect(
      x: 0,
      y: (relaunchHeight + (visibleHeight - stateHeight) / 2 + Constants.overlayOpticalOffset).rounded(),
      width: bounds.width,
      height: stateHeight
    )

    if animated {
      relaunchController.view.animator().frame = relaunchFrame
      scrollView.animator().frame = scrollFrame
      stateController.view.animator().frame = stateFrame
    } else {
      relaunchController.view.frame = relaunchFrame
      scrollView.frame = scrollFrame
      stateController.view.frame = stateFrame
    }
  }

  /// Shows the relaunch bar once a change is staged, sliding it up from the bottom edge.
  func updateRelaunchBar() {
    guard model.pendingRelaunch && !displayedRelaunch else {
      return
    }

    displayedRelaunch = true
    guard !AppDesign.reduceMotion else {
      layoutContents()
      return
    }

    // Start below the bottom edge, then slide up into place
    let barHeight = relaunchBarHeight
    relaunchController.view.frame = CGRect(x: 0, y: -barHeight, width: view.bounds.width, height: barHeight)
    isAnimatingRelaunch = true

    NSAnimationContext.runAnimationGroup { context in
      context.duration = 0.25
      context.timingFunction = CAMediaTimingFunction(name: .easeOut)
      layoutContents(animated: true)
    } completionHandler: { [weak self] in
      Task { @MainActor in
        self?.isAnimatingRelaunch = false
      }
    }
  }

  func updateStateController() {
    // Pull refresh owns loading feedback even when the list is empty
    stateController.view.isHidden = isPullRefreshing || !displayedItems.isEmpty
  }

  /// Empties the list to reveal the whole-page spinner, runs `action`, then animates the fresh rows in.
  func runWithProgressOverlay(message: String, action: @escaping () async -> Void) {
    guard !isBusyRefreshing() else {
      return
    }

    isRunningProgressOverlay = true
    model.loadingMessage = message

    let oldItems = displayedItems
    displayedItems = []
    tableView.animateRows(from: oldItems, to: [], removeAnimation: .effectFade)
    updateStateController()

    Task { @MainActor [weak self, model] in
      defer {
        model.loadingMessage = nil
        model.updateProgress = nil
      }

      let started = Date()
      await action()

      // Keep the spinner visible long enough to read, regardless of how fast the work finished
      let remaining = Constants.minimumOverlayDuration - Date().timeIntervalSince(started)
      if remaining > 0 {
        try? await Task.sleep(for: .seconds(remaining))
      }

      guard let self else {
        return
      }

      displayedMode = model.sidebarSelection
      displayedQuery = model.searchQuery
      displayedItems = model.items
      tableView.animateRows(from: [], to: displayedItems)

      updateRelaunchBar()
      updateStateController()

      isRunningProgressOverlay = false
      view.needsLayout = true
    }
  }

  /// Flashes the row, scrolling alone is easy to miss. The cell animates itself.
  func flashHighlight(itemID: String) {
    highlightTask?.cancel()
    model.highlightedItemID = itemID

    // Capture the model, the flag must be cleared even if this controller goes away
    highlightTask = Task { [model] in
      try? await Task.sleep(for: Constants.highlightDuration)
      guard !Task.isCancelled else {
        return
      }

      model.highlightedItemID = nil
    }
  }

  @objc func uninstallExtension(_ sender: NSMenuItem) {
    guard let id = sender.representedObject as? String, let item = (displayedItems.first { $0.id == id }) else {
      return
    }

    Task {
      await model.uninstallExtension(item)
    }
  }
}
