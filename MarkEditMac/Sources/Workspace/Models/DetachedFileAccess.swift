//
//  DetachedFileAccess.swift
//  MarkEditMac
//
//  Created by cyan on 12/25/26.
//

import AppKit

/// Keeps a file or subfolder accessible after its enclosing workspace closes.
final class DetachedFileAccess {
  private let url: URL

  init(_ fileURL: URL) throws {
    // The child's URL doesn't carry its own grant. Resolve a temporary bookmark
    // without persisting it or implicitly starting a second access.
    var stale = false
    url = try URL(
      resolvingBookmarkData: fileURL.bookmarkData(),
      options: [.withoutUI, .withoutMounting, .withoutImplicitStartAccessing],
      relativeTo: nil,
      bookmarkDataIsStale: &stale
    )

    guard url.startAccessingSecurityScopedResource() else {
      throw CocoaError(.fileReadNoPermission, userInfo: [NSURLErrorKey: fileURL])
    }
  }

  deinit {
    url.stopAccessingSecurityScopedResource()
  }

  func renewed(at newURL: URL, for document: NSDocument) -> DetachedFileAccess? {
    do {
      return try DetachedFileAccess(newURL)
    } catch {
      Task { @MainActor in
        document.presentError(error)
      }

      return nil
    }
  }
}
