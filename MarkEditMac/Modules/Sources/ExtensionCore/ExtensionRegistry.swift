//
//  ExtensionRegistry.swift
//
//  Created by cyan on 7/11/26.
//

import Foundation
import MarkEditCore
import MarkEditKit

/// A published release for a registry entry.
public struct ExtensionRelease: Codable, Equatable, Sendable {
  public let version: String
  public let url: String
  public let sha256: String
  public let minAppVersion: String?
  public let date: Date?
  public let notes: String?

  public init(
    version: String,
    url: String,
    sha256: String,
    minAppVersion: String?,
    date: Date? = nil,
    notes: String?
  ) {
    self.version = version
    self.url = url
    self.sha256 = sha256
    self.minAppVersion = minAppVersion
    self.date = date
    self.notes = notes
  }
}

extension ExtensionRelease {
  /// A browsable page for this release: the GitHub release page for a release-asset URL.
  public var pageURL: URL? {
    guard let components = URLComponents(string: url), let host = components.host else {
      return nil
    }

    // github.com/{owner}/{repo}/releases/download/{tag}/{asset} -> release page
    let parts = components.path.split(separator: "/").map(String.init)
    if host == "github.com", parts.count >= 6, parts[2] == "releases", parts[3] == "download" {
      return URL(string: "https://github.com/\(parts[0])/\(parts[1])/releases/tag/\(parts[4])")
    }

    // Source pinned to a ref: raw.githubusercontent.com/{owner}/{repo}/{ref}/...
    // or github.com/{owner}/{repo}/blob/{ref}/... (e.g. a ?raw=true link).
    let source: (owner: String, repo: String, ref: String)? = {
      if host == "raw.githubusercontent.com", parts.count >= 4 {
        let ref = parts.count >= 6 && parts[2] == "refs" && parts[3] == "tags" ? parts[4] : parts[2]
        return (parts[0], parts[1], ref)
      }

      if host == "github.com", parts.count >= 5, parts[2] == "blob" {
        return (parts[0], parts[1], parts[3])
      }

      return nil
    }()

    if let source {
      // MarkEdit-app repos always tag a release, so prefer the release page
      let official = source.owner.caseInsensitiveCompare("MarkEdit-app") == .orderedSame
      let path = official ? "releases/tag" : "tree"
      return URL(string: "https://github.com/\(source.owner)/\(source.repo)/\(path)/\(source.ref)")
    }

    // Fall back to the host root
    return URL(string: "\(components.scheme ?? "https")://\(host)")
  }

  /// Whether the running app meets this release's minimum version requirement.
  var isCompatible: Bool {
    guard let minAppVersion, !minAppVersion.isEmpty else {
      return true
    }

    let current = ExtensionEnvironment.appVersion
    return minAppVersion.compare(current, options: .numeric) != .orderedDescending
  }
}

/// A single extension or theme in the registry index.
public struct ExtensionEntry: Codable, Equatable, Sendable {
  public enum Category: String, Codable, Sendable {
    case `extension`
    case theme
  }

  public enum Group: String, Codable, CaseIterable, Sendable {
    case editing, writing, navigation, display, export, utility

    public init(from decoder: any Decoder) throws {
      let rawValue = try decoder.singleValueContainer().decode(String.self)
      self = Self(rawValue: rawValue) ?? .utility
    }
  }

  public enum ColorScheme: String, Codable, Sendable {
    case light
    case dark
    case both
  }

  public let id: String
  public let name: String
  public let description: String
  public let keywords: String?
  public let author: String
  public let homepage: String
  public let addedDate: Date?
  public let category: Category
  public let group: Group?
  public let icon: String?
  public let colorScheme: ColorScheme?
  public let colorPatterns: [String]?
  public let featured: Bool?
  public let latest: ExtensionRelease
  public let latestCss: ExtensionRelease?

