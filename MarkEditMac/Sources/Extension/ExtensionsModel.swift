//
//  ExtensionsModel.swift
//  MarkEditMac
//
//  Created by cyan on 7/13/26.
//

import AppKit
import ExtensionCore
import MarkEditKit
import Observation

/// Presents the Extensions window's confirmation and failure alerts, owned by the view layer.
@MainActor
protocol ExtensionsPresenting: AnyObject {
  /// Confirms a destructive uninstall.
  func confirmUninstall(name: String) async -> Bool
  /// Reports an extension management failure.
  func reportFailure(_ error: Error) async
}

/// Backing state for the Extensions window.
///
/// The filesystem (via `ExtensionConfig`) and the registry (via `ExtensionRegistry`) are the
/// source of truth; this model flattens both into view-ready `Item` values for its modes.
@MainActor
@Observable
final class ExtensionsModel {
  enum Mode: Hashable {
    case discover
    case featured
    case extensions
    case group(ExtensionEntry.Group)
    case themes
    case installed
    case updates

    /// Both installed and updates are backed by the local extensions list, not the Discover registry.
    var isLocalList: Bool {
      self == .installed || self == .updates
    }

    var title: String {
      switch self {
      case .discover: return Localized.Extension.discover
      case .featured: return Localized.Extension.featured
      case .extensions: return Localized.Extension.windowTitle
      case .group(.editing): return Localized.Extension.editing
      case .group(.writing): return Localized.Extension.writingAndReview
      case .group(.navigation): return Localized.Extension.navigation
      case .group(.display): return Localized.Extension.displayAndPreview
      case .group(.export): return Localized.Extension.exportAndPublishing
      case .group(.utility): return Localized.Extension.utilities
      case .themes: return Localized.Extension.themes
      case .installed: return Localized.Extension.installed
      case .updates: return Localized.Extension.updates
      }
    }

    var icon: String {
      switch self {
      case .discover: return Icons.sparkles
      case .featured: return Icons.laurelLeadingLaurelTrailing
      case .extensions: return Icons.puzzlepieceExtension
      case .group(.editing): return Icons.characterCursorIbeam
      case .group(.writing): return Icons.textBookClosed
      case .group(.navigation): return Icons.signpostRight
      case .group(.display): return Icons.eye
      case .group(.export): return Icons.squareAndArrowUp
      case .group(.utility): return Icons.wrenchAndScrewdriver
      case .themes: return Icons.paintpalette
      case .installed: return Icons.shippingbox
      case .updates: return Icons.arrowDownCircle
      }
    }

    var emptyMessage: String {
      switch self {
      case .discover: return Localized.Extension.emptyDiscover
      case .extensions, .featured, .group, .themes: return Localized.Extension.emptyCatalog
      case .installed: return Localized.Extension.emptyInstalled
      case .updates: return Localized.Extension.emptyUpdates
      }
    }
  }

  enum Phase: Equatable {
    case idle
    case loading
    case ready
    case failed
  }

  /// A flattened, view-ready extension for any mode.
  struct Item: Identifiable, Equatable {
    let id: String
    let name: String
    let author: String
    let details: String
    let homepage: URL?
    let version: String?
    let isEnabled: Bool
    let isInstalled: Bool
    let updateVersion: String?

    /// The app version needed, set only when this app is too old for the update.
    let unmetAppVersion: String?

    // Backing values used to perform actions
    let installed: ExtensionConfig.Installed?
    let entry: ExtensionEntry?

    /// Unregistered files have no inferred category.
    var category: ExtensionEntry.Category? {
      isCssTheme ? .theme : entry?.category
    }

    var icon: String {
      if isLocal {
        return Icons.wrenchAndScrewdriver
      }

      if category == .theme {
        return Icons.paintpalette
      }

      return entry?.validIcon ?? Icons.puzzlepieceExtension
    }

    /// Palette(s) driving the illustrated theme preview.
    var colorPatterns: [String]? {
      if let theme = installed?.theme {
        return theme.colorPatterns
      }

      return entry?.colorPatterns
    }

    /// Light/dark scheme for the theme preview.
    var colorScheme: ExtensionEntry.ColorScheme? {
      installed?.theme?.colorScheme ?? entry?.colorScheme
    }

    var isCssTheme: Bool {
      installed?.isCssTheme ?? (entry?.fileType == .stylesheet)
    }

