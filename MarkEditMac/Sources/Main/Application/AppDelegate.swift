//
//  AppDelegate.swift
//  MarkEditMac
//
//  Created by cyan on 12/12/22.

import AppKit
import AppKitExtensions
import ExtensionCore
import SettingsUI
import QuickSearchUI
import MarkEditCore
import MarkEditKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
  @IBOutlet weak var mainAppMenuItem: NSMenuItem?
  @IBOutlet weak var languagePackItem: NSMenuItem?

  @IBOutlet weak var mainFileMenu: NSMenu?
  @IBOutlet weak var mainEditMenu: NSMenu?
  @IBOutlet weak var mainExtensionsMenu: NSMenu?
  @IBOutlet weak var mainWindowMenu: NSMenu?

  @IBOutlet weak var copyPandocCommandMenu: NSMenu?
  @IBOutlet weak var openFileInMenu: NSMenu?
  @IBOutlet weak var openRecentMenu: NSMenu?
  @IBOutlet weak var reopenFileMenu: NSMenu?
  @IBOutlet weak var bookmarksMenu: NSMenu?
  @IBOutlet weak var lineEndingsMenu: NSMenu?
  @IBOutlet weak var editCommandsMenu: NSMenu?
  @IBOutlet weak var editTableOfContentsMenu: NSMenu?
  @IBOutlet weak var editFontMenu: NSMenu?
  @IBOutlet weak var editFindMenu: NSMenu?
  @IBOutlet weak var textFormatMenu: NSMenu?
  @IBOutlet weak var formatHeadersMenu: NSMenu?

  @IBOutlet weak var lineEndingsLFItem: NSMenuItem?
  @IBOutlet weak var lineEndingsCRLFItem: NSMenuItem?
  @IBOutlet weak var lineEndingsCRItem: NSMenuItem?
  @IBOutlet weak var fileNewTabItem: NSMenuItem?
  @IBOutlet weak var fileReopenClosedTabItem: NSMenuItem?
  @IBOutlet weak var editUndoItem: NSMenuItem?
  @IBOutlet weak var editRedoItem: NSMenuItem?
  @IBOutlet weak var editPasteItem: NSMenuItem?
  @IBOutlet weak var editGotoLineItem: NSMenuItem?
  @IBOutlet weak var editReadOnlyItem: NSMenuItem?
  @IBOutlet weak var editStatisticsItem: NSMenuItem?
  @IBOutlet weak var editTypewriterItem: NSMenuItem?
  @IBOutlet weak var formatBulletItem: NSMenuItem?
  @IBOutlet weak var formatNumberingItem: NSMenuItem?
  @IBOutlet weak var formatTodoItem: NSMenuItem?
  @IBOutlet weak var formatCodeItem: NSMenuItem?
  @IBOutlet weak var formatCodeBlockItem: NSMenuItem?
  @IBOutlet weak var formatMathItem: NSMenuItem?
  @IBOutlet weak var formatMathBlockItem: NSMenuItem?
  @IBOutlet weak var windowFloatingItem: NSMenuItem?

  @IBOutlet weak var mainUpdateItem: NSMenuItem?
  @IBOutlet weak var presentUpdateItem: NSMenuItem?
  @IBOutlet weak var restartUpdateItem: NSMenuItem?
  @IBOutlet weak var postponeUpdateItem: NSMenuItem?
  @IBOutlet weak var ignoreUpdateItem: NSMenuItem?

  lazy var bookmarkStore = BookmarkStore.shared
  private var appearanceObservation: NSKeyValueObservation?
  private var settingsWindowController: NSWindowController?

  var quickSearchController: QuickSearchController?
  weak var quickSearchSourceWindow: NSWindow?

  func applicationWillFinishLaunching(_ notification: Notification) {
    guard !ApplicationEnvironment.isRunningTests else {
      return
    }

    NSApp.appearance = AppPreferences.General.appearance.resolved()
  }

  func applicationDidFinishLaunching(_ notification: Notification) {
    guard !ApplicationEnvironment.isRunningTests else {
      return
    }

    AppDesign.migrateMainMenuIcons(delegate: self)
    NSApp.registerServicesMenuSendTypes([.fileURL], returnTypes: [])

    appearanceObservation = NSApp.observe(\.effectiveAppearance) { _, _ in
      Task { @MainActor in
        AppTheme.current.updateAppearance()
        NSApp.appDelegate?.updateQuickSearchAppearance()
      }
    }

    NotificationCenter.default.addObserver(
      self,
      selector: #selector(windowDidBecomeKey(_:)),
      name: NSWindow.didBecomeKeyNotification,
      object: nil
    )

    NotificationCenter.default.addObserver(
      self,
      selector: #selector(windowDidResignKey(_:)),
      name: NSWindow.didResignKeyNotification,
      object: nil
    )

    NotificationCenter.default.addObserver(
      self,
      selector: #selector(extensionsMenuNeedsUpdate(_:)),
      name: .extensionsMenuNeedsUpdate,
      object: nil
    )

    // App level setting for "Ask to keep changes when closing documents"
    if let closeAlwaysConfirmsChanges = AppRuntimeConfig.closeAlwaysConfirmsChanges {
      UserDefaults.standard.set(closeAlwaysConfirmsChanges, forKey: NSCloseAlwaysConfirmsChanges)
    } else {
      UserDefaults.standard.removeObject(forKey: NSCloseAlwaysConfirmsChanges)
    }

    // Register global hot key to activate the document window, if provided
    if let hotKey = AppRuntimeConfig.mainWindowHotKey {
      AppHotKeys.register(keyEquivalent: hotKey.key, modifiers: hotKey.modifiers) {
        self.toggleDocumentWindowVisibility()
      }
    }

    DispatchQueue.global(qos: .utility).async {
      EditorIndexHtml.copyToSharedContainer()
    }

    DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
      self.presentUpdateItem?.title = Localized.Updater.viewReleaseDetails
      self.postponeUpdateItem?.title = Localized.Updater.remindMeLater
      self.ignoreUpdateItem?.title = Localized.Updater.skipThisVersion
      AppUpdater.presentStagedUpdateNotes()

      Task {
        await AppUpdater.discardStagedUpdate()
        await AppUpdater.checkForUpdates(explicitly: false)
      }

      Task {
        await ExtensionUpdater.checkForUpdates()
      }

      DispatchQueue.global(qos: .utility).async {
        guard !AppRuntimeConfig.disableDebugFiles else {
          return
        }

        let defaults = UserDefaults.standard.dictionaryRepresentation()
        let plist = defaults.merging(AppRuntimeConfig.jsonObject) { _, rhs in rhs }
        let fileData = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try? fileData?.write(to: AppCustomization.debugDirectory.fileURL.appending(path: "user-settings.xml"))
      }
    }

    // Periodic maintenance: runs weekly for users who keep the app running
    Timer.scheduledTimer(withTimeInterval: 7 * 24 * 60 * 60, repeats: true) { _ in
      Task {
        await AppUpdater.checkForUpdates(explicitly: false)
      }

      Task {
        await EditorSelectionHistory.purgeStaleEntries()
      }
    }

    // Wake daily so background catalog refresh and update prompts can run while the app stays open.
    Timer.scheduledTimer(withTimeInterval: 24 * 60 * 60, repeats: true) { _ in
      Task {
        await ExtensionUpdater.checkForUpdates()
      }
    }

    // Install uncaught exception handler
    AppExceptionCatcher.install()

    if AppCustomization.isSafeMode {
      mainAppMenuItem?.title = Localized.General.safeModeAppName
    }

    // Let the launch callback return before running deferred AppKit setup
    DispatchQueue.main.async {
      AppDeferredTasks.markReady(stage: .appFinishedLaunching)

      if NSApp.keyWindow != nil {
        AppDeferredTasks.markReady(stage: .firstWindowBecameKey)
      }
    }
  }

  func applicationShouldTerminate(_ application: NSApplication) -> NSApplication.TerminateReply {
    guard !ApplicationEnvironment.isRunningTests else {
      return .terminateNow
    }

    if AppRuntimeConfig.autoSaveWhenIdle && NSDocumentController.shared.hasOutdatedDocuments {
      // Terminate after all outdated documents are saved
      Task {
        await NSDocumentController.shared.saveOutdatedDocuments()
        application.reply(toApplicationShouldTerminate: true)
      }

      return .terminateLater
    }

    return .terminateNow
  }

  func applicationWillTerminate(_ notification: Notification) {
    AppStrings.current?.removeTemporaryBundle()
    guard !ApplicationEnvironment.isRunningTests else {
      return
    }

    AppRelauncher.commit()
    AppUpdater.commitStagedUpdate()
    EditorSelectionHistory.purgeStaleEntries()
  }

  func shouldOpenOrCreateDocument() -> Bool {
    guard !ApplicationEnvironment.isRunningTests else {
      return false
    }

    if let settingsWindow = settingsWindowController?.window {
      // We don't open or create documents when the settings pane is the key and visible
      return !(settingsWindow.isKeyWindow && settingsWindow.isVisible)
    }

    return true
  }
}

