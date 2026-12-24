//
//  EditorClosedTabHistory.swift
//  MarkEditMac
//
//  Created by lamchau on 4/16/26.
//

import AppKit

/**
 Tracks recently closed document URLs for "Reopen Closed Tab" (Cmd+Shift+T).

 Tab restoration requires capturing state at multiple points in the close lifecycle:
 - `windowShouldClose`: captures tab index and sibling window (before tab group membership is lost)
 - `EditorDocument.close()`: persists to history (after save completes, before window deallocation)
 - `WorkspaceDocument`: records the visible file when a tab closes, or just the folder when the workspace closes

 Window targeting uses a two-layer approach:
 - `ClosedTab` (persisted): stores bookmark data, tab index, and standalone flag
 - `targets` (in-memory): weak references to a sibling window or the original workspace document

 On reopen, the sibling reference identifies which window group to restore into.
 After restart (or if the sibling is deallocated), falls back to the key window.
 Standalone tabs (no siblings at close time) always reopen as standalone.
 */
@MainActor
final class EditorClosedTabHistory {
  static let shared = EditorClosedTabHistory()

  struct RestoredTab {
    let url: URL
    let tabIndex: Int?
    let sourceWindow: NSWindow?
    let wasStandalone: Bool
    let workspace: WorkspaceDocument?
  }

  private enum Constants {
    static let maxEntryCount = 20
  }

  // The bookmark follows renames, so a resolved path isn't a stable key
  private let targets = NSMapTable<NSData, NSObject>.strongToWeakObjects()

  private init() {}

  var hasEntries: Bool {
    !EditorHistory.closedTabs.isEmpty
  }

  func push(
    _ url: URL,
    tabIndex: Int? = nil,
    sourceWindow: NSWindow? = nil,
    wasStandalone: Bool = true,
    workspace: WorkspaceDocument? = nil
  ) {
    let path = url.standardizedFileURL.path(percentEncoded: false)

    guard let bookmark = try? url.bookmarkData(
      options: .minimalBookmark,
      includingResourceValuesForKeys: nil,
      relativeTo: nil
    ) else {
      return
    }

    var current = EditorHistory.closedTabs
    current.removeAll {
      // Comparing paths must not renew access to a closed workspace
      let options: URL.BookmarkResolutionOptions = [
        .withoutUI,
        .withoutMounting,
        .withoutImplicitStartAccessing,
      ]

      guard $0.resolvedURL(options: options)?.standardizedFileURL.path(percentEncoded: false) == path else {
        return false
      }

      targets.removeObject(forKey: $0.bookmark as NSData)
      return true
    }

    current.append(ClosedTab(
      bookmark: bookmark,
      tabIndex: tabIndex,
      wasStandalone: wasStandalone
    ))

    if let target: NSObject = workspace ?? sourceWindow {
      targets.setObject(target, forKey: bookmark as NSData)
    }

    while current.count > Constants.maxEntryCount {
      targets.removeObject(forKey: current.removeFirst().bookmark as NSData)
    }

    EditorHistory.closedTabs = current
  }

  func pop() -> RestoredTab? {
    var current = EditorHistory.closedTabs
    let openPaths = openDocumentPaths

    for index in current.indices.reversed() {
      let entry = current[index]

      guard let url = entry.resolvedURL() else {
        targets.removeObject(forKey: entry.bookmark as NSData)
        current.remove(at: index)
        continue
      }

      let path = url.standardizedFileURL.path(percentEncoded: false)

      guard entry.isReopenable(path: path, openPaths: openPaths) else {
        if entry.isOrphaned(path: path, openPaths: openPaths) {
          targets.removeObject(forKey: entry.bookmark as NSData)
          current.remove(at: index)
        }

        continue
      }

      current.remove(at: index)
      EditorHistory.closedTabs = current

      let target = targets.object(forKey: entry.bookmark as NSData)
      targets.removeObject(forKey: entry.bookmark as NSData)

      return RestoredTab(
        url: url,
        tabIndex: entry.tabIndex,
        sourceWindow: target as? NSWindow,
        wasStandalone: entry.wasStandalone ?? false,
        workspace: target as? WorkspaceDocument
      )
    }

    EditorHistory.closedTabs = current
    return nil
  }
}

// MARK: - Private

private typealias ClosedTab = EditorHistory.ClosedTab

private extension ClosedTab {
  func resolvedURL(options: URL.BookmarkResolutionOptions = []) -> URL? {
    var isStale = false
    return try? URL(
      resolvingBookmarkData: bookmark,
      options: options,
      relativeTo: nil,
      bookmarkDataIsStale: &isStale
    )
  }

  func isReopenable(path: String, openPaths: Set<String>) -> Bool {
    !openPaths.contains(path) && FileManager.default.fileExists(atPath: path)
  }

  func isOrphaned(path: String, openPaths: Set<String>) -> Bool {
    !openPaths.contains(path) && !FileManager.default.fileExists(atPath: path)
  }
}

private extension EditorClosedTabHistory {
  var openDocumentPaths: Set<String> {
    Set(
      NSDocumentController.shared.documents.compactMap {
        $0.fileURL?.standardizedFileURL.path(percentEncoded: false)
      }
    )
  }
}
