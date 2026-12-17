//
//  MarkdownAlertTests.swift
//
//  Created by cyan on 12/17/26.
//

import AppKit
import AppKitExtensions
import XCTest

@MainActor
final class MarkdownAlertTests: XCTestCase {
  func testMarkdownFitsNativeWidthForShortAndLongButtonTitles() throws {
    for title in ["OK", "Open the release notes for this version of MarkEdit in the browser"] {
      let makeAlert = {
        let alert = NSAlert()
        alert.messageText = "MarkEdit Update"
        alert.addButton(withTitle: title)
        return alert
      }

      let reference = makeAlert()
      reference.layout()

      let width = try XCTUnwrap(reference.window.contentView).layoutMarginsGuide.frame.width
      let alert = makeAlert()
      alert.markdownBody = "[Release notes](https://github.com/MarkEdit-app/MarkEdit/releases)"
      alert.layout()

      let content = try XCTUnwrap(alert.window.contentView)
      let body = try XCTUnwrap(alert.accessoryView as? NSScrollView)
      XCTAssertEqual(body.frame.width, width, accuracy: 1)
      XCTAssertEqual(content.layoutMarginsGuide.frame.width, width, accuracy: 1)
      XCTAssertFalse(body.hasVerticalScroller)

      let text = try XCTUnwrap(body.textView?.textStorage)
      XCTAssertNotNil(text.attribute(.link, at: 0, effectiveRange: nil))
    }
  }

  func testLongReleaseNotesScrollToLastLine() throws {
    let alert = NSAlert()
    alert.messageText = "MarkEdit Update"
    alert.addButton(withTitle: "Update Now")
    alert.addButton(withTitle: "View Release Page")
    alert.addButton(withTitle: "Remind Me Later")
    alert.addButton(withTitle: "Skip This Version")
    alert.markdownBody = String(repeating: "**Update**\n", count: 60) + "Last line"
    alert.layout()

    let body = try XCTUnwrap(alert.accessoryView as? NSScrollView)
    let textView = try XCTUnwrap(body.textView)
    let content = try XCTUnwrap(alert.window.contentView)
    let duplicate: NSTextView? = content.firstDescendant {
      $0 !== textView && $0.string == textView.string
    }

    XCTAssertNil(duplicate)
    for button in alert.buttons {
      let center = CGPoint(x: button.bounds.midX, y: button.bounds.midY)
      let hit = try XCTUnwrap(content.hitTest(button.convert(center, to: content.superview)))
      XCTAssertTrue(hit.isDescendant(of: button), button.title)
    }

    XCTAssertTrue(body.hasVerticalScroller)
    XCTAssertLessThan(body.contentSize.height, textView.frame.height)
    XCTAssertEqual(body.documentVisibleRect.minY, 0)

    // AppKit can scroll the focused text view after the initial layout
    if !NSApp.isFullKeyboardAccessEnabled {
      XCTAssertFalse(textView.canBecomeKeyView)
    }

    textView.scrollToEndOfDocument(nil)
    XCTAssertEqual(body.documentVisibleRect.maxY, textView.bounds.maxY, accuracy: 1)
  }
}
