//
//  ExtensionConfig.swift
//
//  Created by cyan on 7/11/26.
//

import Foundation
import MarkEditCore
import MarkEditKit

/// App-side state for editor extensions, stored as "extensions.json".
///
/// Read fresh from disk on each access, so app writes (install/update/reconcile) and manual edits
/// both take effect without a relaunch. The remote catalog is fetched by `ExtensionRegistry`.
public enum ExtensionConfig {
  public enum FileType: String, CaseIterable, Sendable {
    case script = "js"
    case stylesheet = "css"

    func directory(in documents: URL) -> URL {
      documents.appending(
        path: self == .script ? "scripts" : "styles",
        directoryHint: .isDirectory
      ).resolvingSymbolicLink
    }
  }

  struct Definition: Codable {
    let __schema: String?
    let registryURL: String?
    let updateBehavior: UpdateBehavior?
    let installed: [Installed]?

    enum CodingKeys: String, CodingKey {
      case __schema = "$schema"
      case registryURL = "registry.url"
      case updateBehavior = "registry.updateBehavior"
      case installed
    }
  }

  /// How the app handles extension updates, mirroring the app's own update vocabulary (never/quiet/notify) plus automatic.
  public enum UpdateBehavior: String, Codable, Sendable {
    case never     // Don't reach the registry in the background
    case quiet     // Surface updates in the Extensions window only
    case notify    // Ask before updating
    case automatic // Update automatically
  }

  /// Metadata needed to use an installed CSS theme without the registry.
  public struct Theme: Codable, Equatable, Sendable {
    public let name: String
    public let colorScheme: ExtensionEntry.ColorScheme
    public let colorPatterns: [String]?

    public init?(entry: ExtensionEntry) {
      guard entry.fileType == .stylesheet else {
        return nil
      }

      guard let colorScheme = entry.colorScheme else {
        Logger.log(.error, "Missing color scheme for CSS theme \(entry.id)")
        return nil
      }

      self.name = entry.name
      self.colorScheme = colorScheme
      self.colorPatterns = entry.colorPatterns
    }
  }

  /// A single installed extension, array order is injection order.
  public struct Installed: Codable, Equatable, Sendable {
    public let id: String
    public let version: String?
    public let url: String?
    public let sha256: String?
    public let file: String
    public let enabled: Bool? // Absent means enabled, tolerates hand-edited files
    public let installDate: String?
    public let theme: Theme?

    public var fileType: FileType? {
      FileType(rawValue: (file as NSString).pathExtension.lowercased())
    }

    public var isCssTheme: Bool {
      // Older registry installs have a version but may not yet have a metadata snapshot
      fileType == .stylesheet && (theme != nil || version != nil)
    }

    public func fileURL(in documents: URL) -> URL? {
      guard file == (file as NSString).lastPathComponent else {
        return nil
      }

      return fileType?.directory(in: documents).appending(path: file, directoryHint: .notDirectory)
    }

    public init(
      id: String,
      version: String?,
      url: String?,
      sha256: String?,
      file: String,
      enabled: Bool?,
      installDate: String?,
      theme: Theme? = nil
    ) {
      self.id = id
      self.version = version
      self.url = url
      self.sha256 = sha256
      self.file = file
      self.enabled = enabled
      self.installDate = installDate
      self.theme = theme
    }
  }

  /// Registry index url, overridable to a mirror.
  static var registryURL: URL? {
    let string = currentDefinition?.registryURL ?? Constants.defaultRegistryURL
    return URL(string: string)
  }

  public static var updateBehavior: UpdateBehavior {
    // Default to quiet: keep the catalog fresh and surface updates in the window without interrupting
    currentDefinition?.updateBehavior ?? .quiet
  }

  /// Persists how the app handles extension updates.
  public static func setUpdateBehavior(_ updateBehavior: UpdateBehavior) {
    persist(updateBehavior: updateBehavior)
  }

  public static var installed: [Installed] {
    currentDefinition?.installed ?? []
  }