    var canShowThemeSettings: Bool {
      isCssTheme && installed?.theme != nil && installed?.legacyScript == nil
    }

    /// Whether the author is the MarkEdit-app organization, shown as an official badge.
    var isOfficial: Bool {
      author.caseInsensitiveCompare("MarkEdit-app") == .orderedSame
    }

    /// Whether the registry marks this as a featured (recommended) entry.
    var isFeatured: Bool {
      entry?.featured ?? false
    }

    /// An installed extension with no tracked version.
    var isLocal: Bool {
      isInstalled && version == nil
    }

    /// A local file with no registry entry and no source url, only its file name is meaningful.
    var isUntracked: Bool {
      isLocal && entry == nil && installed?.url == nil && !isCssTheme
    }

    /// Row title, the registry name or the local file path for untracked files.
    var displayName: String {
      if isUntracked, let file = installed?.file, !file.isEmpty {
        let directory = installed?.fileType == .stylesheet ? "styles" : "scripts"
        return "Documents ‣ \(directory) ‣ \(file)"
      }

      return name
    }

    /// A browsable page for the latest release (release or tag page), when known.
    var latestReleaseURL: URL? {
      entry?.preferredRelease.pageURL
    }

    /// Release notes for the latest release.
    var updateNotes: String? {
      entry?.preferredRelease.notes
    }

    /// When the latest release was checked into the registry.
    var releaseDate: Date? {
      entry?.preferredRelease.date
    }

    /// The latest release url, only when it points to a GitHub release page.
    var releasePageURL: URL? {
      guard let url = latestReleaseURL, url.host() == "github.com", url.path().contains("/releases/tag/") else {
        return nil
      }

      return url
    }

    /// The latest release notes and date.
    var updateSummary: (notes: String, date: Date)? {
      guard let notes = updateNotes, !notes.isEmpty, let date = releaseDate else {
        return nil
      }

      return (notes, date)
    }

    /// Matches a search query against the item's metadata and individual registry keywords.
    func matches(query: String) -> Bool {
      let keywords = entry?.keywords?.components(separatedBy: ",") ?? []
      return ([name, author, id, details] + keywords).contains {
        $0.localizedCaseInsensitiveContains(query)
      }
    }
  }

  var mode: Mode = .discover
  var sidebarHasFocus = false
  var phase: Phase = .idle
  var hasLoadedIndex = false
  var pendingRelaunch = false
  var isBusy = false

  /// The view layer that presents alerts and owns the sheet and window.
  @ObservationIgnored weak var presenter: ExtensionsPresenting?

  /// The current search query; empty shows everything.
  var searchQuery = ""

  /// A whole-page progress message shown over the (emptied) list during Refresh or Update All.
  var loadingMessage: String?

  /// Determinate progress (completed, total) for a multi-extension "Update All"; nil shows an indeterminate spinner.
  var updateProgress: (completed: Int, total: Int)?

  /// The item currently running an install/update, used to show a per-item spinner.
  var busyItemID: String?

  /// The item to flash, typically after revealing it from a deep link.
  var highlightedItemID: String?

  private var catalogItems: [Item] = []
  private var discoverItems: [Item] = []
  private var featuredItems: [Item] = []
  private var installedItems: [Item] = []

  var sidebarSelection: Mode? {
    get {
      searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? mode : nil
    }
    set {
      guard let newValue else {
        return
      }

      mode = newValue
      searchQuery = ""
    }
  }

  var items: [Item] {
    let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    if !query.isEmpty {
      return catalogItems.filter {
        $0.matches(query: query)
      } + installedItems.filter {
        $0.entry == nil && $0.matches(query: query)
      }
    }

    return switch mode {
    case .discover: discoverItems
    case .featured: featuredItems
    case .extensions: catalogItems.filter { $0.category == .extension }
    case .group, .themes: catalogItems.filter { $0.browseMode == mode }
    case .installed: installedItems
    case .updates: installedItems.filter { $0.updateVersion != nil }
    }
  }

  /// Reordering applies only to the full installed list (the injection order), not filtered
  /// subsets like Updates or search, where a drag would persist a partial order.
  var canReorderItems: Bool {
    sidebarSelection == .installed
  }

