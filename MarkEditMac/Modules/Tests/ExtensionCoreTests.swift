//
//  ExtensionCoreTests.swift
//
//  Created by cyan on 7/12/26.
//

import XCTest
@testable import ExtensionCore

// swiftlint:disable:next type_body_length
final class ExtensionCoreTests: XCTestCase {

  // MARK: - identifier(fromFileName:)

  func testIdentifierFromFileName() {
    XCTAssertEqual(ExtensionConfig.identifier(fromFileName: "markedit-preview.js"), "markedit-preview")
    XCTAssertEqual(ExtensionConfig.identifier(fromFileName: "My_Cool Extension.js"), "my-cool-extension")
    XCTAssertEqual(ExtensionConfig.identifier(fromFileName: "Foo!!Bar.js"), "foo-bar")
  }

  func testIdentifierFallsBackWhenEmpty() {
    XCTAssertEqual(ExtensionConfig.identifier(fromFileName: "___.js"), "extension")
  }

  // MARK: - Installed

  func testInstalledAdoptingFileCapturesLocalFields() throws {
    let dir = try makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    let fileURL = dir.appending(path: "MarkEdit-Preview.js", directoryHint: .notDirectory)
    try Data("console.log('hi')".utf8).write(to: fileURL)

    let installed = ExtensionConfig.Installed(adopting: fileURL)
    XCTAssertEqual(installed.id, "markedit-preview")
    XCTAssertEqual(installed.file, "MarkEdit-Preview.js")
    XCTAssertTrue(installed.enabled ?? false)
    XCTAssertEqual(installed.sha256?.count, 64)
    XCTAssertNotNil(installed.installDate)
    // Not derivable locally, filled later by the registry
    XCTAssertNil(installed.version)
    XCTAssertNil(installed.url)
  }

  func testMergingPreservesUserManagedFields() {
    let previous = ExtensionConfig.Installed(
      id: "sample",
      version: "1.0.0",
      url: "https://example.com/old.js",
      sha256: "old",
      file: "sample.js",
      enabled: false,
      installDate: "2026-01-01T00:00:00Z"
    )

    let fresh = ExtensionConfig.Installed(
      id: "sample",
      version: "2.0.0",
      url: "https://example.com/new.js",
      sha256: "new",
      file: "sample.js",
      enabled: true,
      installDate: "2026-07-12T00:00:00Z"
    )

    let merged = fresh.merging(preserving: previous)
    // New download wins for version/url/sha256
    XCTAssertEqual(merged.version, "2.0.0")
    XCTAssertEqual(merged.url, "https://example.com/new.js")
    XCTAssertEqual(merged.sha256, "new")
    // Previous wins for the user-managed enabled flag and the original installDate
    XCTAssertEqual(merged.installDate, "2026-01-01T00:00:00Z")
    XCTAssertFalse(merged.enabled ?? true)
  }

  // MARK: - ExtensionRelease.isCompatible

  func testIsCompatibleAgainstAppVersion() {
    ExtensionEnvironment.appVersion = "1.5.0"
    XCTAssertTrue(makeRelease(version: "1", minAppVersion: nil).isCompatible)
    XCTAssertTrue(makeRelease(version: "1", minAppVersion: "").isCompatible)
    XCTAssertTrue(makeRelease(version: "1", minAppVersion: "1.4.0").isCompatible)
    XCTAssertTrue(makeRelease(version: "1", minAppVersion: "1.5.0").isCompatible)
    XCTAssertFalse(makeRelease(version: "1", minAppVersion: "1.6.0").isCompatible)
    XCTAssertFalse(makeRelease(version: "1", minAppVersion: "1.10.0").isCompatible)
  }

  // MARK: - ExtensionRelease.pageURL

  func testPageURLFromReleaseAsset() {
    let release = makeRelease(url: "https://github.com/owner/repo/releases/download/v1.0.0/ext.js")
    XCTAssertEqual(release.pageURL?.absoluteString, "https://github.com/owner/repo/releases/tag/v1.0.0")
  }

  func testPageURLFromRawContent() {
    let release = makeRelease(url: "https://raw.githubusercontent.com/owner/repo/v1.0.0/dist/ext.js")
    XCTAssertEqual(release.pageURL?.absoluteString, "https://github.com/owner/repo/tree/v1.0.0")
  }

  func testPageURLFromRawTagRef() {
    let release = makeRelease(url: "https://raw.githubusercontent.com/owner/repo/refs/tags/v1.0.0/dist/ext.js")
    XCTAssertEqual(release.pageURL?.absoluteString, "https://github.com/owner/repo/tree/v1.0.0")
  }

  func testPageURLFromOfficialRawContentUsesReleasePage() {
    let release = makeRelease(url: "https://raw.githubusercontent.com/MarkEdit-app/MarkEdit-preview/v1.8.1/dist/ext.js")
    XCTAssertEqual(release.pageURL?.absoluteString, "https://github.com/MarkEdit-app/MarkEdit-preview/releases/tag/v1.8.1")
  }