  /// Retains installed files that still exist and adopts new local scripts and stylesheets.
  ///
  /// The filesystem is the source of truth: records whose file was removed are dropped,
  /// untracked files are adopted in discovery order, and nothing is written when
  /// already in sync.
  public static func reconcileInstalled(registry: ExtensionIndex? = ExtensionRegistry.cachedIndex) {
    let documents = ExtensionEnvironment.documentsDirectory
    let onDiskURLs = FileType.allCases.flatMap {
      $0.directory(in: documents).sortedFiles(types: [$0.rawValue])
    }

    let onDiskFiles = onDiskURLs.map(\.lastPathComponent)
    let installed = currentDefinition?.installed ?? []
    let tracked = Set(installed.map(\.file))
    let existing = Set(onDiskFiles)

    // Drop records whose file was removed, keep the rest in order
    let retained = installed.filter {
      existing.contains($0.file)
    }

    // Keep IDs unique without renaming files or changing existing registry identity
    var identifiers = Set(retained.map(\.id))
    let adopted = onDiskURLs
      .filter { !tracked.contains($0.lastPathComponent) }
      .filter {
        let id = identifier(fromFileName: $0.lastPathComponent)
        guard identifiers.insert(id).inserted else {
          Logger.log(.error, "Skipping local extension \($0.lastPathComponent): identifier '\(id)' is already installed")
          return false
        }

        return true
      }
      .map { Installed(adopting: $0) }

    let reconciled = (retained + adopted).map { $0.addingThemeMetadata(from: registry) }
    guard reconciled != installed else {
      return
    }

    persist(installed: reconciled)
  }

  /// Persists an installed extension, placing a new entry at the requested insertion boundary.
  public static func upsertInstalled(
    _ entry: Installed,
    afterID: String? = nil,
    beforeIDs: Set<String> = []
  ) {
    var installed = currentDefinition?.installed ?? []
    if let index = (installed.firstIndex { $0.id == entry.id }) {
      installed[index] = entry
    } else if let index = (installed.firstIndex { $0.id == afterID }) {
      installed.insert(entry, at: index + 1)
    } else if let index = (installed.firstIndex { beforeIDs.contains($0.id) }) {
      installed.insert(entry, at: index)
    } else {
      installed.append(entry)
    }

    persist(installed: installed)
  }

  /// Set enabled for an installed id.
  public static func setEnabled(_ enabled: Bool, forID id: String) {
    guard var installed = currentDefinition?.installed else {
      return
    }

    guard let index = (installed.firstIndex { $0.id == id }) else {
      return
    }

    installed[index] = installed[index].settingEnabled(enabled)
    persist(installed: installed)
  }

  /// Remove an installed record by id.
  public static func remove(id: String) {
    guard let installed = currentDefinition?.installed else {
      return
    }

    let filtered = installed.filter {
      $0.id != id
    }

    guard filtered.count != installed.count else {
      return
    }

    persist(installed: filtered)
  }

  /// Reorder installed records by id; unmatched ids stay at the end.
  public static func reorder(orderedIDs: [String]) {
    guard let installed = currentDefinition?.installed else {
      return
    }

    let recordsByID = Dictionary(installed.map { ($0.id, $0) }) { lhs, _ in lhs }
    let coveredIDs = Set(orderedIDs)

    let reordered = orderedIDs.compactMap {
      recordsByID[$0]
    } + installed.filter {
      !coveredIDs.contains($0.id)
    }

    if reordered.map(\.id) != installed.map(\.id) {
      persist(installed: reordered)
    }
  }

  /// Derives a kebab-case id from a file name, e.g. "markedit-preview.js" -> "markedit-preview".
  static func identifier(fromFileName fileName: String) -> String {
    let url = URL(fileURLWithPath: fileName).deletingPathExtension()
    let kebabCased = url.lastPathComponent.kebabCased
    return kebabCased.isEmpty ? "extension" : kebabCased
  }

