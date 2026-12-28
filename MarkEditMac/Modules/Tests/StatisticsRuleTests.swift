//
//  StatisticsRuleTests.swift
//
//  Created by cyan on 4/15/26.
//

import XCTest
@testable import Statistics

final class StatisticsRuleTests: XCTestCase {
  func testCJKHanCharacters() {
    let rule = StatisticsRule(title: "CJK", icon: "character.textbox.zh", pattern: "\\p{Han}")
    XCTAssertEqual(rule.count(in: "你好世界"), 4)
    XCTAssertEqual(rule.count(in: "Hello World"), 0)
    XCTAssertEqual(rule.count(in: "Hello 你好 World"), 2)
  }

  func testInvalidPattern() {
    let rule = StatisticsRule(title: "Bad", icon: "xmark", pattern: "[invalid")
    XCTAssertEqual(rule.count(in: "anything"), 0)
  }

  func testEmptyText() {
    let rule = StatisticsRule(title: "CJK", icon: "character.textbox.zh", pattern: "\\p{Han}")
    XCTAssertEqual(rule.count(in: ""), 0)
  }

  func testDecodingFromJSON() throws {
    let json = """
    [
      {
        "title": "CJK Characters",
        "icon": "character.textbox.zh",
        "pattern": "\\\\p{Han}"
      }
    ]
    """

    let rules = try JSONDecoder().decode([StatisticsRule].self, from: Data(json.utf8))
    XCTAssertEqual(rules.count, 1)
    XCTAssertEqual(rules[0].title, "CJK Characters")
    XCTAssertEqual(rules[0].count(in: "你好"), 2)
  }
}
