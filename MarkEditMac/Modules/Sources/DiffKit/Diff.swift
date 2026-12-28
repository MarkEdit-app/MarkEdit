//
//  Diff.swift
//
//  Created by cyan on 10/15/24.
//

import Foundation
import NaturalLanguage

/**
 Compares two texts by line, word, or character and groups adjacent changes of the same kind.
 */
@MainActor
public enum Diff {
  public enum Mode: String, CaseIterable {
    case lines
    case words
    case chars
  }

  public enum Change {
    case unchanged
    case added
    case removed
  }

  public struct Result: Equatable {
    public let change: Change
    public fileprivate(set) var value: String

    public init(_ change: Change, _ value: String) {
      self.change = change
      self.value = value
    }
  }

  public static func compute(oldValue: String, newValue: String, mode: Mode) -> [Result] {
    if oldValue == newValue {
      return newValue.isEmpty ? [] : [Result(.unchanged, newValue)]
    }

    if oldValue.isEmpty {
      return [Result(.added, newValue)]
    }

    if newValue.isEmpty {
      return [Result(.removed, oldValue)]
    }

    let tokens = mode.tokens(in: newValue)
    var old = mode.tokens(in: oldValue)[...]
    var new = tokens[...]

    // Trim matching ends so a single insertion or deletion never needs a quadratic diff
    while let first = old.first, first == new.first {
      old.removeFirst()
      new.removeFirst()
    }

    while let last = old.last, last == new.last {
      old.removeLast()
      new.removeLast()
    }

    var results: [Result] = []
    let append = { (change: Change, value: String) in
      guard !value.isEmpty else {
        return
      }

      if results.last?.change == change {
        results[results.count - 1].value += value
      } else {
        results.append(Result(change, value))
      }
    }

    append(.unchanged, tokens[..<new.startIndex].joined())
    if old.isEmpty || new.isEmpty {
      append(.removed, old.joined())
      append(.added, new.joined())
    } else {
      compare(old, new, append: append)
    }

    append(.unchanged, tokens[new.endIndex...].joined())
    return results
  }
}

// MARK: - Private

private extension Diff {
  static func compare(
    _ old: ArraySlice<String>,
    _ new: ArraySlice<String>,
    append: (Change, String) -> Void
  ) {
    let changes = new.difference(from: old)
    var removals = changes.removals[...]
    var insertions = changes.insertions[...]
    var oldIndex = 0
    var newIndex = 0

    // Change offsets are relative to each slice, not the original token arrays
    while oldIndex < old.count || newIndex < new.count {
      if case .remove(oldIndex, let token, _)? = removals.first {
        append(.removed, token)
        removals.removeFirst()
        oldIndex += 1
      } else if case .insert(newIndex, let token, _)? = insertions.first {
        append(.added, token)
        insertions.removeFirst()
        newIndex += 1
      } else {
        append(.unchanged, new[new.startIndex + newIndex])
        oldIndex += 1
        newIndex += 1
      }
    }
  }
}

private extension Diff.Mode {
  func tokens(in text: String) -> [String] {
    switch self {
    case .lines:
      var lines: [String] = []
      text.enumerateSubstrings(
        in: text.startIndex...,
        options: [.byLines, .substringNotRequired]
      ) { _, _, range, _ in
        lines.append(String(text[range]))
      }

      return lines
    case .words:
      let tagger = NLTagger(tagSchemes: [.tokenType])
      tagger.string = text

      var words: [String] = []
      tagger.enumerateTags(
        in: text.startIndex..<text.endIndex,
        unit: .word,
        scheme: .tokenType
      ) { _, range in
        words.append(String(text[range]))
        return true
      }

      return words
    case .chars:
      return text.map(String.init)
    }
  }
}