  func testPageURLFromOfficialRawTagRefUsesReleasePage() {
    let release = makeRelease(url: "https://raw.githubusercontent.com/MarkEdit-app/MarkEdit-preview/refs/tags/v1.8.1/dist/ext.js")
    XCTAssertEqual(release.pageURL?.absoluteString, "https://github.com/MarkEdit-app/MarkEdit-preview/releases/tag/v1.8.1")
  }

  func testPageURLFromBlobRawLink() {
    let release = makeRelease(url: "https://github.com/owner/repo/blob/v1.0.0/dist/ext.js?raw=true")
    XCTAssertEqual(release.pageURL?.absoluteString, "https://github.com/owner/repo/tree/v1.0.0")
  }

  func testPageURLFromOfficialBlobRawLinkUsesReleasePage() {
    let release = makeRelease(url: "https://github.com/MarkEdit-app/MarkEdit-preview/blob/v1.8.1/dist/ext.js?raw=true")
    XCTAssertEqual(release.pageURL?.absoluteString, "https://github.com/MarkEdit-app/MarkEdit-preview/releases/tag/v1.8.1")
  }

  func testPageURLFallsBackToHost() {
    let release = makeRelease(url: "https://example.com/path/ext.js")
    XCTAssertEqual(release.pageURL?.absoluteString, "https://example.com")
  }

  func testDiscoverIncludesOlderReleasesButNotFutureOrUndatedEntries() {
    let now = iso8601Date("2026-08-31T00:00:00Z")
    let entries = [
      makeEntry(id: "old", addedDate: "2026-07-31T23:59:59Z", featured: true),
      makeEntry(id: "undated"),
      makeEntry(id: "future", releaseDate: "2026-09-01T00:00:00Z"),
      makeEntry(id: "edge", addedDate: "2026-08-01T00:00:00Z", featured: true),
      makeEntry(id: "theme", category: .theme, releaseDate: "2026-08-30T00:00:00Z"),
    ]

    XCTAssertEqual(ExtensionEntry.recentReleases(in: entries, asOf: now).map(\.id), ["theme", "edge", "old"])
  }

  func testDiscoverBalancesCategoriesAndFillsUnusedSlots() {
    let date = "2026-08-30T00:00:00Z"
    let extensions = (1...25).reversed().map { makeEntry(id: "item-\($0)", addedDate: date) }
    let themes = (1...18).map { makeEntry(id: "theme-\($0)", category: .theme, addedDate: "2025-01-01T00:00:00Z") }
    let now = iso8601Date(date)

    let balanced = ExtensionEntry.recentReleases(in: extensions + themes, asOf: now)
    XCTAssertEqual(balanced.map(\.id), (1...8).map { "item-\($0)" } + (1...8).map { "theme-\($0)" })

    let mostlyExtensions = ExtensionEntry.recentReleases(in: extensions + themes.prefix(2), asOf: now)
    XCTAssertEqual(mostlyExtensions.map(\.id), (1...14).map { "item-\($0)" } + ["theme-1", "theme-2"])

    let onlyThemes = ExtensionEntry.recentReleases(in: themes, asOf: now)
    XCTAssertEqual(onlyThemes.map(\.id), (1...16).map { "theme-\($0)" })
  }

  func testDiscoverUsesReleaseDateThenAddedDate() {
    let updated = makeEntry(
      id: "updated",
      addedDate: "2026-07-01T00:00:00Z",
      releaseDate: "2026-08-18T02:00:00Z"
    )

    let added = makeEntry(id: "added", addedDate: "2026-08-10T00:00:00Z")
    let recent = ExtensionEntry.recentReleases(
      in: [added, updated],
      asOf: iso8601Date("2026-08-19T00:00:00Z")
    )

    XCTAssertEqual(recent.map(\.id), ["updated", "added"])
  }

  func testCatalogUsesFinderStyleNameOrder() {
    let beta = makeEntry(id: "first-id", name: "Beta")
    let alpha = makeEntry(id: "last-id", name: "Alpha")
    let theme10 = makeEntry(id: "theme-10", name: "Theme 10")
    let theme2 = makeEntry(id: "theme-2", name: "Theme 2")

    let entries = [theme10, beta, theme2, alpha].sorted(by: ExtensionEntry.byName)
    XCTAssertEqual(entries.map(\.id), ["last-id", "first-id", "theme-2", "theme-10"])
  }

  // MARK: - availableUpdates

  func testAvailableUpdatesFindsNewerRelease() {
    ExtensionEnvironment.appVersion = "1.5.0"
    let index = makeIndex([makeEntry(id: "sample", version: "2.0.0")])
    let updates = ExtensionRegistry.availableUpdates(
      index: index,
      installed: [makeInstalled(id: "sample", version: "1.0.0")]
    )

    XCTAssertEqual(updates.count, 1)
    XCTAssertEqual(updates.first?.installed.id, "sample")
    XCTAssertEqual(updates.first?.entry.latest.version, "2.0.0")
  }

