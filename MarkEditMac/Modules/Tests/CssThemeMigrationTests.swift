//
//  CssThemeMigrationTests.swift
//
//  Created by cyan on 12/2/26.
//

import XCTest
@testable import ExtensionCore

final class CssThemeMigrationTests: XCTestCase {
  private let directory = FileManager.default.temporaryDirectory.appending(path: "CssThemeMigrationTests-\(UUID().uuidString)")
  private var originalDocuments = ExtensionEnvironment.documentsDirectory
  private var originalCaches = ExtensionEnvironment.cachesDirectory
  private var originalVersion = ExtensionEnvironment.appVersion

  override func setUpWithError() throws {
    try super.setUpWithError()
    originalDocuments = ExtensionEnvironment.documentsDirectory
    originalCaches = ExtensionEnvironment.cachesDirectory
    originalVersion = ExtensionEnvironment.appVersion

    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    ExtensionEnvironment.documentsDirectory = directory
    ExtensionEnvironment.cachesDirectory = directory
    ExtensionEnvironment.appVersion = "1.38.0"
  }

  override func tearDownWithError() throws {
    ExtensionEnvironment.documentsDirectory = originalDocuments
    ExtensionEnvironment.cachesDirectory = originalCaches
    ExtensionEnvironment.appVersion = originalVersion
    try FileManager.default.removeItem(at: directory)
    try super.tearDownWithError()
  }

  func testCssSelectionPrecedesVersionAndCompatibilityChecks() throws {
    let index = try JSONDecoder().decode(ExtensionIndex.self, from: Data("""
    {
      "schemaVersion": 1,
      "extensions": [{
        "id": "markedit-palette", "name": "Palette", "description": "", "author": "", "homepage": "",
        "category": "theme", "colorScheme": "both",
        "latest": { "version": "2.0", "url": "https://example.com/palette.js", "sha256": "old" },
        "latestCss": {
          "version": "1.0", "url": "https://example.com/palette.css", "sha256": "css",
          "minAppVersion": "1.39.0", "notes": "CSS release"
        }
      }]
    }
    """.utf8))

    let entry = try XCTUnwrap(index.extensions.first)
    XCTAssertEqual(entry.latest.version, "2.0")
    XCTAssertEqual(entry.latest.url, "https://example.com/palette.js")

    for version in [nil, "0.5", "1.0", "2.0"] {
      let installed = ExtensionConfig.Installed(
        id: entry.id, version: version, url: nil, sha256: nil, file: "Palette.js", enabled: false, installDate: nil
      )

      let update = try XCTUnwrap(ExtensionRegistry.availableUpdates(index: index, installed: [installed]).first)
      XCTAssertEqual(update.entry.preferredRelease.version, "1.0")
      XCTAssertEqual(update.entry.preferredRelease.notes, "CSS release")
      XCTAssertEqual(update.unmetAppVersion, "1.39.0")
    }

    let css = ExtensionConfig.Installed(
      id: entry.id, version: "1.0", url: nil, sha256: nil, file: "palette.css", enabled: nil, installDate: nil
    )

    XCTAssertTrue(
      ExtensionRegistry.availableUpdates(
        index: index,
        installed: [css]
      ).isEmpty
    )

    let jsOnly = ExtensionEntry(
      id: entry.id,
      name: entry.name,
      description: "",
      author: "",
      homepage: "",
      category: .theme,
      colorScheme: .both,
      colorPatterns: nil,
      featured: nil,
      latest: entry.latest
    )

    XCTAssertTrue(ExtensionRegistry.availableUpdates(
      index: .init(schemaVersion: 1, extensions: [jsOnly]), installed: [css]
    ).isEmpty)

    let untracked = ExtensionConfig.Installed(
      id: "palette", version: nil, url: nil, sha256: nil, file: "palette.js", enabled: true, installDate: nil
    )

    XCTAssertTrue(ExtensionRegistry.availableUpdates(
      index: .init(schemaVersion: 1, extensions: [self.entry()]), installed: [untracked]
    ).isEmpty)
  }

