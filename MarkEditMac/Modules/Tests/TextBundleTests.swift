//
//  TextBundleTests.swift
//
//  Created by cyan on 3/23/23.
//

@testable import FileDrop
import MarkEditKit
import XCTest

final class TextBundleTests: XCTestCase {
  func testImageDropOutsidePrimaryTextDoesNotImport() throws {
    let sample = try XCTUnwrap(Bundle.module.url(forResource: "sample.textbundle", withExtension: nil))
    let folder = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).textbundle")
    try FileManager.default.copyItem(at: sample, to: folder)
    defer {
      try? FileManager.default.removeItem(at: folder)
    }

    let image = sample.appending(path: "assets/textbundle.png")
    let link = MarkdownLink.formatted(
      label: image.lastPathComponent,
      target: image.relativePath(from: folder),
      isImage: true
    )

    for name in ["info.json", "text.html", "notes.md"] {
      let result = FileDropHandler.handle(fileURL: image, documentURL: folder.appending(path: name))
      XCTAssertEqual(result, link)
    }

    XCTAssertEqual(
      try FileManager.default.contentsOfDirectory(atPath: folder.appending(path: "assets").path),
      ["textbundle.png"]
    )
  }
}