  func testAvailableUpdatesSkipsUntrackedNonOfficial() {
    let index = makeIndex([makeEntry(id: "sample", version: "2.0.0")])
    let updates = ExtensionRegistry.availableUpdates(
      index: index,
      installed: [makeInstalled(id: "sample", version: nil)]
    )

    XCTAssertTrue(updates.isEmpty)
  }

  func testAvailableUpdatesAdoptsVersionlessOfficial() {
    ExtensionEnvironment.appVersion = "1.5.0"
    let index = makeIndex([makeEntry(id: "markedit-preview", version: "2.0.0")])
    // Version-less official scripts adopt the latest registry release
    let updates = ExtensionRegistry.availableUpdates(
      index: index,
      installed: [makeInstalled(id: "markedit-preview", version: nil)]
    )

    XCTAssertEqual(updates.count, 1)
    XCTAssertEqual(updates.first?.installed.id, "markedit-preview")
    XCTAssertEqual(updates.first?.entry.latest.version, "2.0.0")
  }

  func testAvailableUpdatesFlagsIncompatibleVersionlessOfficial() {
    ExtensionEnvironment.appVersion = "1.5.0"

    // Adopted and flagged, not skipped
    let index = makeIndex([makeEntry(id: "markedit-preview", version: "2.0.0", minAppVersion: "9.0.0")])
    let updates = ExtensionRegistry.availableUpdates(
      index: index,
      installed: [makeInstalled(id: "markedit-preview", version: nil)]
    )

    XCTAssertEqual(updates.count, 1)
    XCTAssertEqual(updates.first?.unmetAppVersion, "9.0.0")
  }

  func testAvailableUpdatesFlagsIncompatibleRelease() {
    ExtensionEnvironment.appVersion = "1.5.0"
    let index = makeIndex([makeEntry(id: "sample", version: "2.0.0", minAppVersion: "9.0.0")])
    let updates = ExtensionRegistry.availableUpdates(
      index: index,
      installed: [makeInstalled(id: "sample", version: "1.0.0")]
    )

    XCTAssertEqual(updates.count, 1)
    XCTAssertEqual(updates.first?.unmetAppVersion, "9.0.0")
  }

  func testAvailableUpdatesLeavesCompatibleReleaseUnflagged() {
    ExtensionEnvironment.appVersion = "1.5.0"
    let index = makeIndex([makeEntry(id: "sample", version: "2.0.0", minAppVersion: "1.4.0")])
    let updates = ExtensionRegistry.availableUpdates(
      index: index,
      installed: [makeInstalled(id: "sample", version: "1.0.0")]
    )

    XCTAssertEqual(updates.count, 1)
    XCTAssertNil(updates.first?.unmetAppVersion)
  }

  func testAvailableUpdatesSkipsEqualOrOlder() {
    ExtensionEnvironment.appVersion = "1.5.0"
    let index = makeIndex([makeEntry(id: "sample", version: "1.0.0")])
    let updates = ExtensionRegistry.availableUpdates(
      index: index,
      installed: [makeInstalled(id: "sample", version: "1.0.0")]
    )

    XCTAssertTrue(updates.isEmpty)
  }

  func testAvailableUpdatesSkipsUnknownIdentifier() {
    ExtensionEnvironment.appVersion = "1.5.0"
    let index = makeIndex([makeEntry(id: "other", version: "2.0.0")])
    let updates = ExtensionRegistry.availableUpdates(
      index: index,
      installed: [makeInstalled(id: "sample", version: "1.0.0")]
    )

    XCTAssertTrue(updates.isEmpty)
  }

  func testAvailableUpdatesOffersCssForScriptsAndStylesheets() {
    let theme = makeEntry(id: "paper", version: "2.0.0", category: .theme, url: "https://example.com/paper.css")
    let index = makeIndex([theme])
    let script = makeInstalled(id: "paper", version: "1.0.0")
    let stylesheet = ExtensionConfig.Installed(id: "paper", version: "1.0.0", url: nil, sha256: nil, file: "paper.css", enabled: false, installDate: nil)
    XCTAssertEqual(ExtensionRegistry.availableUpdates(index: index, installed: [script]).first?.installed, script)
    XCTAssertEqual(ExtensionRegistry.availableUpdates(index: index, installed: [stylesheet]).first?.installed, stylesheet)
  }

  // MARK: - hasCachedUpdates

  func testHasCachedUpdatesFalseWithoutCache() throws {
    let dir = try makeTempDir()
    defer {
      try? FileManager.default.removeItem(at: dir)
      ExtensionEnvironment.documentsDirectory = URL.documentsDirectory
      ExtensionEnvironment.cachesDirectory = URL.cachesDirectory
    }

    ExtensionEnvironment.documentsDirectory = dir
    ExtensionEnvironment.cachesDirectory = dir
    try seedInstalled([makeInstalled(id: "sample", version: "1.0.0")], in: dir)

    // No cached index on disk means there's nothing to compare against
    XCTAssertFalse(ExtensionRegistry.hasCachedUpdates)
  }

