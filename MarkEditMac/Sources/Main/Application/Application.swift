//
//  Application.swift
//  MarkEditMac
//
//  Created by cyan on 4/24/24.
//

import AppKit
import ExtensionCore
import MarkEditKit

@main
final class Application: NSApplication {
  static func main() {
    AppStrings.prepareLaunchLanguage()
    let delegate = prepareForLaunch()
    defer {
      extendLifetime(delegate)
    }

    if let menuObjects = loadLocalizedMenu() {
      // The menu nib already created the document controller,
      // don't load the storyboard again.
      defer {
        extendLifetime(menuObjects)
      }

      Self.shared.run()
    } else {
      _ = NSApplicationMain(CommandLine.argc, CommandLine.unsafeArgv)
    }
  }

  override func sendAction(_ action: Selector, to target: Any?, from sender: Any?) -> Bool {
    if action == #selector(NSText.paste(_:)) {
      sanitizePasteboard()
    }

    let handled = super.sendAction(action, to: target, from: sender)
    if handled && action == sel_getUid("toggleAutomaticQuoteSubstitution:") {
      AppPreferences.Editor.smartQuotesOptionToggled()
    }

    return handled
  }

  override func terminate(_ sender: Any?) {
    WorkspaceDocument.withTerminationReview {
      super.terminate(sender)
    }
  }
}

enum ApplicationEnvironment {
  static let isRunningTests = NSClassFromString("XCTestCase") != nil
  static let testIdentifier = "app.markedit.tests.\(UUID().uuidString)"

  static var preferences: UserDefaults {
    guard isRunningTests else {
      return .standard
    }

    guard let preferences = UserDefaults(suiteName: testIdentifier) else {
      preconditionFailure("Unable to create isolated test preferences")
    }

    return preferences
  }

  static let documentsDirectory: URL = {
    guard isRunningTests else {
      return .documentsDirectory
    }

    let directory = FileManager.default.temporaryDirectory.appending(
      path: testIdentifier,
      directoryHint: .isDirectory
    )

    do {
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    } catch {
      preconditionFailure("Unable to create isolated test directory: \(error)")
    }

    return directory
  }()
}

// MARK: - Private

private extension Application {
  static func prepareForLaunch() -> AppDelegate? {
    if ApplicationEnvironment.isRunningTests {
      AppCustomization.createFiles()
      return nil
    }

    // Apple introduced "floating sidebar" in macOS 26 and deprecated that in macOS 27,
    // disable manually to keep the experience consistent.
    if #unavailable(macOS 27.0) {
      UserDefaults.standard.set(
        false,
        forKey: "NSSplitViewItemSidebarDefaultsToFloatingAppearance"
      )
    }

    NSObject.swizzleAccessibilityBundlesOnce
    NSApplication.swizzleCustomizeMainMenuOnce
    NSDocumentController.swizzleInstallOpenRecentMenusOnce
    NSMenu.swizzleIsUpdatedExcludingContentTypesOnce
    NSSpellChecker.swizzleInlineCompletionEnabledOnce
    NSSpellChecker.swizzleShowCompletionForCandidateOnce
    NSSpellChecker.swizzleCorrectionIndicatorOnce
    UserDefaults.overwriteTextCheckerOnce()

    let delegate = AppDelegate()
    delegate.startAccessingBookmarks()
    AppCustomization.createFiles()

    let pendingThemeIDs = Set(
      ExtensionConfig.installed.filter { $0.legacyScript != nil }.map(\.id)
    )

    // Scanning the scripts folder is slow, overlap it with AppKit initialization
    let reconciled = DispatchGroup()
    reconciled.enter()

    DispatchQueue.global(qos: .userInitiated).async {
      ExtensionConfig.reconcileInstalled(retiringLegacyScripts: true)
      reconciled.leave()
    }

    let application = Self.shared
    application.delegate = delegate

    reconciled.wait()
    if !pendingThemeIDs.isEmpty {
      AppTheme.selectMigratedCssThemes(pendingIDs: pendingThemeIDs)
    }

    return delegate
  }

  static func loadLocalizedMenu() -> NSArray? {
    guard let strings = AppStrings.current, strings.hasLocalizedMenu else {
      return nil
    }

    guard let nib = NSNib(nibNamed: "Main", bundle: strings.bundle) else {
      Logger.log(.error, "Cannot load localized menu, using the main storyboard")
      return nil
    }

    let app = Self.shared
    var menuObjects: NSArray?
    guard nib.instantiate(withOwner: app, topLevelObjects: &menuObjects),
          let menuObjects, app.delegate is AppDelegate, app.mainMenu != nil else {
      preconditionFailure("Unable to instantiate the main menu")
    }

    return menuObjects
  }

  func sanitizePasteboard() {
    let textContent = currentEditor?.document?.stringValue
    let lineEndings = AppPreferences.General.defaultLineEndings.characters
    NSPasteboard.general.sanitize(lineBreak: textContent?.getLineBreak(defaultValue: lineEndings))
  }
}