  public init(
    id: String,
    name: String,
    description: String,
    keywords: String? = nil,
    author: String,
    homepage: String,
    addedDate: Date? = nil,
    category: Category,
    group: Group? = nil,
    icon: String? = nil,
    colorScheme: ColorScheme?,
    colorPatterns: [String]?,
    featured: Bool?,
    latest: ExtensionRelease,
    latestCss: ExtensionRelease? = nil
  ) {
    self.id = id
    self.name = name
    self.description = description
    self.keywords = keywords
    self.author = author
    self.homepage = homepage
    self.addedDate = addedDate
    self.category = category
    self.group = group
    self.icon = icon
    self.colorScheme = colorScheme
    self.colorPatterns = colorPatterns
    self.featured = featured
    self.latest = latest
    self.latestCss = latestCss
  }
}

extension ExtensionEntry {
  /// The release selected for this app; compatibility is checked separately.
  public var preferredRelease: ExtensionRelease {
    latestCss ?? latest
  }

  public var fileType: ExtensionConfig.FileType? {
    guard let url = URL(string: preferredRelease.url) else {
      return nil
    }

    if latestCss != nil {
      return category == .theme && url.pathExtension.lowercased() == "css" ? .stylesheet : nil
    }

    // Default to JavaScript for legacy URLs without a recognized extension
    let fileType = ExtensionConfig.FileType(rawValue: url.pathExtension.lowercased()) ?? .script
    guard fileType == .script || category == .theme else {
      return nil
    }

    return fileType
  }

  public static func byName(_ lhs: Self, _ rhs: Self) -> Bool {
    let order = lhs.name.localizedStandardCompare(rhs.name)
    return order == .orderedSame ? lhs.id < rhs.id : order == .orderedAscending
  }

  public static func recentReleases(in entries: [Self], asOf now: Date = .now) -> [Self] {
    let ranked = entries
      .compactMap { entry -> (entry: Self, date: Date)? in
        guard let date = entry.preferredRelease.date ?? entry.addedDate, date <= now else {
          return nil
        }

        return (entry, date)
      }
      .sorted { lhs, rhs in
        lhs.date == rhs.date ? byName(lhs.entry, rhs.entry) : lhs.date > rhs.date
      }

    let perCategory = 8
    let limitTotal = 2 * perCategory
    let extensions = ranked.indices.filter {
      ranked[$0].entry.category == .extension
    }

    let themes = ranked.indices.filter {
      ranked[$0].entry.category == .theme
    }

    let selected = extensions.prefix(max(perCategory, limitTotal - themes.count))
      + themes.prefix(max(perCategory, limitTotal - extensions.count))

    return selected.sorted().map {
      ranked[$0].entry
    }
  }
}

/// The registry index the app reads, built by CI from the extensions repo.
public struct ExtensionIndex: Codable, Equatable, Sendable {
  /// Highest schema version this app understands; bump when the index format changes incompatibly.
  public static let supportedSchemaVersion = 1

  public let schemaVersion: Int
  public let extensions: [ExtensionEntry]

  public init(schemaVersion: Int, extensions: [ExtensionEntry]) {
    self.schemaVersion = schemaVersion
    self.extensions = extensions
  }

  /// Whether the app can read this index; a newer schema means the app is out of date.
  public var isSupported: Bool {
    schemaVersion <= Self.supportedSchemaVersion
  }
}

/// An installed extension paired with its newer registry entry.
public struct ExtensionUpdate: Sendable {
  public let installed: ExtensionConfig.Installed
  public let entry: ExtensionEntry

  /// The app version needed, set only when the running app is too old.
  public var unmetAppVersion: String? {
    entry.preferredRelease.isCompatible ? nil : entry.preferredRelease.minAppVersion
  }
}

/// Fetches and caches the registry index.
///
/// A conditional GET revalidates the cache (304, no body), the last good index is kept
/// on disk and returned when offline or when a check is skipped.
public enum ExtensionRegistry {
  /// Most recently cached index, if any.
  public static var cachedIndex: ExtensionIndex? {
    guard let data = try? Data(contentsOf: Cache.indexURL) else {
      return nil
    }

    guard let index = decodeIndex(from: data) else {
      return nil
    }

    return index.isSupported ? index : nil
  }