  func testHasCachedUpdatesReflectsCachedIndex() throws {
    let dir = try makeTempDir()
    let originalAppVersion = ExtensionEnvironment.appVersion
    defer {
      try? FileManager.default.removeItem(at: dir)
      ExtensionEnvironment.documentsDirectory = URL.documentsDirectory
      ExtensionEnvironment.cachesDirectory = URL.cachesDirectory
      ExtensionEnvironment.appVersion = originalAppVersion
    }

    ExtensionEnvironment.documentsDirectory = dir
    ExtensionEnvironment.cachesDirectory = dir
    ExtensionEnvironment.appVersion = "1.5.0"
    try seedInstalled([makeInstalled(id: "sample", version: "1.0.0")], in: dir)

    // A newer release in the cached index surfaces an update
    try seedCachedIndex(makeIndex([makeEntry(id: "sample", version: "2.0.0")]))
    XCTAssertTrue(ExtensionRegistry.hasCachedUpdates)

    // Only equal or older releases means nothing to update
    try seedCachedIndex(makeIndex([makeEntry(id: "sample", version: "1.0.0")]))
    XCTAssertFalse(ExtensionRegistry.hasCachedUpdates)
  }

  // MARK: - Registry dates

  func testRegistryDatesDecodeAsISO8601() throws {
    let json = """
    {
      "id": "a",
      "name": "A",
      "description": "",
      "author": "",
      "homepage": "",
      "addedDate": "2026-08-01T00:00:00Z",
      "category": "extension",
      "latest": {
        "version": "1.0.0",
        "date": "2026-08-12T02:00:00Z",
        "url": "https://example.com/a.js",
        "sha256": "abc"
      }
    }
    """

    let entry = try decodeRegistry(ExtensionEntry.self, from: Data(json.utf8))
    XCTAssertEqual(entry.addedDate, iso8601Date("2026-08-01T00:00:00Z"))
    XCTAssertEqual(entry.latest.date, iso8601Date("2026-08-12T02:00:00Z"))
  }

  // MARK: - ExtensionEntry.featured

  func testFeaturedDefaultsToNilWhenAbsent() throws {
    let json = """
    {
      "id": "a",
      "name": "A",
      "description": "",
      "author": "",
      "homepage": "",
      "category": "extension",
      "latest": { "version": "1.0.0", "url": "https://example.com/a.js", "sha256": "abc" }
    }
    """
    let entry = try JSONDecoder().decode(ExtensionEntry.self, from: Data(json.utf8))
    XCTAssertNil(entry.featured)
  }

  func testFeaturedDecodesWhenPresent() throws {
    let json = """
    {
      "id": "a",
      "name": "A",
      "description": "",
      "author": "",
      "homepage": "",
      "category": "extension",
      "featured": true,
      "latest": { "version": "1.0.0", "url": "https://example.com/a.js", "sha256": "abc" }
    }
    """
    let entry = try JSONDecoder().decode(ExtensionEntry.self, from: Data(json.utf8))
    XCTAssertTrue(try XCTUnwrap(entry.featured))
  }

  // MARK: - ExtensionRelease.date