  func testMigrationRetiresExactScriptAndSurvivesInterruptedCleanup() async throws {
    let original = try installLegacyScript()
    let migrated = try await downloadCss()
    XCTAssertEqual(migrated.legacyScript, original.file)
    XCTAssertEqual(migrated.version, "1.0")
    XCTAssertEqual(migrated.enabled, original.enabled)
    XCTAssertEqual(migrated.installDate, original.installDate)
    XCTAssertEqual(migrated.theme?.colorScheme, .both)
    XCTAssertEqual(try Data(contentsOf: scriptURL), Data("legacy".utf8))

    // A crash between downloading CSS and saving the record must keep the original install
    ExtensionConfig.reconcileInstalled(registry: nil)
    XCTAssertEqual(ExtensionConfig.installed, [original])
    XCTAssertTrue(ExtensionConfig.upsertInstalled(migrated))

    ExtensionConfig.reconcileInstalled(registry: nil)
    XCTAssertEqual(ExtensionConfig.installed, [migrated])
    XCTAssertTrue(FileManager.default.fileExists(atPath: scriptURL.path))

    ExtensionConfig.reconcileInstalled(registry: nil, retiringLegacyScripts: true)
    XCTAssertFalse(FileManager.default.fileExists(atPath: scriptURL.path))
    XCTAssertNil(ExtensionConfig.installed.first?.legacyScript)
    XCTAssertEqual(ExtensionConfig.installed.first?.theme, migrated.theme)
    XCTAssertEqual(try Data(contentsOf: cssURL), Data("abc".utf8))

    // The script may already be gone if termination interrupted the final manifest write
    XCTAssertTrue(ExtensionConfig.upsertInstalled(migrated))
    ExtensionConfig.reconcileInstalled(registry: nil, retiringLegacyScripts: true)

    let completed = try XCTUnwrap(ExtensionConfig.installed.first)
    XCTAssertNil(completed.legacyScript)
    try ExtensionDownloader.uninstall(completed)
    ExtensionConfig.reconcileInstalled(registry: nil)
    XCTAssertTrue(ExtensionConfig.installed.isEmpty)

    // Both files can be gone when an uninstall is interrupted before saving the manifest
    XCTAssertTrue(ExtensionConfig.upsertInstalled(migrated))
    ExtensionConfig.reconcileInstalled(registry: nil, retiringLegacyScripts: true)
    XCTAssertTrue(ExtensionConfig.installed.isEmpty)
  }

  func testFailedDownloadVerificationAndPersistenceKeepLegacyScript() async throws {
    let original = try installLegacyScript()
    for failure in [ExtensionDownloader.Failure.downloadFailed, .integrityMismatch, .incompatible(minAppVersion: "9.0")] {
      let candidate = entry(minAppVersion: failure == .incompatible(minAppVersion: "9.0") ? "9.0" : "1.38.0")
      do {
        _ = try await ExtensionDownloader.install(entry: candidate) { url in
          XCTAssertEqual(url.absoluteString, candidate.preferredRelease.url)
          if failure == .downloadFailed {
            throw failure
          }

          XCTAssertNotEqual(failure, .incompatible(minAppVersion: "9.0"))
          return Data("wrong hash".utf8)
        }
        XCTFail("Expected migration to fail")
      } catch let error as ExtensionDownloader.Failure {
        XCTAssertEqual(error, failure)
      }

      XCTAssertEqual(ExtensionConfig.installed, [original])
      XCTAssertEqual(try Data(contentsOf: scriptURL), Data("legacy".utf8))
      XCTAssertFalse(FileManager.default.fileExists(atPath: cssURL.path))
    }

    let migrated = try await downloadCss()
    let manifest = directory.appending(path: "extensions.json")
    let backup = directory.appending(path: "saved-extensions.json")

    try FileManager.default.moveItem(at: manifest, to: backup)
    try FileManager.default.createDirectory(at: manifest, withIntermediateDirectories: false)
    XCTAssertFalse(ExtensionConfig.upsertInstalled(migrated))
    XCTAssertEqual(try Data(contentsOf: scriptURL), Data("legacy".utf8))
    XCTAssertFalse(FileManager.default.fileExists(atPath: cssURL.path))

    try FileManager.default.removeItem(at: manifest)
    try FileManager.default.moveItem(at: backup, to: manifest)
    ExtensionConfig.reconcileInstalled(registry: nil)
    XCTAssertEqual(ExtensionConfig.installed, [original])

    try ExtensionDownloader.uninstall(original)
    ExtensionConfig.reconcileInstalled(registry: nil)
    XCTAssertTrue(ExtensionConfig.installed.isEmpty)
  }