// MARK: - URL Handling

extension AppDelegate {
  func application(_ application: NSApplication, open urls: [URL]) {
    guard !ApplicationEnvironment.isRunningTests else {
      return
    }

    for url in urls {
      if LanguagePackInstaller.handles(url) {
        LanguagePackInstaller.open(url)
        continue
      }

      // https://github.com/MarkEdit-app/MarkEdit/wiki/Manual#using-url-schemes
      let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
      switch components?.host {
      case "new-file":
        // markedit://new-file?filename=Untitled&initial-content=Hello
        createNewFile(queryDict: components?.queryDict)
      case "open":
        // markedit://open or markedit://open?path=Untitled.md
        openFile(queryDict: components?.queryDict)
      case "install-extension":
        // markedit://install-extension?id=markedit-preview or ?url=https://...
        ExtensionInstaller.install(queryDict: components?.queryDict)
      default:
        break
      }
    }
  }
}

// MARK: - Settings

extension AppDelegate {
  @IBAction func showPreferences(_ sender: Any?) {
    if settingsWindowController == nil {
      settingsWindowController = SettingsRootViewController.withTabs([
        .editor,
        .assistant,
        .general,
        .window,
      ])

      // The window size relies on the SwiftUI content view size, it takes time
      DispatchQueue.main.async {
        self.settingsWindowController?.showWindow(self)
      }
    } else {
      settingsWindowController?.showWindow(self)
    }
  }

