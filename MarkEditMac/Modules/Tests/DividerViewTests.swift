//
//  DividerViewTests.swift
//
//  Created by cyan on 10/9/26.
//

import AppKit
import XCTest
@testable import SharedUI

@MainActor
final class DividerViewTests: XCTestCase {
  func testRoundedButtonGroupDividerPreservesBothButtonTargets() throws {
    let leading = NonBezelButton(frame: .zero)
    let trailing = NonBezelButton(frame: .zero)
    let group = RoundedButtonGroup(leadingButton: leading, trailingButton: trailing)
    group.frame = CGRect(x: 0, y: 0, width: 100, height: 24)
    group.isEnabled = true

    for direction in [NSUserInterfaceLayoutDirection.leftToRight, .rightToLeft] {
      group.userInterfaceLayoutDirection = direction
      group.layout()

      let (left, right) = direction == .leftToRight ? (leading, trailing) : (trailing, leading)
      XCTAssertEqual(left.focusRingCorners, .left)
      XCTAssertEqual(right.focusRingCorners, .right)

      for (x, button) in [(49.75, left), (50.25, right)] {
        let hit = try XCTUnwrap(group.hitTest(CGPoint(x: x, y: 12)))
        XCTAssertTrue(hit === button || hit.isDescendant(of: button))
      }
    }

    group.isEnabled = false
    XCTAssertNil(group.hitTest(CGPoint(x: 50, y: 12)))
  }
}
