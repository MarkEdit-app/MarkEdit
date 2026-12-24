//
//  FileDropHandler.swift
//
//  Created by cyan on 4/27/26.
//

import Foundation
import MarkEditCore
import MarkEditKit

public enum FileDropHandler {
  /// Build the Markdown snippet to insert for a single file dropped onto the editor.
  ///
  /// Only external images dropped onto a TextBundle's primary text file are imported.
  public static func handle(fileURL: URL, documentURL: URL?) -> String {
    let isImage = fileURL.isImageFile
    var target = fileURL.path(percentEncoded: false)

    if let documentURL {
      let folder = documentURL.deletingLastPathComponent()
      target = fileURL.relativePath(from: folder)

      if isImage, !fileURL.hasDirectoryPath, documentURL.isTextBundleBody, target.hasPrefix("../") {
        do {
          target = try TextBundleAssets.copy(from: fileURL, into: folder)
        } catch {
          Logger.log(.error, "Failed to import image into TextBundle: \(error)")
        }
      }
    }

    return MarkdownLink.formatted(
      label: fileURL.lastPathComponent,
      target: target,
      isImage: isImage
    )
  }
}
