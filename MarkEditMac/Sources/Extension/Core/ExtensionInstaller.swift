//
//  ExtensionInstaller.swift
//  MarkEditMac
//
//  Created by cyan on 7/11/26.
//

import AppKit
import ExtensionCore
import MarkEditKit

/// Handles `markedit://install-extension` deep links.
///
/// `?id=` only reveals the entry in the Extensions window, leaving the install to the user.
/// `?url=` is an unreviewed manual install, confirmed with an alert, pinning the sha256 and
/// offering a relaunch so the newly installed script is injected. Never a silent install.
@MainActor
enum ExtensionInstaller {
  static func install(queryDict: [String: String]?) {
    if let id = queryDict?["id"], !id.isEmpty {
      Task {
        await revealInRegistry(id: id)
      }
    } else if let string = queryDict?["url"], let url = URL(string: string) {
      installFromURL(url)
    } else {
      Logger.log(.error, "Invalid install-extension deep link")
    }
  }

  static func requiresRelaunch(
    for installed: ExtensionConfig.Installed,
    replacing previous: ExtensionConfig.Installed?
  ) -> Bool {
    let replacesCustomization = previous?.fileType == .stylesheet
      && previous?.isCssTheme == false && previous?.enabled != false

    return !installed.isCssTheme
      || installed.legacyScript != nil
      || previous?.fileType == .script
      || replacesCustomization
  }
}

// MARK: - Private

private extension ExtensionInstaller {
  /// Locates the entry in the Extensions window, where its full details back the decision.
  static func revealInRegistry(id: String) async {
    guard await resolveEntry(id: id) != nil else {
      presentError(message: Localized.Extension.notFoundFormat.formatted(id))
      return
    }

    ExtensionsWindowController.shared.present(revealing: id)
  }

  static func installFromURL(_ url: URL) {
    let confirmed = confirm(
      name: url.deletingPathExtension().lastPathComponent,
      source: url.absoluteString
    )

    guard confirmed else {
      return
    }

    Task {
      await completeInstall {
        try await ExtensionDownloader.install(url: url)
      }
    }
  }

  /// Looks up the id in the cached index, forcing a fresh fetch before giving up.
  static func resolveEntry(id: String) async -> ExtensionEntry? {
    if let entry = (ExtensionRegistry.cachedIndex?.extensions.first { $0.id == id }) {
      return entry
    }

    return await ExtensionRegistry.refresh(force: true)?.extensions.first { $0.id == id }
  }

  /// Runs the download, persists the resulting record, and presents the outcome.
  static func completeInstall(_ download: () async throws -> ExtensionConfig.Installed) async {
    do {
      let installed = try await download()
      let previous = ExtensionConfig.installed.first { $0.id == installed.id }

      guard ExtensionConfig.upsertInstalled(installed) else {
        throw ExtensionDownloader.Failure.writeFailed
      }

      AppTheme.selectInstalledCssTheme(installed)

      ExtensionUpdater.requestMenuUpdate()
      presentInstalled(
        id: installed.id,
        requiresRelaunch: requiresRelaunch(for: installed, replacing: previous)
      )
    } catch {
      Logger.log(.error, "Failed to install extension: \(error)")
      presentError(message: Localized.Extension.failureMessage(for: error))
    }
  }

  static func confirm(name: String, source: String) -> Bool {
    let prompt = Localized.InstallFromURL.self
    let lines = [
      String(format: prompt.urlFormat, "[\(source.truncatedForDisplay())](<\(source)>)"),
      prompt.unreviewedWarning,
    ]

    let alert = NSAlert()
    alert.messageText = String(format: prompt.confirmTitleFormat, name)
    alert.markdownBody = lines.joined(separator: "\n\n")
    alert.addButton(withTitle: prompt.installButton)
    alert.addButton(withTitle: prompt.cancel)

    let response = alert.runModal() == .alertFirstButtonReturn
    return response
  }

  static func presentInstalled(id: String, requiresRelaunch: Bool) {
    let alert = NSAlert()
    alert.messageText = Localized.Extension.installedTitle

    guard requiresRelaunch else {
      alert.informativeText = id
      alert.runModal()
      return
    }

    alert.informativeText = Localized.Extension.installedMessageFormat.formatted(id)
    alert.addButton(withTitle: Localized.Extension.relaunchButton)
    alert.addButton(withTitle: Localized.Extension.laterButton)

    if alert.runModal() == .alertFirstButtonReturn {
      NSApp.relaunchSafely()
    }
  }