  func testReleaseDateDecodingIsBackwardCompatible() throws {
    let dated = try decodeRegistry(
      ExtensionRelease.self,
      from: Data(#"{"version":"1.1.0","date":"2026-08-12T02:00:00Z","url":"https://example.com/a.js","sha256":"abc"}"#.utf8)
    )

    let undated = try decodeRegistry(
      ExtensionRelease.self,
      from: Data(#"{"version":"1.0.0","url":"https://example.com/a.js","sha256":"abc"}"#.utf8)
    )

    XCTAssertEqual(dated.date, iso8601Date("2026-08-12T02:00:00Z"))
    XCTAssertNil(undated.date)
  }

  // MARK: - ExtensionIndex.isSupported

  func testIndexSchemaVersionSupport() {
    XCTAssertTrue(ExtensionIndex(schemaVersion: ExtensionIndex.supportedSchemaVersion, extensions: []).isSupported)
    // Older schemas remain readable
    XCTAssertTrue(ExtensionIndex(schemaVersion: ExtensionIndex.supportedSchemaVersion - 1, extensions: []).isSupported)
    // A newer schema means the app is out of date
    XCTAssertFalse(ExtensionIndex(schemaVersion: ExtensionIndex.supportedSchemaVersion + 1, extensions: []).isSupported)
  }

  // MARK: - upsertInstalled

  func testUpsertUpdatesInPlaceAndAppendsNew() throws {
    let dir = try makeTempDir()
    defer {
      try? FileManager.default.removeItem(at: dir)
      ExtensionEnvironment.documentsDirectory = URL.documentsDirectory
    }

    ExtensionEnvironment.documentsDirectory = dir
    try seedExtensions(ids: ["a", "b", "c"], in: dir)

    // Updating an existing id keeps its injection position
    ExtensionConfig.upsertInstalled(makeInstalled(id: "b", version: "2.0.0"))
    XCTAssertEqual(installedIds(in: dir), ["a", "b", "c"])

    // A new id is appended
    ExtensionConfig.upsertInstalled(makeInstalled(id: "d", version: "1.0.0"))
    XCTAssertEqual(installedIds(in: dir), ["a", "b", "c", "d"])
  }

  func testUpsertInsertsNewEntryBeforeBoundary() throws {
    let dir = try makeTempDir()
    defer {
      try? FileManager.default.removeItem(at: dir)
      ExtensionEnvironment.documentsDirectory = URL.documentsDirectory
    }

    ExtensionEnvironment.documentsDirectory = dir
    try seedExtensions(ids: ["extension-a", "theme-a", "local-a"], in: dir)

    ExtensionConfig.upsertInstalled(
      makeInstalled(id: "extension-b", version: "1.0.0"),
      afterID: "extension-a",
      beforeIDs: ["theme-a", "local-a"]
    )

    ExtensionConfig.upsertInstalled(
      makeInstalled(id: "theme-b", version: "1.0.0"),
      afterID: "theme-a",
      beforeIDs: ["local-a"]
    )

    XCTAssertEqual(
      installedIds(in: dir),
      ["extension-a", "extension-b", "theme-a", "theme-b", "local-a"]
    )
  }

  func testUpsertUsesBoundaryWhenCategoryIsEmpty() throws {
    let dir = try makeTempDir()
    defer {
      try? FileManager.default.removeItem(at: dir)
      ExtensionEnvironment.documentsDirectory = URL.documentsDirectory
    }

    ExtensionEnvironment.documentsDirectory = dir
    try seedExtensions(ids: ["theme-a", "local-a"], in: dir)

    ExtensionConfig.upsertInstalled(
      makeInstalled(id: "extension-a", version: "1.0.0"),
      beforeIDs: ["theme-a", "local-a"]
    )

    XCTAssertEqual(installedIds(in: dir), ["extension-a", "theme-a", "local-a"])
  }

  // MARK: - reconcileInstalled

  func testReconcileAppendsNewLocalFilesAfterManagedEntries() throws {
    let dir = try makeTempDir()
    defer {
      try? FileManager.default.removeItem(at: dir)
      ExtensionEnvironment.documentsDirectory = URL.documentsDirectory
    }

    ExtensionEnvironment.documentsDirectory = dir
    try seedExtensions(ids: ["extension-a", "theme-a"], in: dir)

    let scripts = dir.appending(path: "scripts", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: scripts, withIntermediateDirectories: true)

    for id in ["extension-a", "theme-a", "local-b", "local-a"] {
      try Data(id.utf8).write(to: scripts.appending(path: "\(id).js", directoryHint: .notDirectory))
    }

    let styles = dir.appending(path: "styles", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: styles, withIntermediateDirectories: true)
    for id in ["theme-c", "theme-b", "theme-a", "local-b"] {
      try Data(id.utf8).write(to: styles.appending(path: "\(id).css", directoryHint: .notDirectory))
    }

    try Data().write(to: dir.appending(path: "editor.css"))
    ExtensionConfig.reconcileInstalled()

    XCTAssertEqual(installedIds(in: dir), ["extension-a", "theme-a", "local-a", "local-b", "theme-b", "theme-c"])
    XCTAssertEqual(ExtensionConfig.installed.first { $0.id == "theme-a" }?.file, "theme-a.js")
    XCTAssertEqual(ExtensionConfig.installed.last?.file, "theme-c.css")

    let installed = ExtensionConfig.installed
    ExtensionConfig.reconcileInstalled()
    XCTAssertEqual(ExtensionConfig.installed, installed)
    XCTAssertTrue(FileManager.default.fileExists(atPath: styles.appending(path: "theme-a.css").path))
    XCTAssertTrue(FileManager.default.fileExists(atPath: styles.appending(path: "local-b.css").path))
  }

  // MARK: - setEnabled

  func testSetEnabledTogglesFlagInPlace() throws {
    let dir = try makeTempDir()
    defer {
      try? FileManager.default.removeItem(at: dir)
      ExtensionEnvironment.documentsDirectory = URL.documentsDirectory
    }

    ExtensionEnvironment.documentsDirectory = dir
    try seedExtensions(ids: ["a", "b", "c"], in: dir)

    // Absent flag means enabled
    XCTAssertNil(installedRecord(id: "b", in: dir)?["enabled"])

    ExtensionConfig.setEnabled(false, forID: "b")
    XCTAssertEqual(installedRecord(id: "b", in: dir)?["enabled"] as? Bool, false)

    // Order is preserved and siblings are untouched
    XCTAssertEqual(installedIds(in: dir), ["a", "b", "c"])
    XCTAssertNil(installedRecord(id: "a", in: dir)?["enabled"])

    ExtensionConfig.setEnabled(true, forID: "b")
    XCTAssertEqual(installedRecord(id: "b", in: dir)?["enabled"] as? Bool, true)
  }

  func testSetEnabledIgnoresUnknownIdentifier() throws {
    let dir = try makeTempDir()
    defer {
      try? FileManager.default.removeItem(at: dir)
      ExtensionEnvironment.documentsDirectory = URL.documentsDirectory
    }

    ExtensionEnvironment.documentsDirectory = dir
    try seedExtensions(ids: ["a"], in: dir)

    ExtensionConfig.setEnabled(false, forID: "missing")
    XCTAssertEqual(installedIds(in: dir), ["a"])
    XCTAssertNil(installedRecord(id: "a", in: dir)?["enabled"])
  }

  // MARK: - remove / uninstall

  func testRemoveDropsRecordOnly() throws {
    let dir = try makeTempDir()
    defer {
      try? FileManager.default.removeItem(at: dir)
      ExtensionEnvironment.documentsDirectory = URL.documentsDirectory
    }

    ExtensionEnvironment.documentsDirectory = dir
    try seedExtensions(ids: ["a", "b", "c"], in: dir)

    ExtensionConfig.remove(id: "b")
    XCTAssertEqual(installedIds(in: dir), ["a", "c"])

    // Removing an unknown id is a no-op
    ExtensionConfig.remove(id: "missing")
    XCTAssertEqual(installedIds(in: dir), ["a", "c"])
  }

  // MARK: - reorder

  func testReorderChangesInjectionOrder() throws {
    let dir = try makeTempDir()
    defer {
      try? FileManager.default.removeItem(at: dir)
      ExtensionEnvironment.documentsDirectory = URL.documentsDirectory
    }

    ExtensionEnvironment.documentsDirectory = dir
    try seedExtensions(ids: ["a", "b", "c"], in: dir)

    ExtensionConfig.reorder(orderedIDs: ["c", "a", "b"])
    XCTAssertEqual(installedIds(in: dir), ["c", "a", "b"])

    // Ids missing from the new order keep their relative position at the end
    ExtensionConfig.reorder(orderedIDs: ["b"])
    XCTAssertEqual(installedIds(in: dir), ["b", "c", "a"])
  }

  func testUninstallDeletesFileAndRecord() throws {
    let dir = try makeTempDir()
    defer {
      try? FileManager.default.removeItem(at: dir)
      ExtensionEnvironment.documentsDirectory = URL.documentsDirectory
    }

    ExtensionEnvironment.documentsDirectory = dir
    try seedExtensions(ids: ["a", "b"], in: dir)

    let scripts = dir.appending(path: "scripts", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: scripts, withIntermediateDirectories: true)
    let fileURL = scripts.appending(path: "b.js", directoryHint: .notDirectory)
    try Data("console.log('b')".utf8).write(to: fileURL)

    try ExtensionDownloader.uninstall(makeInstalled(id: "b", version: "1.0.0"))
    XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))
    XCTAssertEqual(installedIds(in: dir), ["a"])
  }

