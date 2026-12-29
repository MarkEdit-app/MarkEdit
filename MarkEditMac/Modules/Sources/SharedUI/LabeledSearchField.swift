//
//  LabeledSearchField.swift
//
//  Created by cyan on 12/19/22.
//

import AppKit
import AppKitExtensions

public final class LabeledSearchField: NSSearchField {
  private let bezelView = BezelView(cornerRadius: Constants.bezelCornerRadius)

  // To render custom icons in modern style due to the unwanted bezel added by Apple
  private lazy var searchIconView = CustomIconView()
  private lazy var cancelIconView: CustomIconView = {
    let view = CustomIconView()
    view.isHidden = true

    return view
  }()

  private let labelView = {
    let label = LabelView(frame: .zero)
    label.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
    label.textColor = .secondaryLabelColor
    return label
  }()

  public init() {
    super.init(frame: .zero)

    usesSingleLineMode = false
    focusRingType = .exterior

    addSubview(bezelView)
    addSubview(labelView)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override public var searchTextBounds: NSRect {
    let textBounds = super.searchTextBounds
    let labelWidth = labelView.frame.width
    guard !labelView.stringValue.isEmpty, labelWidth < textBounds.width else {
      return textBounds
    }

    let trailingEdge: CGRectEdge = userInterfaceLayoutDirection == .rightToLeft ? .minXEdge : .maxXEdge
    return textBounds.divided(atDistance: labelWidth, from: trailingEdge).remainder
  }

  override public func layout() {
    super.layout()
    bezelView.frame = bounds

    let isRTL = userInterfaceLayoutDirection == .rightToLeft
    labelView.isHidden = labelView.stringValue.isEmpty || labelView.frame.width >= super.searchTextBounds.width
    labelView.frame.origin = CGPoint(
      x: isRTL ? cancelButtonBounds.maxX + 2 : cancelButtonBounds.minX - labelView.frame.width - 2,
      y: (frame.height - labelView.frame.height) * 0.5
    )

    // To completely remove the unnecessary capsule-style border
    if let view = modernBezelView {
      renderCustomIcons(modernBezel: view)
    } else if #unavailable(macOS 27.0) {
      // [macOS 27] Revisit this later
      #if DEBUG
        assertionFailure("Missing AppKitSearchField in NSSearchField")
      #endif
    }
  }

  override public func draw(_ dirtyRect: CGRect) {
    // Ignore the bezel and background color by only drawing interior
    cell?.drawInterior(withFrame: bounds, in: self)
  }

  override public func drawFocusRingMask() {
    // Custom focus ring drawing mostly because macOS Tahoe needs this
    NSBezierPath(
      roundedRect: bounds,
      xRadius: Constants.bezelCornerRadius,
      yRadius: Constants.bezelCornerRadius
    ).fill()
  }

  override public var stringValue: String {
    get {
      super.stringValue
    }
    set {
      super.stringValue = newValue
      updateCustomCancelIcon()
    }
  }

  override public func textDidChange(_ notification: Notification) {
    super.textDidChange(notification)
    updateCustomCancelIcon()
  }

  public func updateLabel(text: String) {
    labelView.stringValue = text
    labelView.sizeToFit()
    needsLayout = true
  }

  public func setSearchIconColor(_ tintColor: NSColor?) {
    let buttonCell = searchButtonCell
    let iconImage = buttonCell?.image?.copy() as? NSImage
    iconImage?.setTintColor(tintColor)

    // Must clear first
    buttonCell?.image = nil
    buttonCell?.image = iconImage

    searchIconView.image = nil
    searchIconView.image = iconImage

    needsDisplay = true
  }
}

// MARK: - Private

private extension LabeledSearchField {
  enum Constants {
    static let bezelCornerRadius: Double = 6.0
  }

  func renderCustomIcons(modernBezel: NSView) {
    // This is used for styling only, user interactions are not handled here
    modernBezel.isHidden = true

    searchIconView.image = searchButtonCell?.image
    searchIconView.frame = customIconBounds(for: searchButtonBounds)

    cancelIconView.image = cancelButtonCell?.image
    cancelIconView.frame = customIconBounds(for: cancelButtonBounds)

    if searchIconView.superview == nil {
      addSubview(searchIconView)
    }

    if cancelIconView.superview == nil {
      addSubview(cancelIconView)
    }

    updateCustomCancelIcon()
  }

  func updateCustomCancelIcon() {
    cancelIconView.isHidden = stringValue.isEmpty
  }

  func customIconBounds(for cellRect: CGRect) -> CGRect {
    CGRect(x: cellRect.minX, y: 0, width: cellRect.width, height: frame.height)
  }
}

private class CustomIconView: NSImageView {
  override func hitTest(_ point: CGPoint) -> NSView? {
    nil
  }

  override func isAccessibilityElement() -> Bool {
    false
  }

  override func accessibilityRole() -> NSAccessibility.Role? {
    .none
  }
}
