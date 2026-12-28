//
//  Result+Extension.swift
//
//  Created by cyan on 10/17/24.
//

import AppKit
import DiffKit

extension Diff.Result {
  var textColor: NSColor {
    switch change {
    case .unchanged: .labelColor
    case .added: .addedText
    case .removed: .removedText
    }
  }

  var backgroundColor: NSColor? {
    switch change {
    case .unchanged: nil
    case .added: .addedBackground
    case .removed: .removedBackground
    }
  }
}

@MainActor
extension [Diff.Result] {
  var counterText: NSAttributedString {
    let text = NSMutableAttributedString(string: "")
    let addedCount = count { $0.change == .added }
    let removedCount = count { $0.change == .removed }

    if addedCount > 0 {
      text.append(NSAttributedString(
        string: " +\(addedCount) ",
        attributes: [
          .foregroundColor: NSColor.addedText,
          .backgroundColor: NSColor.addedBackground,
          .font: Constants.font,
        ]
      ))

      text.append(NSAttributedString(string: " "))
    }

    if removedCount > 0 {
      text.append(NSAttributedString(
        string: " -\(removedCount) ",
        attributes: [
          .foregroundColor: NSColor.removedText,
          .backgroundColor: NSColor.removedBackground,
          .font: Constants.font,
        ]
      ))
    }

    return text
  }

  func attributedText(styledNewlines: Bool) -> NSAttributedString {
    let text = NSMutableAttributedString(string: "")
    if styledNewlines {
      for result in self {
        text.append(result.attributedText)
      }

      return text
    }

    // If styledNewlines is false (typically for words diff or chars diff),
    // lines are added separately followed by a line break without styles.
    //
    // We use showsControlCharacters to allow the background to fill the width of each line,
    // this option cannot be changed dynamically.
    for result in self {
      let lines = result.value.components(separatedBy: .newlines)
      for (index, line) in lines.enumerated() {
        text.append(Diff.Result(result.change, line).attributedText)

        if index < lines.count - 1 {
          text.append(NSAttributedString(string: "\n", attributes: [.font: Constants.font]))
        }
      }
    }

    return text
  }
}

// MARK: - Private

@MainActor
private extension Diff.Result {
  var attributedText: NSAttributedString {
    var attributes: [NSAttributedString.Key: Any] = [
      .foregroundColor: textColor,
      .font: Constants.font,
    ]

    if let backgroundColor = backgroundColor {
      attributes[.backgroundColor] = backgroundColor
    }

    if change == .removed {
      attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
      attributes[.strikethroughColor] = NSColor.removedText
    }

    return NSAttributedString(string: value, attributes: attributes)
  }
}

@MainActor
enum Constants {
  static let font = NSFont.monospacedSystemFont(ofSize: 12)
}
