//
//  WorkspaceNode.swift
//  MarkEditMac
//
//  Created by cyan on 12/21/26.
//

import Foundation
import MarkEditCore
import MarkEditKit

final class WorkspaceNode: NSObject {
  enum Kind: Sendable {
    case folder, document, asset
  }

  let kind: Kind
  var children = [WorkspaceNode]()
  var load: Task<Void, Never>?

  var isFolder: Bool {
    kind == .folder
  }

  private(set) var url: URL

  init(url: URL, kind: Kind) {
    self.url = url
    self.kind = kind
  }

  deinit {
    load?.cancel()
  }

  @MainActor
  func waitForLoad() async {
    // A sidebar refresh can cancel and replace the listing
    while let load {
      await load.value
      if load == self.load {
        break
      }
    }
  }

  func move(to url: URL, previewURL: inout URL?) {
    load?.cancel()
    if previewURL == self.url {
      previewURL = url
    }

    self.url = url
    for child in children {
      let newURL = url.appending(
        path: child.url.lastPathComponent,
        directoryHint: child.url.hasDirectoryPath ? .isDirectory : .notDirectory
      )

      child.move(to: newURL, previewURL: &previewURL)
    }
  }

  // A selected folder already includes its descendants, regardless of pasteboard order
  static func topLevelURLs(_ urls: [URL]) -> [URL] {
    guard urls.count > 1 else {
      return urls
    }

    let paths = Set(urls.map(\.pathComponents))
    var seen = Set<URL>()
    return urls.filter { url in
      guard seen.insert(url).inserted else {
        return false
      }

      var path = url.pathComponents
      while path.count > 1 {
        path.removeLast()
        if paths.contains(path) {
          return false
        }
      }

      return true
    }
  }

  @concurrent
  static func contents(at url: URL, showHidden: Bool) async throws -> [(url: URL, kind: Kind)] {
    try Task.checkCancellation()
    let keys: Set<URLResourceKey> = [
      .isDirectoryKey,
      .isRegularFileKey,
      .isSymbolicLinkKey,
      .isPackageKey,
      .contentTypeKey,
    ]

    let urls = try FileManager.default.contentsOfDirectory(
      at: url,
      includingPropertiesForKeys: Array(keys),
      options: showHidden ? [] : [.skipsHiddenFiles]
    )

    let items = try urls.map { url -> (url: URL, kind: Kind) in
      try Task.checkCancellation()
      let values = try url.resourceValues(forKeys: keys)
      if values.isSymbolicLink == true {
        return (url, .asset)
      }

      if values.isDirectory == true {
        return (url, values.isPackage == true && !url.hasTextBundleExtension ? .asset : .folder)
      }

      return (
        url,
        values.isRegularFile == true && !url.isBinaryFile && !url.isImageFile ? .document : .asset
      )
    }

    try Task.checkCancellation()
    return items.sorted {
      if ($0.kind == .folder) != ($1.kind == .folder) {
        return $0.kind == .folder
      }

      return $0.url.lastPathComponent.localizedStandardCompare($1.url.lastPathComponent) == .orderedAscending
    }
  }
}
