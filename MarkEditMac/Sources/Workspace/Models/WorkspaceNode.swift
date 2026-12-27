//
//  WorkspaceNode.swift
//  MarkEditMac
//
//  Created by cyan on 12/21/26.
//

import AppKit
import MarkEditCore
import MarkEditKit

final class WorkspaceNode: NSObject {
  enum Kind: Sendable {
    case folder, document, asset
  }

  enum SearchMatch: Sendable {
    case direct, ancestor
  }

  enum SearchExpansion {
    case automatic, expanded, collapsed
  }

  let kind: Kind
  var children = [WorkspaceNode]()
  var load: Task<Void, Never>?
  var wasExpandedBeforeSearch = false
  var searchExpansion: SearchExpansion = .automatic

  var isFolder: Bool {
    kind == .folder
  }

  var displayedChildren: [WorkspaceNode] {
    filteredChildren ?? children
  }

  private(set) var url: URL
  private var filteredChildren: [WorkspaceNode]?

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

  func applyFilter(_ matches: [URL: SearchMatch]?) {
    filteredChildren = matches.map { matches in
      children.filter { matches[$0.url] != nil }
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

  static func isMember(_ url: URL, of root: URL) -> Bool {
    let rootPath = root.resolvingSymlinksInPath().standardizedFileURL.pathComponents
    var parent = url.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL
    guard parent.pathComponents.starts(with: rootPath) else {
      return false
    }

    while parent.pathComponents.count > rootPath.count {
      // The sidebar traverses ordinary folders and TextBundles, but not other packages
      if !parent.hasTextBundleExtension && NSWorkspace.shared.isFilePackage(atPath: parent.path) {
        return false
      }

      parent.deleteLastPathComponent()
    }

    return true
  }

  static func kind(of url: URL) throws -> Kind {
    let values = try url.resourceValues(forKeys: resourceKeys)
    return kind(of: url, values: values)
  }

  @concurrent
  static func contents(at url: URL, showHidden: Bool) async throws -> [(url: URL, kind: Kind)] {
    try Task.checkCancellation()
    let urls = try FileManager.default.contentsOfDirectory(
      at: url,
      includingPropertiesForKeys: Array(resourceKeys),
      options: showHidden ? [] : [.skipsHiddenFiles]
    )

    let items = try urls.map { url -> (url: URL, kind: Kind) in
      try Task.checkCancellation()
      return (url, try kind(of: url))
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

// MARK: - Search

extension WorkspaceNode {
  /// Matches workspace-relative paths and file contents, including the ancestors of each result.
  @concurrent
  static func search(
    _ query: String,
    in root: URL,
    showHidden: Bool,
    encoding: EditorTextEncoding
  ) async throws -> [URL: SearchMatch] {
    var rootError: Error?
    guard let enumerator = FileManager.default.enumerator(
      at: root,
      includingPropertiesForKeys: Array(resourceKeys),
      options: showHidden ? [] : [.skipsHiddenFiles],
      errorHandler: { url, error in
        if url == root {
          rootError = error
          return false
        }

        Logger.log(.error, "Cannot search folder: \(error.localizedDescription)")
        return true
      }
    ) else {
      throw CocoaError(.fileReadUnknown, userInfo: [NSURLErrorKey: root])
    }

    var matches = [URL: SearchMatch]()
    while let url = enumerator.nextObject() as? URL {
      try Task.checkCancellation()

      do {
        let values = try url.resourceValues(forKeys: resourceKeys)
        let dataless = try isDataless(url)
        let kind = dataless ? Kind.asset : kind(of: url, values: values)
        if values.isDirectory == true, kind != .folder {
          enumerator.skipDescendants()
        }

        let relativePath = url.pathComponents.suffix(enumerator.level).joined(separator: "/")
        if !relativePath.localizedCaseInsensitiveContains(query) {
          guard kind == .document, try contains(query, in: url, encoding: encoding) else {
            continue
          }
        }

        matches[url] = .direct
        var parent = url
        for _ in 1..<enumerator.level {
          parent.deleteLastPathComponent()
          if matches[parent] != nil {
            break
          }

          matches[parent] = .ancestor
        }
      } catch {
        if url.hasDirectoryPath {
          enumerator.skipDescendants()
        }

        Logger.log(.error, "Cannot search \(url.lastPathComponent): \(error.localizedDescription)")
      }
    }

    if let rootError {
      throw rootError
    }

    return matches
  }
}

// MARK: - Private

private extension WorkspaceNode {
  static let resourceKeys: Set<URLResourceKey> = [
    .isDirectoryKey,
    .isRegularFileKey,
    .isSymbolicLinkKey,
    .isPackageKey,
    .contentTypeKey,
  ]

  static func kind(of url: URL, values: URLResourceValues) -> Kind {
    if values.isSymbolicLink == true {
      return .asset
    }

    if values.isDirectory == true {
      return values.isPackage == true && !url.hasTextBundleExtension ? .asset : .folder
    }

    return values.isRegularFile == true && !url.isBinaryFile && !url.isImageFile ? .document : .asset
  }

  static func contains(_ query: String, in url: URL, encoding: EditorTextEncoding) throws -> Bool {
    try autoreleasepool {
      let data = try Data(contentsOf: url, options: .mappedIfSafe)
      let text = encoding.decode(data: data, guessEncoding: true)
      return (text as NSString).range(of: query, options: [.caseInsensitive, .literal]).location != NSNotFound
    }
  }

  // Avoid downloading cloud placeholders, including when sampling extensionless files
  static func isDataless(_ url: URL) throws -> Bool {
    var info = stat()
    guard lstat(url.path, &info) == 0 else {
      throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }

    return info.st_flags & UInt32(SF_DATALESS) != 0
  }
}