  func testReconcileManagesLocalStylesheets() throws {
    let dir = try makeTempDir()
    let original = ExtensionEnvironment.documentsDirectory
    defer {
      ExtensionEnvironment.documentsDirectory = original
      try? FileManager.default.removeItem(at: dir)
    }

    ExtensionEnvironment.documentsDirectory = dir
    let record = ExtensionConfig.Installed(
      id: "paper",
      version: "1.0.0",
      url: nil,
      sha256: nil,
      file: "paper.css",
      enabled: false,
      installDate: nil
    )

    let managed = dir.appending(path: "styles/paper.css")
    let local = dir.appending(path: "styles/local.css")
    try FileManager.default.createDirectory(
      at: managed.deletingLastPathComponent(),
      withIntermediateDirectories: true
    )

    try Data().write(to: managed)
    try Data().write(to: local)
    ExtensionConfig.upsertInstalled(record)
    ExtensionConfig.reconcileInstalled()
    XCTAssertEqual(ExtensionConfig.installed.first, record)

    let adopted = try XCTUnwrap(ExtensionConfig.installed.last)
    XCTAssertEqual(adopted.file, "local.css")
    XCTAssertNil(adopted.version)
    XCTAssertEqual(adopted.sha256?.count, 64)
    XCTAssertTrue(adopted.enabled ?? false)

    ExtensionConfig.setEnabled(false, forID: adopted.id)
    ExtensionConfig.reorder(orderedIDs: [adopted.id, record.id])
    ExtensionConfig.reconcileInstalled()
    XCTAssertEqual(ExtensionConfig.installed.map(\.id), [adopted.id, record.id])
    XCTAssertEqual(ExtensionConfig.installed.first?.enabled, false)

    try ExtensionDownloader.uninstall(record)
    XCTAssertFalse(FileManager.default.fileExists(atPath: managed.path))
    XCTAssertTrue(FileManager.default.fileExists(atPath: local.path))

    ExtensionConfig.upsertInstalled(record)
    ExtensionConfig.reconcileInstalled()
    XCTAssertEqual(ExtensionConfig.installed.map(\.id), [adopted.id])

    try ExtensionDownloader.uninstall(adopted)
    XCTAssertFalse(FileManager.default.fileExists(atPath: local.path))
    XCTAssertTrue(ExtensionConfig.installed.isEmpty)
  }

