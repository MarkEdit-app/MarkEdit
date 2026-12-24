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

    let destination = try assetsURL.availableURL(for: source)
    try fileManager.copyItem(at: resolved, to: destination)
    return "assets/\(destination.lastPathComponent)"
  }
}