  /// Number of installed extensions with a newer release available.
  var availableUpdateCount: Int {
    installedItems.count { $0.updateVersion != nil }
  }

  /// Updates this app version can actually install.
  var installableUpdateCount: Int {
    installedItems.count { $0.updateVersion != nil && $0.unmetAppVersion == nil }
  }

  /// The latest item for `id`, so a cell can read live state instead of a stale snapshot.
  func liveItem(id: String) -> Item? {
    if sidebarSelection?.isLocalList == true {
      return installedItems.first { $0.id == id }
    }

    return catalogItems.first {
      $0.id == id
    } ?? installedItems.first {
      $0.id == id
    }
  }

  func showsInstalledControls(for item: Item) -> Bool {
    sidebarSelection?.isLocalList == true || item.entry == nil
  }

  func browseMode(for id: String) -> Mode? {
    catalogItems.first { $0.id == id }?.browseMode
  }
}

private extension ExtensionsModel.Item {
  var browseMode: ExtensionsModel.Mode {
    entry?.category == .theme ? .themes : .group(entry?.group ?? .utility)
  }
}

// MARK: - Loading

extension ExtensionsModel {
  /// Builds both lists synchronously from the cache, so the first paint shows content.
  func primeFromCache() {
    rebuildItems(index: ExtensionRegistry.cachedIndex)
  }

  /// Reconciles installed extensions with disk, refreshes the registry index, and rebuilds both lists.
  func load(forceRefresh: Bool = false) async {
    phase = .loading

    let index = await ExtensionRegistry.refresh(force: forceRefresh)
    let previous = ExtensionConfig.installed
    ExtensionConfig.reconcileInstalled(registry: index)

    let installed = ExtensionConfig.installed
    for theme in installed where theme.isCssTheme {
      let requiresRelaunch = ExtensionInstaller.requiresRelaunch(
        for: theme,
        replacing: previous.first { $0.id == theme.id }
      )

      pendingRelaunch = pendingRelaunch || requiresRelaunch
    }

    rebuildItems(index: index, installed: installed)
    phase = index == nil ? .failed : .ready

    // A fresh index may surface or clear updates, let the menu-bar hint refresh
    ExtensionUpdater.requestMenuUpdate()
  }
}

// MARK: - Actions

extension ExtensionsModel {
  func setEnabled(_ enabled: Bool, for item: Item) {
    ExtensionConfig.setEnabled(enabled, forID: item.id)
    markChanged()
  }

  /// Persists a new injection order for the installed extensions.
  func reorderInstalled(orderedIDs: [String]) {
    ExtensionConfig.reorder(orderedIDs: orderedIDs)
    markChanged()
  }

  func uninstallExtension(_ item: Item) async {
    guard let installed = item.installed else {
      return
    }

    guard await presenter?.confirmUninstall(name: item.name) == true else {
      return
    }

    do {
      try ExtensionDownloader.uninstall(installed)
      AppTheme.deselectCssTheme(id: installed.id)
      markChanged(requiresRelaunch: !item.isCssTheme || installed.legacyScript != nil)
    } catch {
      // Saving the manifest can fail after all installed files have been removed
      if error as? ExtensionDownloader.Failure == .writeFailed {
        AppTheme.deselectCssTheme(id: installed.id)
        markChanged(requiresRelaunch: !item.isCssTheme || installed.legacyScript != nil)
      }

      Logger.log(.error, "Failed to uninstall extension \(installed.id): \(error)")
      await presenter?.reportFailure(error)
    }
  }

  func installExtension(_ item: Item) async {
    guard let entry = item.entry else {
      return
    }

    await runBusyAction(itemID: item.id) {
      let record = try await ExtensionDownloader.install(entry: entry)
      let previous = ExtensionConfig.installed.first { $0.id == record.id }
      let position = insertionPosition(for: entry.category)
      guard ExtensionConfig.upsertInstalled(
        record,
        afterID: position.afterID,
        beforeIDs: position.beforeIDs
      ) else {
        throw ExtensionDownloader.Failure.writeFailed
      }

      AppTheme.selectInstalledCssTheme(record)
      return ExtensionInstaller.requiresRelaunch(for: record, replacing: previous)
    }
  }