  func testCSSInstallValidatesAndOverwritesLocalFile() async throws {
    let dir = try makeTempDir()
    let original = ExtensionEnvironment.documentsDirectory
    defer {
      ExtensionEnvironment.documentsDirectory = original
      try? FileManager.default.removeItem(at: dir)
    }

    ExtensionEnvironment.documentsDirectory = dir
    let bytes = Data("abc".utf8)
    let digest = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
    let url = "https://example.com/v1/palette.css?download=1"
    let destination = dir.appending(path: "styles/paper.css")

    for (category, hash, failure) in [
      (ExtensionEntry.Category.extension, digest, ExtensionDownloader.Failure.unsupportedFormat),
      (.theme, "bad", .integrityMismatch),
      (.theme, digest, .invalidThemeMetadata),
    ] {
      do {
        _ = try await ExtensionDownloader.install(entry: makeEntry(id: "paper", category: category, url: url, sha256: hash)) { _ in bytes }
        XCTFail("Expected install to fail")
      } catch let error as ExtensionDownloader.Failure {
        XCTAssertEqual(error, failure)
      }

      XCTAssertFalse(FileManager.default.fileExists(atPath: destination.path))
    }

    let theme = makeEntry(id: "paper", category: .theme, url: url, sha256: digest, colorScheme: .both)
    try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("/* manually installed theme */".utf8).write(to: destination)

    let record = try await ExtensionDownloader.install(entry: theme) { _ in bytes }
    XCTAssertEqual(record.file, "paper.css")
    XCTAssertEqual(record.sha256, digest)
    XCTAssertEqual(try Data(contentsOf: destination), bytes)
    XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appending(path: "scripts/paper.js").path))

    ExtensionConfig.upsertInstalled(record)
    ExtensionConfig.setEnabled(false, forID: record.id)
    ExtensionConfig.reconcileInstalled(registry: nil)

    let saved = try XCTUnwrap(ExtensionConfig.installed.first)
    XCTAssertEqual(saved.theme?.name, "paper")
    XCTAssertEqual(saved.theme?.colorScheme, .both)

    let fallback = try await ExtensionDownloader.install(
      entry: makeEntry(id: "paper", category: .theme, url: url, sha256: digest)
    ) { _ in bytes }

    XCTAssertEqual(
      fallback.theme,
      saved.theme
    )

    let updated = try await ExtensionDownloader.install(entry: makeEntry(
      id: "paper", name: "Paper Updated", category: .theme, url: url, sha256: digest, colorScheme: .dark
    )) { _ in bytes }

    let merged = updated.merging(preserving: saved)
    XCTAssertEqual(merged.theme?.name, "Paper Updated")
    XCTAssertEqual(merged.theme?.colorScheme, .dark)
    XCTAssertFalse(merged.enabled ?? true)
  }

  func testReconcileBackfillsThemeMetadataOnlyOnce() throws {
    let dir = try makeTempDir()
    let original = ExtensionEnvironment.documentsDirectory
    defer {
      ExtensionEnvironment.documentsDirectory = original
      try? FileManager.default.removeItem(at: dir)
    }

    ExtensionEnvironment.documentsDirectory = dir
    let styles = dir.appending(path: "styles")
    try FileManager.default.createDirectory(at: styles, withIntermediateDirectories: true)
    try Data().write(to: styles.appending(path: "paper.css"))
    try Data().write(to: styles.appending(path: "local.css"))
    let record = ExtensionConfig.Installed(
      id: "paper", version: "1", url: nil, sha256: nil, file: "paper.css", enabled: false, installDate: nil
    )

    ExtensionConfig.upsertInstalled(record)
    let theme = makeEntry(id: "paper", category: .theme, url: "https://example.com/paper.css", colorScheme: .dark)

    ExtensionConfig.reconcileInstalled(registry: makeIndex([theme]))
    let stored = try XCTUnwrap(ExtensionConfig.installed.first)
    XCTAssertEqual(stored.theme?.colorScheme, .dark)
    XCTAssertFalse(stored.enabled ?? true)
    XCTAssertNil(ExtensionConfig.installed.last?.theme)

    ExtensionConfig.reconcileInstalled(registry: nil)
    XCTAssertEqual(ExtensionConfig.installed.first, stored)

    let changed = makeEntry(id: "paper", category: .theme, url: "https://example.com/paper.css", colorScheme: .light)
    ExtensionConfig.reconcileInstalled(registry: makeIndex([changed]))
    XCTAssertEqual(ExtensionConfig.installed.first, stored)
  }

  func testLegacyRegistryURLsStillInstallAndOfferJavaScriptUpdates() async throws {
    let dir = try makeTempDir()
    let original = ExtensionEnvironment.documentsDirectory
    defer {
      ExtensionEnvironment.documentsDirectory = original
      try? FileManager.default.removeItem(at: dir)
    }

    ExtensionEnvironment.documentsDirectory = dir
    let bytes = Data("abc".utf8)
    let digest = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
    for url in ["https://example.com/download?id=123", "https://example.com/download.php?id=123"] {
      for category in [ExtensionEntry.Category.extension, .theme] {
        let entry = makeEntry(id: "legacy", version: "2.0.0", category: category, url: url, sha256: digest)
        let installed = makeInstalled(id: "legacy", version: "1.0.0")
        XCTAssertEqual(
          ExtensionRegistry.availableUpdates(index: makeIndex([entry]), installed: [installed]).first?.entry,
          entry
        )

        let record = try await ExtensionDownloader.install(entry: entry) { _ in bytes }
        XCTAssertNil(record.theme)
        XCTAssertEqual(record.file, "legacy.js")
        XCTAssertEqual(try Data(contentsOf: dir.appending(path: "scripts/legacy.js")), bytes)
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appending(path: "styles/legacy.css").path))
      }
    }
  }
}