  public static var defaultContents: String {
    encode(definition: defaultDefinition)?.toString() ?? ""
  }
}

// MARK: - Private

private extension ExtensionConfig {
  enum Constants {
    static let defaultRegistryURL = "https://raw.githubusercontent.com/MarkEdit-app/extensions/main/index.json"
    static let schemaURL = "https://raw.githubusercontent.com/MarkEdit-app/schemas/main/extensions.json"
  }

  static let defaultDefinition = Definition(
    __schema: Constants.schemaURL,
    registryURL: Constants.defaultRegistryURL,
    updateBehavior: .quiet,
    installed: []
  )

  /// The definition, read fresh from disk on each access (the file is app-managed, not cached).
  static var currentDefinition: Definition? {
    guard let data = try? Data(contentsOf: ExtensionEnvironment.extensionsURL) else {
      return nil
    }

    return try? JSONDecoder().decode(Definition.self, from: data)
  }

  static func encode(definition: Definition) -> Data? {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]

    let jsonData = try? encoder.encode(definition)
    Logger.assert(jsonData != nil, "Failed to encode object: \(definition)")

    return jsonData
  }

  /// Rewrites extensions.json, changing only the provided fields and preserving the rest.
  static func persist(
    updateBehavior: UpdateBehavior? = nil,
    installed: [Installed]? = nil
  ) {
    let base = currentDefinition ?? defaultDefinition
    let definition = Definition(
      __schema: base.__schema ?? Constants.schemaURL,
      registryURL: base.registryURL,
      updateBehavior: updateBehavior ?? base.updateBehavior,
      installed: installed ?? base.installed
    )

    guard let data = encode(definition: definition) else {
      return
    }

    do {
      try data.write(to: ExtensionEnvironment.extensionsURL, options: .atomic)
    } catch {
      Logger.log(.error, "Failed to write extensions.json")
    }
  }
}

public extension ExtensionConfig.Installed {
  /// Whether this is an extension that can be migrated to the registry.
  var shouldMigrate: Bool {
    version == nil && id.lowercased().hasPrefix("markedit-")
  }

  /// Adopts a local script or stylesheet as an untracked extension.
  ///
  /// The filesystem supplies `sha256` (hash of the current bytes) and `installDate` (file
  /// creation date); `version` and `url` stay nil until the registry claims it.
  init(adopting fileURL: URL) {
    let fileName = fileURL.lastPathComponent
    let sha256 = (try? Data(contentsOf: fileURL))?.sha256Hash
    let created = (try? fileURL.resourceValues(forKeys: [.creationDateKey]))?.creationDate

    self.init(
      id: ExtensionConfig.identifier(fromFileName: fileName),
      version: nil,
      url: nil,
      sha256: sha256,
      file: fileName,
      enabled: true,
      installDate: created.map { $0.ISO8601Format() }
    )
  }

  /// A freshly downloaded record that keeps user-managed and provenance fields from a previous install.
  func merging(preserving previous: Self) -> Self {
    Self(
      id: id,
      version: version,
      url: url,
      sha256: sha256,
      file: file,
      enabled: previous.enabled,
      installDate: previous.installDate ?? installDate,
      theme: theme ?? previous.theme
    )
  }

  /// A copy with the enabled flag set explicitly.
  func settingEnabled(_ enabled: Bool) -> Self {
    Self(
      id: id,
      version: version,
      url: url,
      sha256: sha256,
      file: file,
      enabled: enabled,
      installDate: installDate,
      theme: theme
    )
  }
}

private extension ExtensionConfig.Installed {
  func addingThemeMetadata(from registry: ExtensionIndex?) -> Self {
    guard fileType == .stylesheet, theme == nil,
          let entry = (registry?.extensions.first { $0.id == id }),
          let theme = ExtensionConfig.Theme(entry: entry) else {
      return self
    }

    return Self(
      id: id,
      version: version,
      url: url,
      sha256: sha256,
      file: file,
      enabled: enabled,
      installDate: installDate,
      theme: theme
    )
  }
}