  func updateExtension(_ item: Item) async {
    guard let installed = item.installed, let entry = item.entry else {
      return
    }

    await runBusyAction(itemID: item.id) {
      let merged = try await ExtensionDownloader.downloadUpdate(for: installed, entry: entry)
      guard ExtensionConfig.upsertInstalled(merged) else {
        throw ExtensionDownloader.Failure.writeFailed
      }

      return ExtensionInstaller.requiresRelaunch(for: merged, replacing: installed)
    }
  }

  /// Updates every installed extension that has a newer release.
  func updateAllExtensions() async {
    let updatable = installedItems.compactMap { item -> (ExtensionConfig.Installed, ExtensionEntry)? in
      guard let installed = item.installed, let entry = item.entry,
            item.updateVersion != nil, item.unmetAppVersion == nil else {
        return nil
      }

      return (installed, entry)
    }

    guard !updatable.isEmpty else {
      return
    }

    // Show determinate progress when more than one extension is being updated
    let total = updatable.count
    let tracksProgress = total > 1

    // Continue past per-item failures so one bad extension doesn't abort the batch
    var failures: [Error] = []
    await runBusyAction {
      var requiresRelaunch = false

      // Set here (not before), so a re-entrant call doesn't flash a stale 0/total
      if tracksProgress {
        updateProgress = (0, total)
      }

      for (index, (installed, entry)) in updatable.enumerated() {
        do {
          let merged = try await ExtensionDownloader.downloadUpdate(for: installed, entry: entry)
          guard ExtensionConfig.upsertInstalled(merged) else {
            throw ExtensionDownloader.Failure.writeFailed
          }

          requiresRelaunch = requiresRelaunch || ExtensionInstaller.requiresRelaunch(
            for: merged,
            replacing: installed
          )
        } catch {
          Logger.log(.error, "Failed to update extension \(installed.id): \(error)")
          failures.append(error)
        }

        if tracksProgress {
          updateProgress = (index + 1, total)
          if total < 10 {
            try? await Task.sleep(for: Constants.progressStepDelay)
          }
        }
      }

      return requiresRelaunch
    }

    if let failure = failures.first {
      await presenter?.reportFailure(failure)
    }
  }

  func installExtension(from url: URL) async {
    await runBusyAction {
      let record = try await ExtensionDownloader.install(url: url)
      let previous = ExtensionConfig.installed.first { $0.id == record.id }

      guard ExtensionConfig.upsertInstalled(record) else {
        throw ExtensionDownloader.Failure.writeFailed
      }

      AppTheme.selectInstalledCssTheme(record)

      return ExtensionInstaller.requiresRelaunch(for: record, replacing: previous)
    }
  }

  func openScriptsFolder() {
    NSWorkspace.shared.open(AppCustomization.scriptsDirectory.fileURL)
  }

  /// Reveals the installed file in Finder.
  func revealInstalledFile(_ item: Item) {
    guard let fileURL = item.installed?.fileURL(in: ApplicationEnvironment.documentsDirectory) else {
      return openScriptsFolder()
    }

    NSWorkspace.shared.activateFileViewerSelecting([fileURL])
  }

  func relaunch() {
    NSApp.relaunchSafely()
  }
}

// MARK: - Item Lists

