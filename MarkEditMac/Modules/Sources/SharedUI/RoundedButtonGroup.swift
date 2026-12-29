//
//  RoundedButtonGroup.swift
//
//  Created by cyan on 12/27/22.
//

import AppKit

/**
 Rounded button group with two buttons and a divider in the middle.
 */
open class RoundedButtonGroup: NSView {
  public var isEnabled: Bool = false {
    didSet {
      updateAppearance()
    }
  }

  private let leadingButton: NonBezelButton
  private let trailingButton: NonBezelButton
  private let dividerView = DividerView(color: .plainButtonBorder)

  public init(leadingButton: NonBezelButton, trailingButton: NonBezelButton) {
    self.leadingButton = leadingButton
    self.trailingButton = trailingButton
    super.init(frame: .zero)

    wantsLayer = true
    layer?.masksToBounds = true
    layer?.cornerRadius = Constants.cornerRadius

    addSubview(leadingButton)
    addSubview(trailingButton)
    addSubview(dividerView)

    // Create a "segmented control"-like highlighted state
    for button in [leadingButton, trailingButton] {
      button.focusRingRadius = Constants.cornerRadius
      button.modernCornerRadius = Constants.cornerRadius
      button.modernStateChanged = { [weak self] isHighlighted in
        self?.dividerView.isHidden = isHighlighted
      }
    }

    isEnabled = false
    updateAppearance()
  }

  @available(*, unavailable)
  public required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  public func setBackgroundColor(_ color: NSColor) {
    leadingButton.layerBackgroundColor = color
    trailingButton.layerBackgroundColor = color
  }

  override public func layout() {
    super.layout()
    let isRTL = userInterfaceLayoutDirection == .rightToLeft
    let halves = bounds.divided(atDistance: bounds.width * 0.5, from: isRTL ? .maxXEdge : .minXEdge)
    leadingButton.frame = halves.slice
    trailingButton.frame = halves.remainder
    leadingButton.focusRingCorners = isRTL ? .right : .left
    trailingButton.focusRingCorners = isRTL ? .left : .right

    let margin: Double = 4
    dividerView.frame = CGRect(
      x: (frame.width - dividerView.length) * 0.5,
      y: margin,
      width: dividerView.length,
      height: frame.height - margin * 2
    )
  }

  override public func hitTest(_ point: CGPoint) -> NSView? {
    isEnabled ? super.hitTest(point) : nil
  }
}

// MARK: - Private

private extension RoundedButtonGroup {
  enum Constants {
    static let cornerRadius: Double = 5
  }

  func updateAppearance() {
    let alphaValue: Double = isEnabled ? 1.0 : 0.4
    for button in [leadingButton, trailingButton] {
      button.isEnabled = isEnabled
      button.alphaValue = alphaValue
    }
  }
}