  /// Whether the user-facing update prompt is due.
  public static var shouldPromptUpdates: Bool {
  #if DEBUG
    // A mock index makes every check fire, so the update flow is easy to trigger
    if mockIndex != nil {
      return true
    }
  #endif

    // Only the interrupting behaviors prompt, and at most once per interval
    switch ExtensionConfig.updateBehavior {
    case .never, .quiet: return false
    case .notify, .automatic: return elapsedSincePrompt >= Constants.promptInterval
    }
  }

  /// Record that update prompt cadence has been satisfied.
  public static func recordUpdatePrompt() {
    Cache.recordPrompt()
  }

  /// Refreshes the index from the network, honoring the configured cadence.
  ///
  /// - Parameter force: bypass the cadence check, e.g. a manual "Refresh".
  @discardableResult
  public static func refresh(force: Bool = false) async -> ExtensionIndex? {
  #if DEBUG
    // Bypass the network and serve a hand-authored index when present
    if let mockIndex {
      return mockIndex
    }
  #endif

    // Fetch when forced, when the index is due for revalidation, or when there's no usable cache
    // to fall back on (index.json deleted or fails to decode while metadata.json still looks recent).
    // ".never" only suppresses background fetches; force still serves user-initiated refreshes.
    let cached = cachedIndex
    let allowsBackgroundFetch = ExtensionConfig.updateBehavior != .never

    guard force || (allowsBackgroundFetch && (shouldRefreshIndex || cached == nil)) else {
      return cached
    }

    guard let url = ExtensionConfig.registryURL else {
      Logger.log(.error, "Invalid registry url in extensions.json")
      return cachedIndex
    }

    guard url.scheme?.lowercased() == "https" else {
      Logger.log(.error, "Registry url must be served over https")
      return cachedIndex
    }

    var request = URLRequest(url: url)
    request.cachePolicy = .reloadIgnoringLocalCacheData // We manage revalidation ourselves

    // Only revalidate when there's a cached body a 304 can fall back on, otherwise force a full fetch
    if cached != nil, let etag = Cache.metadata?.etag {
      request.setValue(etag, forHTTPHeaderField: "If-None-Match")
    }

    guard let (data, response) = try? await URLSession.shared.data(for: request) else {
      Logger.log(.error, "Failed to reach the extension registry")
      return cachedIndex
    }

    guard let httpResponse = response as? HTTPURLResponse else {
      Logger.log(.error, "Invalid response from the extension registry")
      return cachedIndex
    }

    switch httpResponse.statusCode {
    case 304:
      // Not Modified, the cache is still current
      return fallbackIndex()
    case 200:
      guard let index = decodeIndex(from: data) else {
        Logger.log(.error, "Failed to decode the registry index")
        return fallbackIndex()
      }

      guard index.isSupported else {
        Logger.log(.error, "Registry schemaVersion \(index.schemaVersion) is newer than supported, update MarkEdit")
        return fallbackIndex()
      }

      Cache.save(indexData: data, etag: httpResponse.value(forHTTPHeaderField: "ETag"))
      return index
    default:
      Logger.log(.error, "Unexpected registry status code: \(httpResponse.statusCode)")
      return fallbackIndex()
    }
  }

  /// Newer releases and JS-to-CSS theme migrations, with incompatible releases flagged.
  public static func availableUpdates(
    index: ExtensionIndex,
    installed: [ExtensionConfig.Installed] = ExtensionConfig.installed
  ) -> [ExtensionUpdate] {
    installed.compactMap { installed in
      guard let entry = (index.extensions.first { $0.id == installed.id }),
            let fileType = entry.fileType else {
        return nil
      }

      guard installed.version != nil || installed.shouldMigrate else {
        return nil
      }

      // The histories are independent: a format migration need not increase the version
      if installed.fileType == .script, fileType == .stylesheet {
        return ExtensionUpdate(installed: installed, entry: entry)
      }

      guard installed.fileType == fileType else {
        return nil
      }

      // Version-less official scripts (pre-registry) adopt the latest
      guard let version = installed.version else {
        return ExtensionUpdate(installed: installed, entry: entry)
      }

      // Skip older or equal versions
      guard entry.preferredRelease.version.compare(version, options: .numeric) == .orderedDescending else {
        return nil
      }

      return ExtensionUpdate(installed: installed, entry: entry)
    }
  }