extension ExtensionsModel {
  /// Rebuilds the item lists from the registry and installed extensions.
  func rebuildItems(
    index: ExtensionIndex?,
    installed: [ExtensionConfig.Installed] = ExtensionConfig.installed
  ) {
    pendingRelaunch = pendingRelaunch || installed.contains {
      $0.legacyScript != nil
    }

    if index != nil {
      hasLoadedIndex = true
    }

    let entries = index?.extensions ?? []
    let entryByID = Dictionary(entries.map { ($0.id, $0) }) { lhs, _ in lhs }

    let updates = index.map { ExtensionRegistry.availableUpdates(index: $0, installed: installed) } ?? []
    let updateByID = Dictionary(updates.map { ($0.installed.id, $0) }) { lhs, _ in lhs }

    installedItems = installed.map { installed in
      let entry = entryByID[installed.id]
      return Item(
        id: installed.id,
        name: installed.theme?.name ?? entry?.name ?? installed.id,
        author: entry?.author ?? "",
        details: entry?.description ?? "",
        homepage: entry.flatMap { URL(string: $0.homepage) },
        version: installed.version,
        isEnabled: installed.enabled != false,
        isInstalled: true,
        updateVersion: updateByID[installed.id]?.entry.preferredRelease.version,
        unmetAppVersion: updateByID[installed.id]?.unmetAppVersion,
        installed: installed,
        entry: entry
      )
    }

    let installedByID = Dictionary(installed.map { ($0.id, $0) }) { lhs, _ in lhs }
    catalogItems = entries.sorted(by: ExtensionEntry.byName).map { entry in
      let installed = installedByID[entry.id]
      return Item(
        id: entry.id,
        name: entry.name,
        author: entry.author,
        details: entry.description,
        homepage: URL(string: entry.homepage),
        version: entry.preferredRelease.version,
        isEnabled: installed?.enabled != false,
        isInstalled: installed != nil,
        updateVersion: updateByID[entry.id]?.entry.preferredRelease.version,
        unmetAppVersion: updateByID[entry.id]?.unmetAppVersion,
        installed: installed,
        entry: entry
      )
    }

    let itemsByID = Dictionary(catalogItems.map { ($0.id, $0) }) { first, _ in first }
    discoverItems = ExtensionEntry.recentReleases(in: entries).compactMap { itemsByID[$0.id] }
    featuredItems = entries
      .filter { $0.featured == true }
      .sorted { lhs, rhs in
        if lhs.category != rhs.category {
          return lhs.category == .extension
        }

        let lhsDate = lhs.preferredRelease.date ?? lhs.addedDate ?? .distantPast
        let rhsDate = rhs.preferredRelease.date ?? rhs.addedDate ?? .distantPast
        return lhsDate == rhsDate ? ExtensionEntry.byName(lhs, rhs) : lhsDate > rhsDate
      }
      .compactMap { itemsByID[$0.id] }
  }
}

// MARK: - Private

private extension ExtensionEntry {
  var validIcon: String? {
    guard let icon, NSImage(systemSymbolName: icon, accessibilityDescription: nil) != nil else {
      return nil
    }

    return icon
  }
}

private extension ExtensionsModel {
  enum Constants {
    /// Minimum time the busy spinner stays visible so a fast action doesn't flash.
    static let minimumBusyDuration: TimeInterval = 1.2
    /// Brief settle so the swapped-in control renders before the spinner clears.
    static let busyRenderDelay: Duration = .milliseconds(50)
    /// Extra dwell after each "Update All" step so the count ticks up at a readable pace.
    static let progressStepDelay: Duration = .milliseconds(400)
  }

  /// Places a new item after its category, or before the next category when it is the first.
  func insertionPosition(for category: ExtensionEntry.Category) -> (afterID: String?, beforeIDs: Set<String>) {
    let afterID = installedItems.last {
      $0.category == category
    }?.id

    let beforeIDs = Set(installedItems.compactMap { item in
      let isBoundary = item.category == nil || (category == .extension && item.category == .theme)
      return isBoundary ? item.id : nil
    })

    return (afterID, beforeIDs)
  }

  /// The action returns whether a relaunch is needed.
  func runBusyAction(itemID: String? = nil, _ action: () async throws -> Bool) async {
    guard !isBusy else {
      return
    }

    isBusy = true
    busyItemID = itemID
    defer {
      isBusy = false
      busyItemID = nil
    }

    let started = Date()
    do {
      let requiresRelaunch = try await action()
      let remaining = Constants.minimumBusyDuration - Date().timeIntervalSince(started)
      if remaining > 0 {
        try? await Task.sleep(for: .seconds(remaining))
      }

      // Apply the change (e.g. Install -> Reveal) while the spinner still covers the button,
      // then let it render before clearing busy; doing both at once cancels the fade-in.
      markChanged(requiresRelaunch: requiresRelaunch)
      AppTheme.current.updateAppearance()
      try? await Task.sleep(for: Constants.busyRenderDelay)
    } catch is CancellationError {
      // Cancelled (e.g. the window closed mid-action); not a user-facing failure
    } catch {
      Logger.log(.error, "Extension action failed: \(error)")
      await presenter?.reportFailure(error)
    }
  }

  /// Rebuilds the list and keeps any outstanding relaunch requirement.
  func markChanged(requiresRelaunch: Bool = true) {
    pendingRelaunch = pendingRelaunch || requiresRelaunch
    rebuildItems(index: ExtensionRegistry.cachedIndex)
    ExtensionUpdater.requestMenuUpdate()
  }
}
