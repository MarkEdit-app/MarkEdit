//
//  WorkspaceHistory.swift
//  MarkEditMac
//
//  Created by cyan on 12/27/26.
//

import Foundation
import MarkEditKit

/// Navigation shared by the tabs of one workspace.
struct WorkspaceHistory {
  enum Location: Equatable {
    case file(URL)
    case emptyTab(UUID)

    var url: URL? {
      guard case let .file(url) = self else {
        return nil
      }

      return url
    }
  }

  struct Destination {
    let id: UUID
    let location: Location
    let preview: Bool
  }

  private(set) var revision = 0
  private var entries = [Entry]()
  private var currentIndex = -1

  /// Records a successful visit or moves to an existing history entry.
  mutating func visit(_ location: Location, id: UUID? = nil) {
    if let url = location.url {
      refreshReferences(to: url)
    }

    if let id, let index = (entries.firstIndex { $0.id == id }), entries[index].location == location {
      currentIndex = index
    } else if currentIndex >= 0, entries[currentIndex].resolvedLocation == location {
      return
    } else {
      entries.removeSubrange((currentIndex + 1)...)
      entries.append(Entry(location))
      if entries.count > Constants.maxEntryCount {
        entries.removeFirst()
      }

      currentIndex = entries.count - 1
    }

    revision += 1
  }

  /// Blank visits are valid only while that specific tab remains empty.
  mutating func removeEmptyTab(_ id: UUID, preserving pendingID: UUID?) {
    for index in entries.indices.reversed() where entries[index].location == .emptyTab(id) {
      removeEntry(at: index)

      // A → empty tab → A should become a single visit to A
      if index > 0, index < entries.count,
         entries[index - 1].resolvedLocation == entries[index].resolvedLocation {
        if entries[index].id == pendingID {
          entries[index - 1] = entries[index]
        }

        removeEntry(at: index)
      }
    }
  }

  /// Save As changes the current file without starting a new history branch.
  mutating func updateCurrentURL(_ url: URL) {
    guard entries.indices.contains(currentIndex) else {
      return
    }

    entries[currentIndex].updateURL(url.standardizedFileURL)
    revision += 1
  }

  /// Renews matching visits so that a later atomic save falls back to the latest known path.
  mutating func refreshReferences(to url: URL) {
    let url = url.standardizedFileURL
    for index in entries.indices where entries[index].resolvedLocation == .file(url) {
      entries[index].updateURL(url)
    }
  }

  func canNavigate(forward: Bool) -> Bool {
    entries.indices.contains(currentIndex + (forward ? 1 : -1))
  }

  /// Skips unavailable files without advancing the current position until the file opens.
  mutating func next(forward: Bool, in root: URL) -> Destination? {
    let step = forward ? 1 : -1
    while canNavigate(forward: forward) {
      let index = currentIndex + step
      if let destination = destination(for: entries[index], in: root) {
        return destination
      }

      removeEntry(at: index)
    }

    return nil
  }

  func destinations(forward: Bool, in root: URL) -> [Destination] {
    let step = forward ? 1 : -1
    let end = forward ? entries.count : -1
    return stride(from: currentIndex + step, to: end, by: step).compactMap {
      destination(for: entries[$0], in: root)
    }
  }

  func destination(id: UUID, in root: URL) -> Destination? {
    guard let entry = (entries.first { $0.id == id }) else {
      return nil
    }

    return destination(for: entry, in: root)
  }
}

// MARK: - Private

private extension WorkspaceHistory {
  enum Constants {
    static let maxEntryCount = 50
  }

  struct Entry {
    let id = UUID()
    private(set) var location: Location
    private var reference: NSURL?

    // A rename preserves the file reference; an atomic save preserves the path
    var resolvedLocation: Location {
      reference?.filePathURL.map { .file($0.standardizedFileURL) } ?? location
    }

    init(_ location: Location) {
      self.location = location
      if let url = location.url {
        updateURL(url)
      }
    }

    mutating func updateURL(_ url: URL) {
      var path = url
      path.removeAllCachedResourceValues()
      location = .file(path)
      reference = CFURLCreateFileReferenceURL(nil, path as CFURL, nil)?.takeRetainedValue()
    }
  }

  func destination(for entry: Entry, in root: URL) -> Destination? {
    let location = entry.resolvedLocation
    guard case let .file(url) = location else {
      return Destination(id: entry.id, location: location, preview: false)
    }

    guard WorkspaceNode.isMember(url, of: root),
          FileManager.default.isReadableFile(atPath: url.path) else {
      return nil
    }

    do {
      let kind = try WorkspaceNode.kind(of: url)
      guard kind != .folder else {
        return nil
      }

      return Destination(id: entry.id, location: location, preview: kind == .asset)
    } catch {
      Logger.log(.error, "Cannot resolve \(url.lastPathComponent): \(error.localizedDescription)")
      return nil
    }
  }

  mutating func removeEntry(at index: Int) {
    entries.remove(at: index)
    if index <= currentIndex {
      currentIndex -= 1
    }

    revision += 1
  }
}
