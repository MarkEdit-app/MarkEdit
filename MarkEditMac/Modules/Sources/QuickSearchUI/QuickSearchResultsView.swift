//
//  QuickSearchResultsView.swift
//
//  Created by cyan on 10/11/26.
//

import AppKit
import AppKitExtensions

final class QuickSearchResultsView: NSView {
  var isEnabled = true

  var preferredHeight: Double {
    let rowsHeight = min(Double(items.count) * 52 + 16, 7.5 * 52 + 8)
    return (items.isEmpty && messageField.isHidden ? 0 : rowsHeight) + (messageField.isHidden ? 0 : 48)
  }

  private let tableView = ResultsTableView()
  private let scrollView = NSScrollView()
  private let messageField = NSTextField(wrappingLabelWithString: "")
  private let separator = NSBox()
  private let onActivate: (String) -> Void
  private var items: [QuickSearchItem] = []
  private var hasExplicitSelection = false

  init(onActivate: @escaping (String) -> Void) {
    self.onActivate = onActivate
    super.init(frame: .zero)
    isHidden = true

    let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("result"))
    tableView.addTableColumn(column)
    tableView.headerView = nil
    tableView.backgroundColor = .clear
    tableView.style = .plain
    tableView.rowHeight = 52
    tableView.intercellSpacing = .zero
    tableView.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
    tableView.delegate = self
    tableView.dataSource = self
    tableView.target = self
    tableView.action = #selector(activateClickedRow)
    tableView.autoresizingMask = [.width]

    scrollView.documentView = tableView
    scrollView.automaticallyAdjustsContentInsets = false

    // Counteract content padding for the scrollbar, but keep the rows inset
    let isRTL = scrollView.userInterfaceLayoutDirection == .rightToLeft
    scrollView.scrollerInsets = NSEdgeInsets(
      top: 0,
      left: isRTL ? -8 : 0,
      bottom: 0,
      right: isRTL ? 0 : -8
    )

    scrollView.drawsBackground = false
    scrollView.hasVerticalScroller = true
    scrollView.autohidesScrollers = true
    addSubview(scrollView)

    messageField.font = .systemFont(ofSize: 12)
    messageField.textColor = .secondaryLabelColor
    messageField.maximumNumberOfLines = 3
    messageField.isHidden = true
    addSubview(messageField)

    separator.boxType = .separator
    addSubview(separator)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func layout() {
    super.layout()

    let messageHeight: Double = messageField.isHidden ? 0 : 48
    messageField.frame = CGRect(x: 12, y: 8, width: max(0, bounds.width - 24), height: messageHeight)

    let scrollHeight = max(0, bounds.height - messageHeight)
    let padding = min(8, scrollHeight * 0.5)
    let insets = NSEdgeInsets(top: padding, left: 8, bottom: padding, right: 8)

    // Reduce padding before shrinking so it never exceeds the scroll viewport
    if scrollHeight < scrollView.bounds.height {
      scrollView.contentInsets = insets
    }

    scrollView.frame = CGRect(
      x: 0,
      y: messageHeight,
      width: bounds.width,
      height: scrollHeight
    )

    scrollView.contentInsets = insets
    tableView.sizeLastColumnToFit()
    separator.frame = CGRect(x: 12, y: max(0, bounds.height - 1), width: max(0, bounds.width - 24), height: 1)
  }

  func update(_ items: [QuickSearchItem], message: String?, preserveSelection: Bool) {
    let selectedID: String? = if self.items.indices.contains(tableView.selectedRow) {
      self.items[tableView.selectedRow].id
    } else {
      nil
    }

    let itemsChanged = self.items != items
    self.items = items
    messageField.stringValue = message ?? ""
    messageField.toolTip = message
    messageField.isHidden = message == nil
    isHidden = items.isEmpty && message == nil

    if itemsChanged {
      tableView.reloadData()
    }

    if itemsChanged || !preserveSelection {
      // Keep the top result selected as sources arrive, unless the user has navigated
      let index = preserveSelection && hasExplicitSelection ? items.firstIndex { $0.id == selectedID } : nil
      hasExplicitSelection = index != nil

      if !items.isEmpty {
        tableView.selectRowIndexes(IndexSet(integer: index ?? 0), byExtendingSelection: false)
        tableView.scrollRowToVisible(index ?? 0)
      } else {
        tableView.deselectAll(nil)
      }
    }

    needsLayout = true
  }

  func moveSelection(by offset: Int) {
    guard isEnabled, !items.isEmpty else {
      return
    }

    let index = min(max(tableView.selectedRow + offset, 0), items.count - 1)
    hasExplicitSelection = true
    tableView.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
    tableView.scrollRowToVisible(index)
  }