  static func presentError(message: String) {
    let alert = NSAlert()
    alert.messageText = Localized.Extension.failedTitle
    alert.informativeText = message
    alert.runModal()
  }
}

// MARK: - Localizable

extension Localized {
  enum Extension {
    static let installButton = String(localized: "Install", bundle: .appStrings, comment: "Button title to confirm installing an extension")
    static let relaunchButton = String(localized: "Relaunch", bundle: .appStrings, comment: "Button title to relaunch the app after installing an extension")
    static let laterButton = String(localized: "Later", bundle: .appStrings, comment: "Button title to postpone relaunching after installing an extension")
    static let installedTitle = String(localized: "Extension Installed", bundle: .appStrings, comment: "Title for the extension installed confirmation")
    static let installedMessageFormat = LocalizedStringResource("Relaunch MarkEdit to start using “%@”.", comment: "Message (format) shown after an extension is installed")
    static let notFoundFormat = LocalizedStringResource("Couldn’t find the extension “%@” in the registry.", comment: "Error when a deep-link id does not resolve in the registry")
    static let failedTitle = String(localized: "Failed to install the extension.", bundle: .appStrings, comment: "Title for a failed extension installation")
    static let errorTitle = String(localized: "Extension Error", bundle: .appStrings, comment: "Title for a failed extension manager action, including uninstalling")
    static let failedMessage = String(localized: "The extension couldn’t be downloaded or verified.", bundle: .appStrings, comment: "Message for a failed extension installation")
    static let incompatibleFormat = LocalizedStringResource("This extension requires MarkEdit %@ or later.", comment: "Error (format) when an extension needs a newer app version")
    static let updatesAvailableTitle = String(localized: "Extension Updates Available", bundle: .appStrings, comment: "Title for the extension updates prompt")
    static let updateButton = String(localized: "Update", bundle: .appStrings, comment: "Button title to install extension updates")
    static let updatedTitle = String(localized: "Extensions Updated", bundle: .appStrings, comment: "Title shown after extensions are updated")
    static let updatedMessage = String(localized: "Relaunch MarkEdit to use the updated extensions.", bundle: .appStrings, comment: "Message shown after extensions are updated")
    static let writeFailedMessage = String(localized: "The extension files or configuration couldn’t be saved.", bundle: .appStrings, comment: "Error when saving an extension or its configuration fails")

    // MARK: - Extensions UI