  func showThemeSettings() {
    showPreferences(nil)
    guard let controller = settingsWindowController?.window?.contentViewController as? SettingsRootViewController else {
      return Logger.assertFail("Missing Settings view controller")
    }

    controller.selectedTabViewItemIndex = 0
  }
}

// MARK: - Private

private extension AppDelegate {
  @objc func windowDidBecomeKey(_ notification: Notification) {
    guard notification.object is NSWindow else {
      return
    }

    AppDeferredTasks.markReady(stage: .firstWindowBecameKey)
  }

  @objc func windowDidResignKey(_ notification: Notification) {
    // [AppKit quirk] Leaving NSOpenPanel up across app switches causes a visible
    // flash the next time the panel is shown (e.g. via Dock > Recent Documents).
    // TextEdit has the same glitch. Closing it on deactivation avoids the flicker.
    //
    // Delay because there's no keyWindow during window transitions.
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
      // Skip transient resign-key events where the app stays active,
      // such as the Dock icon's right-click menu.
      guard !NSApp.isActive else {
        return
      }

      if (NSApp.windows.allSatisfy { !$0.isKeyWindow }) {
        NSApp.closeOpenPanels()
      }
    }
  }

  @objc func extensionsMenuNeedsUpdate(_ notification: Notification) {
    updateExtensionsMenu()
  }

  @IBAction func openSettingsJSON(_ sender: Any?) {
    NSWorkspace.shared.open(AppCustomization.settings.fileURL)
  }

  func updateExtensionsMenu() {
    guard let menu = mainExtensionsMenu else {
      return Logger.assertFail("Failed to get mainExtensionsMenu")
    }

    let badgeText = "↑  "
    let originalText = menu.title.replacingOccurrences(of: badgeText, with: "")
    let showsBadge = ExtensionRegistry.hasCachedUpdates || !AppPreferences.Extensions.windowHasBeenOpened
    menu.title = "\(showsBadge ? badgeText : "")\(originalText)"
  }
}