  func activateSelection() {
    guard isEnabled else {
      return
    }

    guard items.indices.contains(tableView.selectedRow) else {
      NSSound.beep()
      return
    }

    onActivate(items[tableView.selectedRow].id)
  }

  @objc private func activateClickedRow() {
    guard tableView.clickedRow >= 0 else {
      return
    }

    hasExplicitSelection = true
    activateSelection()
  }
}

extension QuickSearchResultsView: NSTableViewDataSource, NSTableViewDelegate {
  func numberOfRows(in tableView: NSTableView) -> Int {
    items.count
  }

  func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
    let identifier = NSUserInterfaceItemIdentifier("resultCell")
    let cell = (tableView.makeView(withIdentifier: identifier, owner: nil) as? ResultCell) ?? ResultCell()
    cell.identifier = identifier

    cell.configure(
      items[row],
      selected: row == tableView.selectedRow
    )

    return cell
  }

  func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
    ResultRow()
  }

  func tableViewSelectionDidChange(_ notification: Notification) {
    updateSelectionAppearance()
  }

  func tableViewSelectionIsChanging(_ notification: Notification) {
    updateSelectionAppearance()
  }

  private func updateSelectionAppearance() {
    tableView.enumerateAvailableRowViews { _, row in
      guard let cell = tableView.view(atColumn: 0, row: row, makeIfNecessary: false) as? ResultCell else {
        return
      }

      cell.configure(items[row], selected: row == tableView.selectedRow)
    }
  }
}

// MARK: - Private

private final class ResultsTableView: NSTableView {
  override var acceptsFirstResponder: Bool {
    false
  }
}

private final class ResultRow: NSTableRowView {
  private let selectionBackground = NSView()

  override var isSelected: Bool {
    didSet {
      selectionBackground.isHidden = !isSelected
    }
  }

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)

    selectionBackground.layerBackgroundColor = .selectedContentBackgroundColor
    selectionBackground.layer?.cornerCurve = .continuous
    selectionBackground.layer?.cornerRadius = 12
    selectionBackground.isHidden = !isSelected
    addSubview(selectionBackground, positioned: .below, relativeTo: nil)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func layout() {
    super.layout()
    selectionBackground.frame = bounds.insetBy(dx: 0, dy: 2)
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    selectionBackground.layerBackgroundColor = .selectedContentBackgroundColor
  }

  override func drawSelection(in dirtyRect: NSRect) {}
}

