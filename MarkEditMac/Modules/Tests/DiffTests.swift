//
//  DiffTests.swift
//
//  Created by cyan on 12/28/26.
//

import DiffKit
import XCTest

@MainActor
final class DiffTests: XCTestCase {
  func testLinesGroupChangesAndPreserveLineEndings() {
    let results = Diff.compute(
      oldValue: "title\r\n\r\nold\nextra\nend",
      newValue: "title\r\n\r\nnew\nend",
      mode: .lines
    )

    XCTAssertEqual(results, [
      .init(.unchanged, "title\r\n\r\n"),
      .init(.removed, "old\nextra\n"),
      .init(.added, "new\n"),
      .init(.unchanged, "end"),
    ])
  }

  func testWordsKeepMarkdownDelimitersAndWhitespace() {
    let results = Diff.compute(oldValue: "**bold** text", newValue: "**bolder**  text", mode: .words)
    XCTAssertEqual(results.map(\.value), ["**", "bold", "bolder", "**", " ", "  ", "text"])
  }

  func testWordChangesWithoutSpaces() {
    let results = Diff.compute(oldValue: "我喜欢苹果。", newValue: "我喜欢香蕉。", mode: .words)
    XCTAssertEqual(results.map(\.value), ["我喜欢", "苹果", "香蕉", "。"])
  }

  func testCharactersKeepEmojiIntact() {
    let results = Diff.compute(oldValue: "a👍🏻b", newValue: "a👍🏽b!", mode: .chars)
    XCTAssertEqual(results, [
      .init(.unchanged, "a"),
      .init(.removed, "👍🏻"),
      .init(.added, "👍🏽"),
      .init(.unchanged, "b"),
      .init(.added, "!"),
    ])
  }

  func testInsertionAndDeletionBetweenMatchingEnds() {
    let text = "first\nlast\n"
    let expanded = "first\none\ntwo\nlast\n"
    for mode in Diff.Mode.allCases {
      XCTAssertEqual(Diff.compute(oldValue: text, newValue: expanded, mode: mode), [
        .init(.unchanged, "first\n"),
        .init(.added, "one\ntwo\n"),
        .init(.unchanged, "last\n"),
      ])

      XCTAssertEqual(Diff.compute(oldValue: expanded, newValue: text, mode: mode), [
        .init(.unchanged, "first\n"),
        .init(.removed, "one\ntwo\n"),
        .init(.unchanged, "last\n"),
      ])
    }
  }

  func testEmptyAndUnchangedText() {
    let text = "Hello, 世界!\n"
    for mode in Diff.Mode.allCases {
      XCTAssertTrue(Diff.compute(oldValue: "", newValue: "", mode: mode).isEmpty)
      XCTAssertEqual(Diff.compute(oldValue: "", newValue: text, mode: mode), [.init(.added, text)])
      XCTAssertEqual(Diff.compute(oldValue: text, newValue: "", mode: mode), [.init(.removed, text)])
      XCTAssertEqual(Diff.compute(oldValue: text, newValue: text, mode: mode), [.init(.unchanged, text)])
    }
  }
}
