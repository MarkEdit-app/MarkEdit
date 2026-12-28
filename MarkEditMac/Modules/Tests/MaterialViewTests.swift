//
//  MaterialViewTests.swift
//
//  Created by cyan on 6/25/26.
//

import XCTest
import AppKit
import AppKitExtensions
@testable import SharedUI

@MainActor
final class MaterialViewTests: XCTestCase {
  func testAppliesBackdropBlur() throws {
    let view = MaterialView()
    view.material = .titlebar
    view.backdropBlur = 7

    let window = makeWindow()
    defer { window.orderOut(nil) }
    window.contentView = view
    window.makeKeyAndOrderFront(nil)
    window.displayIfNeeded()

    guard let backdrop = view.effectView.layer?.layers(where: { (layer: CALayer) in
      layer.hasFilter(named: "gaussianBlur") || layer.name == "backdrop" || layer.className == "CABackdropLayer"
    }).first else {
      throw XCTSkip("The material backdrop is not realized in this environment")
    }

    XCTAssertTrue(backdrop.hasFilter(named: "gaussianBlur"))
    XCTAssertEqual(backdrop.value(forKeyPath: "filters.gaussianBlur.inputRadius") as? Double, 7.0)
  }

  /// The tint overlay paints when a tint color is set, and clears when it's removed.
  func testAppliesTint() {
    let view = MaterialView()
    view.frame = CGRect(x: 0, y: 0, width: 200, height: 100)

    let window = makeWindow()
    defer { window.orderOut(nil) }
    window.contentView?.addSubview(view)
    window.makeKeyAndOrderFront(nil)

    view.tintColor = .red
    XCTAssertNotNil(view.tintedView.layerBackgroundColor, "Expected the tint to be applied")

    view.tintColor = nil
    XCTAssertNil(view.tintedView.layerBackgroundColor, "Expected the tint to be cleared")
  }
}

// MARK: - Private

private extension MaterialViewTests {
  func makeWindow() -> NSWindow {
    NSWindow(
      contentRect: CGRect(x: 0, y: 0, width: 200, height: 100),
      styleMask: [.titled],
      backing: .buffered,
      defer: false
    )
  }
}