  /// Whether the cached index offers any update the running app can install.
  ///
  /// Reads from disk only, never triggers a network fetch.
  public static var hasCachedUpdates: Bool {
    guard let index = cachedIndex else {
      return false
    }

    return availableUpdates(index: index).contains { $0.unmetAppVersion == nil }
  }
}

// MARK: - Private

private extension ExtensionRegistry {
#if DEBUG
  /// Reads debug/mock-index.json, if the user placed one there for testing.
  static var mockIndex: ExtensionIndex? {
    let url = ExtensionEnvironment.debugDirectory.appending(path: "mock-index.json", directoryHint: .notDirectory)
    guard let data = try? Data(contentsOf: url) else {
      return nil
    }

    return decodeIndex(from: data)
  }
#endif

  static func decodeIndex(from data: Data) -> ExtensionIndex? {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return try? decoder.decode(ExtensionIndex.self, from: data)
  }

  /// The cached index to use when a refresh can't produce a new one.
  ///
  /// Records the check (backing off the cadence) only when a cache actually exists.
  /// With no cache, `lastChecked` is left untouched so the next launch or timer retries
  /// soon instead of waiting out the full cadence with no usable index.
  static func fallbackIndex() -> ExtensionIndex? {
    let cached = cachedIndex
    if cached != nil {
      Cache.touch()
    }

    return cached
  }

  /// Background index revalidation cadence.
  static var shouldRefreshIndex: Bool {
    guard ExtensionConfig.updateBehavior != .never else {
      return false
    }

    return elapsedSinceLastCheck >= Constants.indexTTL
  }

  static var elapsedSinceLastCheck: TimeInterval {
    guard let lastChecked = Cache.metadata?.lastChecked else {
      return .greatestFiniteMagnitude
    }

    return Date.now.timeIntervalSince(lastChecked)
  }

  static var elapsedSincePrompt: TimeInterval {
    guard let lastPrompted = Cache.metadata?.lastPrompted else {
      return .greatestFiniteMagnitude
    }

    return Date.now.timeIntervalSince(lastPrompted)
  }

  enum Constants {
    static let hour: TimeInterval = 60 * 60
    static let day: TimeInterval = 24 * hour

    /// Keep the catalog current, independently of prompting.
    static let indexTTL: TimeInterval = hour

    /// Interrupt about updates at most once per day (notify/automatic behaviors).
    static let promptInterval: TimeInterval = day
  }

  /// On-disk cache of the index bytes plus revalidation metadata.
  enum Cache {
    struct Metadata: Codable {
      let etag: String?
      let lastChecked: Date
      let lastPrompted: Date?
    }

    static var indexURL: URL {
      directory.appending(path: "index.json", directoryHint: .notDirectory)
    }

    static var metadata: Metadata? {
      guard let data = try? Data(contentsOf: metadataURL) else {
        return nil
      }

      return try? JSONDecoder().decode(Metadata.self, from: data)
    }

    static func save(indexData: Data, etag: String?) {
      ensureDirectory()

      try? indexData.write(to: indexURL, options: .atomic)
      write(metadata: Metadata(etag: etag, lastChecked: .now, lastPrompted: metadata?.lastPrompted))
    }

    /// Record a check that returned no body (304), preserving the etag.
    static func touch() {
      write(metadata: Metadata(etag: metadata?.etag, lastChecked: .now, lastPrompted: metadata?.lastPrompted))
    }

    /// Record that the update prompt was just shown.
    static func recordPrompt() {
      let current = metadata
      write(metadata: Metadata(etag: current?.etag, lastChecked: current?.lastChecked ?? .now, lastPrompted: .now))
    }

    private static var directory: URL {
      ExtensionEnvironment.indexCacheDirectory
    }

    private static var metadataURL: URL {
      directory.appending(path: "metadata.json", directoryHint: .notDirectory)
    }

    private static func write(metadata: Metadata) {
      ensureDirectory()

      if let data = try? JSONEncoder().encode(metadata) {
        try? data.write(to: metadataURL, options: .atomic)
      }
    }

    private static func ensureDirectory() {
      try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }
  }
}