    static let windowTitle = String(localized: "Extensions", bundle: .appStrings, comment: "Title of the extension manager window")
    static let discover = String(localized: "Discover", bundle: .appStrings, comment: "Extension manager mode: browse the registry")
    static let installed = String(localized: "Installed", bundle: .appStrings, comment: "Extension manager mode: installed extensions")
    static let updates = String(localized: "Updates", bundle: .appStrings, comment: "Extension manager mode: installed extensions filtered to those with available updates")
    static let categories = String(localized: "Categories", bundle: .appStrings, comment: "Sidebar heading for extension browse groups")
    static let themes = String(localized: "Themes", bundle: .appStrings, comment: "Theme section of the extension manager")
    static let editing = String(localized: "Editing", bundle: .appStrings, comment: "Extension group for text editing")
    static let writingAndReview = String(localized: "Writing & Review", bundle: .appStrings, comment: "Extension group for writing and reviewing")
    static let navigation = String(localized: "Navigation", bundle: .appStrings, comment: "Extension group for navigation")
    static let displayAndPreview = String(localized: "Display & Preview", bundle: .appStrings, comment: "Extension group for display and preview")
    static let exportAndPublishing = String(localized: "Export & Publishing", bundle: .appStrings, comment: "Extension group for exporting and publishing")
    static let utilities = String(localized: "Utilities", bundle: .appStrings, comment: "Extension group for other tools")
    static let enabled = String(localized: "Enabled", bundle: .appStrings, comment: "Toggle title for enabling an installed extension")
    static let enabledTooltip = String(localized: "Turn off to keep the extension installed but inactive", bundle: .appStrings, comment: "Tooltip explaining the enable switch")
    static let uninstall = String(localized: "Uninstall", bundle: .appStrings, comment: "Button title to uninstall an extension")
    static let copyRegistryLink = String(localized: "Copy Registry Link", bundle: .appStrings, comment: "Menu item to copy an extension's public registry page link")
    static let copyInstallLink = String(localized: "Copy Install Link", bundle: .appStrings, comment: "Menu item to copy an extension's MarkEdit install deep link")
    static let reveal = String(localized: "Reveal", bundle: .appStrings, comment: "Button title to reveal an installed extension file in Finder")
    static let settingsButton = String(localized: "Settings…", bundle: .appStrings, comment: "Button to open Editor settings from an installed CSS theme")
    static let official = String(localized: "Official", bundle: .appStrings, comment: "Badge shown for extensions authored by the MarkEdit-app organization")
    static let featured = String(localized: "Featured", bundle: .appStrings, comment: "Badge shown for featured extensions recommended by MarkEdit")
    static let local = String(localized: "Local", bundle: .appStrings, comment: "Label for a local extension that isn't tracked by the registry")
    static let uninstallConfirmFormat = LocalizedStringResource("Uninstall “%@”?", comment: "Title (format) to confirm uninstalling an extension")
    static let uninstallConfirmMessage = String(localized: "This removes the installed file.", bundle: .appStrings, comment: "Message shown when confirming an extension uninstall")
    static let updateToFormat = LocalizedStringResource("Update to %@", comment: "Button title (format) to update an extension to a version")
    static let whatsNew = String(localized: "What’s New", bundle: .appStrings, comment: "Button revealing an extension's latest release notes in a popover")
    static let viewRelease = String(localized: "View Release Page", bundle: .appStrings, comment: "Button in the release notes popover to open the release page")
    static let homepage = String(localized: "Homepage", bundle: .appStrings, comment: "Link to an extension's homepage")
    static let actions = String(localized: "Actions", bundle: .appStrings, comment: "Toolbar menu of extension manager actions")
    static let installFromURL = String(localized: "Install from URL…", bundle: .appStrings, comment: "Menu item to install an extension from a URL")
    static let openScriptsFolder = String(localized: "Open Scripts Folder", bundle: .appStrings, comment: "Menu item to reveal the extensions scripts folder")
    static let updateBehavior = String(localized: "Update Behavior", bundle: .appStrings, comment: "Submenu title for how the app handles extension updates, from never checking to fully automatic")
    static let behaviorNever = String(localized: "Never Check", bundle: .appStrings, comment: "Update behavior: never reach the registry in the background")
    static let behaviorQuiet = String(localized: "Show Available Updates", bundle: .appStrings, comment: "Update behavior: only surface updates in the Extensions window")
    static let behaviorNotify = String(localized: "Ask Before Updating", bundle: .appStrings, comment: "Update behavior: prompt before updating")
    static let behaviorAutomatic = String(localized: "Update Automatically", bundle: .appStrings, comment: "Update behavior: update automatically")
    static let refresh = String(localized: "Refresh", bundle: .appStrings, comment: "Menu item to refetch the extension registry")
    static let refreshing = String(localized: "Refreshing…", bundle: .appStrings, comment: "State shown while the extension list is being refreshed")
    static let updateAll = String(localized: "Update All", bundle: .appStrings, comment: "Menu item to update all extensions with available updates")
    static let updating = String(localized: "Updating…", bundle: .appStrings, comment: "State shown while extensions are being updated")
    static let officialWebsite = String(localized: "Official Website", bundle: .appStrings, comment: "Menu item to open the extensions official website")
    static let submitExtension = String(localized: "Submit an Extension…", bundle: .appStrings, comment: "Menu item to open the extension contributing guide")
    static let relaunchNotice = String(localized: "Relaunch to apply your changes.", bundle: .appStrings, comment: "Notice shown when extension changes need a relaunch")
    static let retry = String(localized: "Retry", bundle: .appStrings, comment: "Button to retry reaching the extension registry")
    static let registryUnreachable = String(localized: "Couldn’t reach the extension registry.", bundle: .appStrings, comment: "Error shown when the registry can't be loaded")
    static let emptyCatalog = String(localized: "No extensions found.", bundle: .appStrings, comment: "Empty state for a catalog or search result list")
    static let emptyDiscover = String(localized: "No recent releases.", bundle: .appStrings, comment: "Empty Discover list when there have been no recent registry releases")
    static let emptyInstalled = String(localized: "No extensions installed.", bundle: .appStrings, comment: "Empty state for installed extensions")
    static let emptyUpdates = String(localized: "No updates available.", bundle: .appStrings, comment: "Empty state when the installed list is filtered to updates only")
  }
}

extension Localized.Extension {
  /// User-facing message for an install/update failure.
  static func failureMessage(for error: Error) -> String {
    if case ExtensionDownloader.Failure.incompatible(let minAppVersion) = error {
      return incompatibleFormat.formatted(minAppVersion)
    }

    if error as? ExtensionDownloader.Failure == .writeFailed {
      return writeFailedMessage
    }

    if let error = error as? CocoaError {
      return error.localizedDescription
    }

    return failedMessage
  }
}
