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
    if ApplicationEnvironment.isRunningTests {
      // XCTest needs the application menu, but not the app's startup services.
      AppCustomization.createFiles()
      runApplication()
      return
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

    runApplication()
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
  static func runApplication() {
    guard let strings = AppStrings.current, strings.hasLocalizedMenu else {
      _ = NSApplicationMain(CommandLine.argc, CommandLine.unsafeArgv)
      return
    }

    guard let nib = NSNib(nibNamed: "Main", bundle: strings.bundle) else {
      Logger.log(.error, "Cannot load localized menu, using the main storyboard")
      _ = NSApplicationMain(CommandLine.argc, CommandLine.unsafeArgv)
      return
    }

    // The menu nib creates the document controller. Calling NSApplicationMain afterward
    // would load the same scene from the storyboard and create a second controller.
    let app = Self.shared
    var menuObjects: NSArray?
    guard nib.instantiate(withOwner: app, topLevelObjects: &menuObjects),
          app.delegate is AppDelegate, app.mainMenu != nil else {
      preconditionFailure("Unable to instantiate the main menu")
    }

    withExtendedLifetime(menuObjects) {
      app.run()
    }
  }

  func sanitizePasteboard() {
    let textContent = currentEditor?.document?.stringValue
    let lineEndings = AppPreferences.General.defaultLineEndings.characters
    NSPasteboard.general.sanitize(lineBreak: textContent?.getLineBreak(defaultValue: lineEndings))
  }
}
