//
//  ExtensionEnvironment.swift
//
//  Created by cyan on 7/12/26.
//

import Foundation
import AppKitExtensions
import MarkEditKit

/// Injectable environment for ExtensionCore: filesystem locations and the app version.
///
/// Defaults match the sandboxed app; tests can point these at temporary directories.
enum ExtensionEnvironment {
  /// Base directory holding extensions.json, scripts/ and styles/.
  nonisolated(unsafe) static var documentsDirectory = URL.documentsDirectory

  /// Base directory for the cached registry index.
  nonisolated(unsafe) static var cachesDirectory = URL.cachesDirectory

  /// Running app version, used for minAppVersion checks.
  nonisolated(unsafe) static var appVersion = Bundle.main.shortVersionString

  static var extensionsURL: URL {
    documentsDirectory
      .appending(path: "extensions.json", directoryHint: .notDirectory)
      .resolvingSymbolicLink
  }

  static var indexCacheDirectory: URL {
    cachesDirectory.appending(path: "Extensions", directoryHint: .isDirectory)
  }

#if DEBUG
  /// Folder scanned for a manual `mock-index.json` when testing the update flow.
  static var debugDirectory: URL {
    documentsDirectory
      .appending(path: "debug", directoryHint: .isDirectory)
      .resolvingSymbolicLink
  }
#endif
}