  func testFailedRetirementDoesNotReadoptScriptAndUninstallRemovesBothFiles() async throws {
    let original = try installLegacyScript()
    let migrated = try await downloadCss()
    XCTAssertTrue(ExtensionConfig.upsertInstalled(migrated))

    let scriptURL = scriptURL
    addTeardownBlock {
      if FileManager.default.fileExists(atPath: scriptURL.path) {
        try FileManager.default.setAttributes([.immutable: false], ofItemAtPath: scriptURL.path)
      }
    }

    try FileManager.default.setAttributes([.immutable: true], ofItemAtPath: scriptURL.path)
    ExtensionConfig.reconcileInstalled(registry: nil, retiringLegacyScripts: true)
    XCTAssertEqual(ExtensionConfig.installed, [migrated])
    XCTAssertTrue(FileManager.default.fileExists(atPath: cssURL.path))
    XCTAssertTrue(FileManager.default.fileExists(atPath: scriptURL.path))

    XCTAssertThrowsError(try ExtensionDownloader.uninstall(migrated))
    XCTAssertEqual(ExtensionConfig.installed, [migrated])
    XCTAssertFalse(FileManager.default.fileExists(atPath: cssURL.path))
    XCTAssertTrue(FileManager.default.fileExists(atPath: scriptURL.path))

    try FileManager.default.setAttributes([.immutable: false], ofItemAtPath: scriptURL.path)
    try ExtensionDownloader.uninstall(original)

    ExtensionConfig.reconcileInstalled(registry: nil)
    XCTAssertTrue(ExtensionConfig.installed.isEmpty)
    XCTAssertFalse(FileManager.default.fileExists(atPath: cssURL.path))
    XCTAssertFalse(FileManager.default.fileExists(atPath: scriptURL.path))
  }

  func testUnsafeLegacyFilenameCannotCreateMigrationOrDeleteFiles() async throws {
    let outside = directory.appending(path: "outside.js")
    try Data("keep".utf8).write(to: outside)
    let invalid = ExtensionConfig.Installed(
      id: "palette", version: "2.0", url: nil, sha256: nil, file: "../outside.js", enabled: true, installDate: nil
    )

    XCTAssertTrue(ExtensionConfig.upsertInstalled(invalid))
    do {
      _ = try await downloadCss()
      XCTFail("Expected invalid filename to prevent migration")
    } catch let error as ExtensionDownloader.Failure {
      XCTAssertEqual(error, .invalidIdentifier)
    }

    XCTAssertThrowsError(try ExtensionDownloader.uninstall(invalid))
    XCTAssertEqual(try Data(contentsOf: outside), Data("keep".utf8))
    XCTAssertEqual(ExtensionConfig.installed, [invalid])
    XCTAssertFalse(FileManager.default.fileExists(atPath: cssURL.path))
  }
}

// MARK: - Private

private extension CssThemeMigrationTests {
  var scriptURL: URL { directory.appending(path: "scripts/Legacy Palette.js") }
  var cssURL: URL { directory.appending(path: "styles/palette.css") }

  func installLegacyScript() throws -> ExtensionConfig.Installed {
    try FileManager.default.createDirectory(at: scriptURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("legacy".utf8).write(to: scriptURL)
    let installed = ExtensionConfig.Installed(
      id: "palette", version: "2.0", url: nil, sha256: nil, file: scriptURL.lastPathComponent, enabled: false, installDate: "2026-01-01T00:00:00Z"
    )

    XCTAssertTrue(ExtensionConfig.upsertInstalled(installed))
    return installed
  }

  func downloadCss() async throws -> ExtensionConfig.Installed {
    let entry = entry()
    return try await ExtensionDownloader.install(entry: entry) { url in
      XCTAssertEqual(url.absoluteString, entry.preferredRelease.url)
      return Data("abc".utf8)
    }
  }

  func entry(minAppVersion: String = "1.38.0") -> ExtensionEntry {
    ExtensionEntry(
      id: "palette",
      name: "Palette",
      description: "",
      author: "",
      homepage: "",
      category: .theme,
      colorScheme: .both,
      colorPatterns: nil,
      featured: nil,
      latest: .init(
        version: "2.0", url: "https://example.com/palette.js", sha256: "old", minAppVersion: nil, notes: nil
      ),
      latestCss: .init(
        version: "1.0",
        url: "https://example.com/palette.css",
        sha256: "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
        minAppVersion: minAppVersion,
        notes: nil
      )
    )
  }
}
