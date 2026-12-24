//
//  TextBundleAssets.swift
//
//  Created by cyan on 4/27/26.
//

import Foundation
import MarkEditKit

enum TextBundleAssets {
  static func copy(from source: URL, into bundleURL: URL) throws -> String {
    let resolved = source.resolvingSymlinksInPath()
    guard resolved.isImageFile, try resolved.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
      throw CocoaError(.fileReadCorruptFile, userInfo: [NSURLErrorKey: resolved])
    }

    let assetsURL = bundleURL.appending(path: "assets", directoryHint: .isDirectory)
    let fileManager = FileManager.default
    try fileManager.createDirectory(at: assetsURL, withIntermediateDirectories: true)
    guard try assetsURL.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true else {
      throw CocoaError(.fileWriteNoPermission)
    }

    let existing = try fileManager.contentsOfDirectory(atPath: assetsURL.path)
    let fileName = uniqueFileName(for: source, existing: Set(existing))
    let destination = assetsURL.appending(path: fileName)

    try fileManager.copyItem(at: resolved, to: destination)
    return "assets/\(fileName)"
  }
}

// MARK: - Private

private extension TextBundleAssets {
  /// Returns `source.lastPathComponent`, or `name-1.ext`, `name-2.ext`, ... on collision.
  static func uniqueFileName(for source: URL, existing: Set<String>) -> String {
    let preferred = source.lastPathComponent
    guard existing.contains(preferred) else {
      return preferred
    }

    // Insert the suffix before the dot, e.g. "photo.png" -> "photo-1.png".
    let pathExtension = source.pathExtension
    let baseName = source.deletingPathExtension().lastPathComponent
    let suffix = pathExtension.isEmpty ? "" : ".\(pathExtension)"

    var index = 1
    while true {
      let candidate = "\(baseName)-\(index)\(suffix)"
      if !existing.contains(candidate) {
        return candidate
      }

      index += 1
    }
  }
}
