//
//  CompactCodableEnumTests.swift
//
//  Created by cyan on 7/29/26.
//

import MarkEditCore
import XCTest

final class CompactCodableEnumTests: XCTestCase {
  private enum Sample: String, CompactCodableEnum {
    case twoSpaces
    case fourSpaces
  }

  // Mirrors what Swift synthesizes for a payload-free Codable enum
  private enum Legacy: Codable {
    case twoSpaces
    case fourSpaces
  }

  func testEncodingMatchesLegacy() throws {
    XCTAssertEqual(encoded(Sample.twoSpaces), encoded(Legacy.twoSpaces))
    XCTAssertEqual(encoded(Sample.fourSpaces), encoded(Legacy.fourSpaces))
    XCTAssertEqual(encoded(Sample.twoSpaces), #"{"twoSpaces":{}}"#)
  }

  func testDecodingLegacyValue() throws {
    for (json, expected) in [
      (#"{"twoSpaces":{}}"#, Sample.twoSpaces),
      (#"{"fourSpaces":{}}"#, Sample.fourSpaces),
    ] {
      let value = try JSONDecoder().decode(Sample.self, from: Data(json.utf8))
      XCTAssertEqual(value, expected)
    }
  }

  func testDecodingPlainValue() throws {
    let value = try JSONDecoder().decode(Sample.self, from: Data(#""fourSpaces""#.utf8))
    XCTAssertEqual(value, .fourSpaces)
  }

  func testDecodingUnknownValue() {
    XCTAssertThrowsError(try JSONDecoder().decode(Sample.self, from: Data(#"{"eightSpaces":{}}"#.utf8)))
  }
}

// MARK: - Private

extension CompactCodableEnumTests {
  private func encoded(_ value: Encodable) -> String {
    let data = (try? JSONEncoder().encode(value)) ?? Data()
    return String(bytes: data, encoding: .utf8) ?? ""
  }
}