// MARK: - Private

private extension ExtensionCoreTests {
  func makeRelease(version: String, minAppVersion: String?) -> ExtensionRelease {
    ExtensionRelease(
      version: version,
      url: "https://example.com/sample.js",
      sha256: "abc",
      minAppVersion: minAppVersion,
      notes: nil
    )
  }

  func makeRelease(url: String) -> ExtensionRelease {
    ExtensionRelease(
      version: "1.0.0",
      url: url,
      sha256: "abc",
      minAppVersion: nil,
      notes: nil
    )
  }

  func makeEntry(
    id: String,
    name: String? = nil,
    version: String = "1.0.0",
    minAppVersion: String? = nil,
    category: ExtensionEntry.Category = .extension,
    addedDate: String? = nil,
    releaseDate: String? = nil,
    featured: Bool? = nil,
    url: String = "https://example.com/sample.js",
    sha256: String = "abc",
    colorScheme: ExtensionEntry.ColorScheme? = nil
  ) -> ExtensionEntry {
    ExtensionEntry(
      id: id,
      name: name ?? id,
      description: "",
      author: "",
      homepage: "",
      addedDate: addedDate.map(iso8601Date),
      category: category,
      colorScheme: colorScheme,
      colorPatterns: nil,
      featured: featured,
      latest: ExtensionRelease(
        version: version,
        url: url,
        sha256: sha256,
        minAppVersion: minAppVersion,
        date: releaseDate.map(iso8601Date),
        notes: nil
      )
    )
  }

  func makeIndex(_ extensions: [ExtensionEntry]) -> ExtensionIndex {
    ExtensionIndex(schemaVersion: 1, extensions: extensions)
  }

  func makeInstalled(
    id: String,
    version: String?
  ) -> ExtensionConfig.Installed {
    ExtensionConfig.Installed(
      id: id,
      version: version,
      url: nil,
      sha256: nil,
      file: "\(id).js",
      enabled: nil,
      installDate: nil
    )
  }

  func makeTempDir() throws -> URL {
    let dir = FileManager.default.temporaryDirectory
      .appending(path: "ExtensionCoreTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
  }

  func seedExtensions(ids: [String], in dir: URL) throws {
    let installed = ids.map { "{ \"id\": \"\($0)\", \"file\": \"\($0).js\" }" }.joined(separator: ",\n")
    let json = "{ \"installed\": [\n\(installed)\n] }"
    try Data(json.utf8).write(to: dir.appending(path: "extensions.json", directoryHint: .notDirectory))
  }

  /// Writes extensions.json for records that carry a version, so update comparisons have something to compare.
  func seedInstalled(_ installed: [ExtensionConfig.Installed], in dir: URL) throws {
    let records = installed.map { item -> String in
      let version = item.version.map { "\"version\": \"\($0)\", " } ?? ""
      return "{ \(version)\"id\": \"\(item.id)\", \"file\": \"\(item.file)\" }"
    }

    let json = "{ \"installed\": [\n\(records.joined(separator: ",\n"))\n] }"
    try Data(json.utf8).write(to: dir.appending(path: "extensions.json", directoryHint: .notDirectory))
  }

  /// Writes a registry index to the on-disk cache location read by `cachedIndex`.
  func seedCachedIndex(_ index: ExtensionIndex) throws {
    let cacheDir = ExtensionEnvironment.indexCacheDirectory
    try FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)

    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    let data = try encoder.encode(index)
    try data.write(to: cacheDir.appending(path: "index.json", directoryHint: .notDirectory))
  }

  func decodeRegistry<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return try decoder.decode(type, from: data)
  }

  func iso8601Date(_ value: String) -> Date {
    ISO8601DateFormatter().date(from: value) ?? .distantPast
  }

  func installedIds(in dir: URL) -> [String] {
    let url = dir.appending(path: "extensions.json", directoryHint: .notDirectory)
    guard let data = try? Data(contentsOf: url),
          let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let installed = object["installed"] as? [[String: Any]] else {
      return []
    }

    return installed.compactMap { $0["id"] as? String }
  }

  func installedRecord(id: String, in dir: URL) -> [String: Any]? {
    let url = dir.appending(path: "extensions.json", directoryHint: .notDirectory)
    guard let data = try? Data(contentsOf: url),
          let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let installed = object["installed"] as? [[String: Any]] else {
      return nil
    }

    return installed.first { $0["id"] as? String == id }
  }
}