private final class ResultCell: NSTableCellView {
  private let iconBackground = NSView()
  private let iconGlyph = NSImageView()
  private var fullTitle = NSAttributedString()
  private let title = NSTextField(labelWithString: "")
  private let shortcutHint = NSTextField(labelWithString: "")
  private let subtitle = NSTextField(labelWithString: "")
  private lazy var titleTrailing = title.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10)
  private lazy var titleBeforeShortcut = title.trailingAnchor.constraint(equalTo: shortcutHint.leadingAnchor, constant: -12)
  private var item: QuickSearchItem?
  private var selected = false

  init() {
    super.init(frame: .zero)

    iconBackground.wantsLayer = true
    iconBackground.layer?.cornerCurve = .continuous
    iconBackground.layer?.cornerRadius = 6

    title.maximumNumberOfLines = 1
    title.lineBreakMode = .byTruncatingTail
    title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

    shortcutHint.font = .systemFont(ofSize: NSFont.systemFontSize)
    shortcutHint.maximumNumberOfLines = 1
    shortcutHint.setContentHuggingPriority(.required, for: .horizontal)
    shortcutHint.setContentCompressionResistancePriority(.required, for: .horizontal)

    subtitle.maximumNumberOfLines = 1
    subtitle.lineBreakMode = .byTruncatingMiddle
    subtitle.font = .systemFont(ofSize: 12)

    for view in [iconBackground, iconGlyph, title, shortcutHint, subtitle] {
      view.translatesAutoresizingMaskIntoConstraints = false
      addSubview(view)
    }

    NSLayoutConstraint.activate([
      iconBackground.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
      iconBackground.centerYAnchor.constraint(equalTo: centerYAnchor),
      iconBackground.widthAnchor.constraint(equalToConstant: 28),
      iconBackground.heightAnchor.constraint(equalTo: iconBackground.widthAnchor),
      iconGlyph.centerXAnchor.constraint(equalTo: iconBackground.centerXAnchor),
      iconGlyph.centerYAnchor.constraint(equalTo: iconBackground.centerYAnchor),

      title.leadingAnchor.constraint(equalTo: iconBackground.trailingAnchor, constant: 12),
      titleTrailing,
      title.topAnchor.constraint(equalTo: topAnchor, constant: 7),

      shortcutHint.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
      shortcutHint.centerYAnchor.constraint(equalTo: centerYAnchor),

      subtitle.leadingAnchor.constraint(equalTo: title.leadingAnchor),
      subtitle.trailingAnchor.constraint(equalTo: title.trailingAnchor),
      subtitle.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 2),
    ])
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()

    if let item {
      configure(item, selected: selected)
    }
  }

  override func layout() {
    super.layout()
    updateTitle()
    updateSubtitle()
  }

  func configure(_ item: QuickSearchItem, selected: Bool) {
    self.item = item
    self.selected = selected

    iconGlyph.image = .with(symbolName: item.iconName, pointSize: 18)
    iconGlyph.contentTintColor = selected ? .selectedContentBackgroundColor : .white
    iconBackground.layerBackgroundColor = selected ? .white : item.iconColor

    let paragraphStyle = NSMutableParagraphStyle()
    paragraphStyle.lineBreakMode = .byTruncatingTail

    let text = NSMutableAttributedString(string: singleLine(item.title), attributes: [
      .paragraphStyle: paragraphStyle,
      .font: NSFont.systemFont(ofSize: 15),
      .foregroundColor: selected
        ? NSColor.white.withAlphaComponent(0.85)
        : NSColor.labelColor.resolvedColor(with: effectiveAppearance).withAlphaComponent(0.75),
    ])

    for range in item.highlightedRanges {
      text.addAttributes([
        .font: NSFont.systemFont(ofSize: 15, weight: .semibold),
        .foregroundColor: selected ? NSColor.white : NSColor.labelColor,
      ], range: range)
    }

    fullTitle = text
    updateTitle()

    var shortcutAttributes: [NSAttributedString.Key: Any] = [:]
    shortcutAttributes[.font] = shortcutHint.font

    let shortcutText = NSMutableAttributedString(
      string: item.shortcutHint ?? "",
      attributes: shortcutAttributes
    )

    // Space modifier symbols, not letters within fn, mic, or F12; UTF-16 offsets match NSRange
    for (index, character) in shortcutText.string.utf16.enumerated()
      where [0x2303, 0x2325, 0x21E7, 0x2318].contains(character) {
      shortcutText.addAttribute(.kern, value: 2.0, range: NSRange(location: index, length: 1))
    }

    shortcutHint.attributedStringValue = shortcutText
    shortcutHint.isHidden = shortcutHint.stringValue.isEmpty
    shortcutHint.textColor = selected ? .white.withAlphaComponent(0.7) : .secondaryLabelColor

    titleTrailing.isActive = false
    titleBeforeShortcut.isActive = false
    (shortcutHint.isHidden ? titleTrailing : titleBeforeShortcut).isActive = true

    updateSubtitle()
    toolTip = item.subtitle
    setAccessibilityLabel([item.title, item.subtitle, item.shortcutHint].compactMap { $0 }.joined(separator: ", "))
  }

  // MARK: - Private

  private func updateTitle() {
    let displayText = item?.titleFocusRange.map { compactTitle(fullTitle, focus: $0) } ?? fullTitle
    if !title.attributedStringValue.isEqual(to: displayText) {
      title.attributedStringValue = displayText
    }
  }

  private func compactTitle(_ text: NSAttributedString, focus: NSRange) -> NSAttributedString {
    let width = title.cell?.drawingRect(forBounds: title.bounds).width ?? title.bounds.width
    guard width > 0 else {
      return text
    }

    let string = text.string as NSString
    let match = string.rangeOfComposedCharacterSequences(for: focus)
    let end = NSMaxRange(match)
    let ellipsis = NSAttributedString(string: "\u{2026}", attributes: text.attributes(at: 0, effectiveRange: nil))
    // Reserve space for AppKit's trailing ellipsis when more text follows the match.
    let available = width - (end < text.length ? ellipsis.size().width : 0)
    let leading = text.attributedSubstring(from: NSRange(location: 0, length: end))
    guard leading.size().width > available else {
      return text
    }

    var start = 0
    while start < match.location {
      // Halve the remaining prefix without splitting composed characters.
      let middle = (start + match.location) / 2
      start = NSMaxRange(string.rangeOfComposedCharacterSequence(at: middle))
      let excerpt = NSMutableAttributedString(attributedString: ellipsis)
      excerpt.append(text.attributedSubstring(from: NSRange(location: start, length: end - start)))
      if excerpt.size().width <= available {
        excerpt.append(text.attributedSubstring(from: NSRange(location: end, length: text.length - end)))
        return excerpt
      }
    }

    return text.attributedSubstring(from: match)
  }

  private func updateSubtitle() {
    guard let item else {
      return
    }

    let subtitleStyle = NSMutableParagraphStyle()
    subtitleStyle.lineBreakMode = .byTruncatingMiddle

    let subtitleText = NSMutableAttributedString(string: singleLine(item.subtitle), attributes: [
      .paragraphStyle: subtitleStyle,
      .font: NSFont.systemFont(ofSize: 12),
      .foregroundColor: selected ? NSColor.white.withAlphaComponent(0.7) : NSColor.secondaryLabelColor,
    ])

    for range in item.subtitleHighlightedRanges {
      subtitleText.addAttributes([
        .font: NSFont.systemFont(ofSize: 12, weight: .semibold),
        .foregroundColor: selected ? NSColor.white : NSColor.labelColor,
      ], range: range)
    }

    let displayText = compactSubtitle(subtitleText, item: item)
    if !subtitle.attributedStringValue.isEqual(to: displayText) {
      subtitle.attributedStringValue = displayText
    }
  }

  private func compactSubtitle(_ text: NSAttributedString, item: QuickSearchItem) -> NSAttributedString {
    let width = subtitle.cell?.drawingRect(forBounds: subtitle.bounds).width ?? subtitle.bounds.width
    // Reserve highlight width so the breadcrumb stays stable as the query changes
    let fits: (NSAttributedString) -> Bool = { text in
      (text.string as NSString).size(withAttributes: [
        .font: NSFont.systemFont(ofSize: 12, weight: .semibold),
      ]).width <= width
    }

    guard let focus = item.subtitleFocusRange, width > 0, !fits(text) else {
      return text
    }

    var attributes = text.attributes(at: 0, effectiveRange: nil)
    attributes[.font] = NSFont.systemFont(ofSize: 12)
    attributes[.foregroundColor] = selected ? NSColor.white.withAlphaComponent(0.7) : NSColor.secondaryLabelColor

    let prefix = focus.location > 0 ? "\u{2026} \u{203A} " : ""
    let shortened = NSMutableAttributedString(string: prefix, attributes: attributes)
    shortened.append(text.attributedSubstring(from: NSRange(
      location: focus.location, length: text.length - focus.location
    )))

    if fits(shortened) {
      return shortened
    }

    let folder = text.attributedSubstring(from: focus)
    let length = item.title.utf16.count - (item.title.hasSuffix("/") ? 1 : 0) // "/" is an indicator
    let filename = NSRange(location: text.length - length, length: length)
    let compact = NSMutableAttributedString(string: prefix, attributes: attributes)
    compact.append(folder)

    let separator = filename.location - NSMaxRange(focus) > 3 ? " \u{203A} \u{2026} \u{203A} " : " \u{203A} "
    compact.append(NSAttributedString(string: separator, attributes: attributes))
    compact.append(text.attributedSubstring(from: filename))

    if fits(compact) {
      return compact
    }

    // The filename is already shown in the title,
    // give the matching folder priority in narrow rows.
    guard !fits(folder), let firstMatch = item.subtitleHighlightedRanges.first else {
      return folder
    }

    let match = item.subtitleHighlightedRanges.reduce(firstMatch, NSUnionRange)
    let excerpt = NSMutableAttributedString(string: match.location > focus.location ? "\u{2026}" : "", attributes: attributes)
    excerpt.append(text.attributedSubstring(from: match))

    if NSMaxRange(match) < NSMaxRange(focus) {
      excerpt.append(NSAttributedString(string: "\u{2026}", attributes: attributes))
    }

    if fits(excerpt) {
      return excerpt
    }

    let highlights = NSMutableAttributedString(string: "", attributes: attributes)
    var end = focus.location
    for range in item.subtitleHighlightedRanges {
      if range.location > end {
        highlights.append(NSAttributedString(string: "\u{2026}", attributes: attributes))
      }

      highlights.append(text.attributedSubstring(from: range))
      end = NSMaxRange(range)
    }

    if end < NSMaxRange(focus) {
      highlights.append(NSAttributedString(string: "\u{2026}", attributes: attributes))
    }

    return highlights
  }

  private func singleLine(_ text: String) -> String {
    // Replace each separator separately to preserve UTF-16 highlight offsets
    text.replacingOccurrences(
      of: "[\\r\\n\\u0085\\u2028\\u2029]",
      with: " ",
      options: .regularExpression
    )
  }
}
