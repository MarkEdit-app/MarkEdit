//
//  RoundedNavigateButtons.swift
//
//  Created by cyan on 12/17/22.
//

import AppKit

public final class RoundedNavigateButtons: RoundedButtonGroup {
  private enum Constants {
    static let chevronBackward = "chevron.backward"
    static let chevronForward = "chevron.forward"
    static let iconWidth: Double = 12
    static let iconHeight: Double = 12
  }

  public init(
    previousAction: @escaping (() -> Void),
    nextAction: @escaping (() -> Void),
    previousAccessibilityLabel: String,
    nextAccessibilityLabel: String
  ) {
    let previousButton = IconOnlyButton(
      symbolName: Constants.chevronBackward,
      iconWidth: Constants.iconWidth,
      iconHeight: Constants.iconHeight,
      accessibilityLabel: previousAccessibilityLabel
    )

    let nextButton = IconOnlyButton(
      symbolName: Constants.chevronForward,
      iconWidth: Constants.iconWidth,
      iconHeight: Constants.iconHeight,
      accessibilityLabel: nextAccessibilityLabel
    )

    previousButton.addAction(previousAction)
    nextButton.addAction(nextAction)

    super.init(leadingButton: previousButton, trailingButton: nextButton)
    self.frame = CGRect(x: 0, y: 0, width: 72, height: 0)
  }
}
