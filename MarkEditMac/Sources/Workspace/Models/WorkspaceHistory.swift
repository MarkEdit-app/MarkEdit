//
//  WorkspaceHistory.swift
//  MarkEditMac
//
//  Created by cyan on 12/27/26.
//

import Foundation
import MarkEditKit

/// File navigation shared by the tabs of one workspace.
struct WorkspaceHistory {
  struct Destination {
    let index: Int
    let url: URL
    let preview: Bool
  }

  private(set) var revision = 0
  private var entries = [Entry]()
  private var currentIndex = -1

  /// Records a successful visit or moves to an existing history entry.
  mutating func visit(_ url: URL, at index: Int?) {
    let entry = Entry(url: url)
    refreshReferences(using: entry)

    if let index, entries.indices.contains(index), entries[index].resolvedURL == entry.url {
      currentIndex = index
      entries[index] = entry
    } else if currentIndex >= 0, entries[currentIndex].resolvedURL == entry.url {
      entries[currentIndex] = entry
      return
    } else {
      entries.removeSubrange((currentIndex + 1)...)
      entries.append(entry)
      if entries.count > Constants.maxEntryCount {
        entries.removeFirst()
      }

      currentIndex = entries.count - 1
    }

    revision += 1
  }

  /// Save As changes the current file without starting a new history branch.
  mutating func updateCurrentURL(_ url: URL) {
    guard entries.indices.contains(currentIndex) else {
      return
    }

    entries[currentIndex] = Entry(url: url)
    revision += 1
  }

  /// Renews previous visits after a preview is replaced without another visit.
  mutating func refreshReferences(to url: URL) {
    refreshReferences(using: Entry(url: url))
  }

  func canNavigate(forward: Bool) -> Bool {
    entries.indices.contains(currentIndex + (forward ? 1 : -1))
  }

  /// Skips unavailable files without advancing the current position until the file opens.
  mutating func next(forward: Bool, in root: URL, includeCurrent: Bool = false) -> Destination? {
    if includeCurrent, let current = destination(at: currentIndex, in: root) {
      return current
    }

    let step = forward ? 1 : -1
    while canNavigate(forward: forward) {
      let index = currentIndex + step
      if let destination = destination(at: index, in: root) {
        return destination
      }

      entries.remove(at: index)
      revision += 1
      if !forward {
        currentIndex -= 1
      }
    }

    return nil
  }

  func destinations(forward: Bool, in root: URL, includeCurrent: Bool = false) -> [Destination] {
    let step = forward ? 1 : -1
    let start = includeCurrent ? currentIndex : currentIndex + step
    let end = forward ? entries.count : -1
    return stride(from: start, to: end, by: step).compactMap {
      destination(at: $0, in: root)
    }
  }

  func destination(at index: Int, in root: URL) -> Destination? {
    guard entries.indices.contains(index) else {
      return nil
    }

    let url = entries[index].resolvedURL
    guard WorkspaceNode.isMember(url, of: root),
          FileManager.default.isReadableFile(atPath: url.path) else {
      return nil
    }

    do {
      let kind = try WorkspaceNode.kind(of: url)
      guard kind != .folder else {
        return nil
      }

      return Destination(index: index, url: url, preview: kind == .asset)
    } catch {
      Logger.log(.error, "Cannot resolve \(url.lastPathComponent): \(error.localizedDescription)")
      return nil
    }
  }
}

// MARK: - Private

private extension WorkspaceHistory {
  enum Constants {
    static let maxEntryCount = 50
  }

  struct Entry {
    let url: URL
    let reference: NSURL?

    // A rename preserves the file reference; an atomic save preserves the path
    var resolvedURL: URL {
      reference?.filePathURL?.standardizedFileURL ?? url
    }

    init(url: URL) {
      var path = url.standardizedFileURL
      path.removeAllCachedResourceValues()

      self.url = path
      reference = CFURLCreateFileReferenceURL(
        nil,
        path as CFURL,
        nil
      )?.takeRetainedValue()
    }
  }

  mutating func refreshReferences(using entry: Entry) {
    // Don't redirect a file that has moved away if another one takes its old name
    for index in entries.indices where entries[index].url == entry.url && entries[index].resolvedURL == entry.url {
      entries[index] = entry
    }
  }
}
