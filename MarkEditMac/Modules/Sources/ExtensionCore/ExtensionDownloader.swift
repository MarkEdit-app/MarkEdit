//
//  ExtensionDownloader.swift
//
//  Created by cyan on 7/11/26.
//

import Foundation
import MarkEditCore
import MarkEditKit

/// Installs JavaScript in scripts/ and CSS themes in styles/.
///
/// The file name derives from the id, not the source url. The registry lane verifies the
/// pinned sha256; the URL lane pins the hash of whatever was downloaded.
public enum ExtensionDownloader {
  public enum Failure: Error, Equatable {
    case invalidURL
    case invalidIdentifier
    case unsupportedFormat
    case downloadFailed
    case integrityMismatch
    case invalidThemeMetadata
    case incompatible(minAppVersion: String)
    case writeFailed
  }

  /// Downloads the preferred release, verifies its hash, and installs it, returning the record to persist.
  public static func install(entry: ExtensionEntry) async throws -> ExtensionConfig.Installed {
    try await install(entry: entry, download: download(from:))
  }

  static func install(entry: ExtensionEntry, download: (URL) async throws -> Data) async throws -> ExtensionConfig.Installed {
    let release = entry.preferredRelease
    guard release.isCompatible else {
      throw Failure.incompatible(minAppVersion: release.minAppVersion ?? "")
    }

    guard isSafeIdentifier(entry.id) else {
      throw Failure.invalidIdentifier
    }

    guard let url = URL(string: release.url) else {
      throw Failure.invalidURL
    }

    guard let fileType = entry.fileType else {
      throw Failure.unsupportedFormat
    }

    let data = try await download(url)
    guard data.sha256Hash == release.sha256.lowercased() else {
      throw Failure.integrityMismatch
    }

    return try write(
      data,
      id: entry.id,
      fileType: fileType,
      url: url,
      release: release,
      theme: ExtensionConfig.Theme(entry: entry)
    )
  }

  /// Installs from a raw url the user provided, for extensions not in the registry.
  ///
  /// The id is derived from the filename and the hash is pinned from what was downloaded.
  public static func install(url: URL) async throws -> ExtensionConfig.Installed {
    let data = try await download(from: url)
    let id = ExtensionConfig.identifier(fromFileName: url.lastPathComponent)
    let fileType = ExtensionConfig.FileType(rawValue: url.pathExtension.lowercased()) ?? .script
    return try write(data, id: id, fileType: fileType, url: url)
  }

  /// Download the latest release and merge preserved user fields.
  public static func downloadUpdate(
    for installed: ExtensionConfig.Installed,
    entry: ExtensionEntry
  ) async throws -> ExtensionConfig.Installed {
    let record = try await install(entry: entry)
    return record.merging(preserving: installed)
  }

  /// Delete the installed file and remove its record.
  public static func uninstall(_ installed: ExtensionConfig.Installed) throws {
    let current = ExtensionConfig.installed.first { $0.id == installed.id } ?? installed
    let documents = ExtensionEnvironment.documentsDirectory
    let legacyURL = current.legacyScriptURL(in: documents)
    guard current.legacyScript == nil || legacyURL != nil,
          let fileURL = current.fileURL(in: documents) else {
      throw Failure.invalidIdentifier
    }

    // Keep the legacy script usable if removing the pending CSS fails.
    for url in [fileURL, legacyURL].compactMap({ $0 }) {
      try ExtensionConfig.removeFileIfPresent(at: url)
    }

    guard ExtensionConfig.remove(id: installed.id) else {
      throw Failure.writeFailed
    }
  }
}

// MARK: - Private

private extension ExtensionDownloader {
  /// Whether `id` is safe to use as a file name component, guarding against path traversal.
  static func isSafeIdentifier(_ id: String) -> Bool {
    guard !id.isEmpty, !id.hasPrefix("."), !id.contains("..") else {
      return false
    }

    return id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" || $0 == ".") }
  }

  /// Downloads over HTTPS, returning the body on a 200 response.
  static func download(from url: URL) async throws -> Data {
    guard url.scheme?.lowercased() == "https" else {
      throw Failure.invalidURL
    }

    guard let (data, response) = try? await URLSession.shared.data(from: url) else {
      throw Failure.downloadFailed
    }

    guard (response as? HTTPURLResponse)?.statusCode == 200 else {
      throw Failure.downloadFailed
    }

    return data
  }

  static func write(
    _ data: Data,
    id: String,
    fileType: ExtensionConfig.FileType,
    url: URL,
    release: ExtensionRelease? = nil,
    theme: ExtensionConfig.Theme? = nil
  ) throws -> ExtensionConfig.Installed {
    let previous = ExtensionConfig.installed.first {
      $0.id == id
    }

    let migratesScript = previous?.fileType == .script && fileType == .stylesheet
    if let previous, previous.fileType != fileType, !migratesScript {
      throw Failure.unsupportedFormat
    }

    let record = ExtensionConfig.Installed(
      id: id,
      version: release?.version,
      url: url.absoluteString,
      sha256: release?.sha256 ?? data.sha256Hash,
      file: "\(id).\(fileType.rawValue)",
      enabled: migratesScript ? previous?.enabled : true,
      installDate: migratesScript ? previous?.installDate : Date.now.ISO8601Format(),
      theme: fileType == .stylesheet ? theme ?? previous?.theme ?? {
        ExtensionRegistry.cachedIndex?.extensions.first { $0.id == id }.flatMap(ExtensionConfig.Theme.init)
      }() : nil,
      legacyScript: migratesScript ? previous?.file : previous?.legacyScript
    )

    guard fileType != .stylesheet || (release == nil && !migratesScript) || record.theme != nil else {
      throw Failure.invalidThemeMetadata
    }

    let documents = ExtensionEnvironment.documentsDirectory
    guard let destination = record.fileURL(in: documents),
          record.legacyScript == nil || record.legacyScriptURL(in: documents) != nil else {
      throw Failure.invalidIdentifier
    }

    do {
      try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
      try data.write(to: destination, options: .atomic)
      return record
    } catch {
      Logger.log(.error, "Failed to write extension file: \(record.file)")
      throw Failure.writeFailed
    }
  }
}
