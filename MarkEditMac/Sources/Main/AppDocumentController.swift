//
//  AppDocumentController.swift
//  MarkEditMac
//
//  Created by cyan on 10/14/24.
//

import AppKit
import AppKitExtensions
import Carbon.HIToolbox
import MarkEditCore
import MarkEditKit
import QuickSearchUI

/**
 Subclass of `NSDocumentController` to allow customizations.

 NSDocumentController.shared will be an instance of `AppDocumentController` at runtime.
 */
final class AppDocumentController: NSDocumentController {
  static var suggestedTextEncoding: EditorTextEncoding?

  override func noteNewRecentDocumentURL(_ url: URL) {
    guard !ApplicationEnvironment.isRunningTests else {
      return
    }

    super.noteNewRecentDocumentURL(url)
  }

  override func beginOpenPanel(_ openPanel: NSOpenPanel, forTypes inTypes: [String]?) async -> Int {
    if let defaultDirectory = AppRuntimeConfig.defaultOpenDirectory {
      setOpenPanelDirectory(defaultDirectory)
    }

    if AppRuntimeConfig.disableOpenPanelOptions {
      openPanel.accessoryView = nil
    } else {
      openPanel.accessoryView = EditorSaveOptionsView.wrapper(for: .openPanel) { [weak openPanel] result in
        switch result {
        case .textEncoding(let value):
          Self.suggestedTextEncoding = value
        case .showHiddenFiles(let value):
          openPanel?.showsHiddenFiles = value
        default:
          Logger.assertFail("Invalid change: \(result)")
        }
      }
    }

    Self.suggestedTextEncoding = nil
    openPanel.showsHiddenFiles = AppPreferences.General.showHiddenFiles
    openPanel.message = AppPreferences.General.hasUsedQuickSearch ? "" : Localized.QuickSearch.openPanelHint
    openPanel.relayoutAccessoryView()

    let onBecomeActive = NotificationCenter.default.addObserver(
      forName: NSApplication.didBecomeActiveNotification,
      object: NSApp,
      queue: .main
    ) { [weak self] _ in
      Task { @MainActor in
        self?.appearanceDidChange(isAppActive: true)
      }
    }

    let onResignActive = NotificationCenter.default.addObserver(
      forName: NSApplication.didResignActiveNotification,
      object: NSApp,
      queue: .main
    ) { [weak self] _ in
      Task { @MainActor in
        self?.appearanceDidChange(isAppActive: false)
      }
    }

    let appearanceObservation = NSApp.observe(\.effectiveAppearance) { [weak self] _, _ in
      Task { @MainActor in
        self?.appearanceDidChange()
      }
    }

    defer {
      NotificationCenter.default.removeObserver(onBecomeActive)
      NotificationCenter.default.removeObserver(onResignActive)
      appearanceObservation.invalidate()
      UserDefaults.forcedColorScheme = .system
    }

    appearanceDidChange()
    let result = await QuickSearchController.interceptOpenPanelShortcut(
      in: openPanel,
      registerShortcut: { handler in
        // Use the fixed shortcut directly to avoid initializing the key-name lookup table at startup
        AppHotKeys.register(keyCode: UInt32(kVK_ANSI_O), modifiers: [.shift, .command], handler: handler)
      },
      present: {
        EditorPreloader.shared.scheduleWarmUp()
        return await super.beginOpenPanel(openPanel, forTypes: inTypes)
      }
    )

    if result.quickSearchRequested {
      // Let AppKit finish unwinding the cancelled panel before presenting another window
      DispatchQueue.main.async {
        if !NSApp.sendAction(#selector(AppDelegate.quickSearch(_:)), to: NSApp.delegate, from: nil) {
          Logger.log(.error, "Unable to present Quick Search after dismissing the Open panel")
        }
      }
    }

    return result.response
  }

  override func openDocument(
    withContentsOf url: URL,
    display displayDocument: Bool,
    completionHandler: @escaping (NSDocument?, Bool, (any Error)?) -> Void
  ) {
    if ApplicationEnvironment.isRunningTests {
      // AppKit can route opens through the shared controller even when a test supplies its own.
      // Do not preload the editor, which loads the user's installed extensions.
      super.openDocument(withContentsOf: url, display: false, completionHandler: completionHandler)
      return
    }

    // AppKit can send a language pack here instead of to the app delegate.
    // Offer to install it before the binary-file handler sends it back to Finder.
    if LanguagePackInstaller.handles(url) {
      LanguagePackInstaller.open(url)
      return completionHandler(nil, false, nil)
    }

    if url.isBinaryFile {
      // Dead loop prevention
      if Bundle.main.isDefaultApp(toOpen: url) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
      } else {
        NSWorkspace.shared.open(url)
      }

      // Ignore the default opening logic
      return completionHandler(nil, false, nil)
    }

    Task { @MainActor in
      // Ensure the preloader has a fully loaded editor before opening the document
      await EditorPreloader.shared.prepareViewController()

      super.openDocument(
        withContentsOf: url,
        display: displayDocument,
        completionHandler: completionHandler
      )
    }
  }

  override func saveAllDocuments(_ sender: Any?) {
    // The default implementation doesn't work
    documents.forEach { $0.save(sender) }
  }
}

// MARK: - Document Opening

extension AppDocumentController {
  func openDocument(
    at url: URL,
    target: OpenDocumentTarget,
    relativeTo sourceWindow: NSWindow?
  ) async throws {
    let url = url.resolvingSymlinksInPath()
    if document(for: url) == nil {
      try url.ensureCanOpenInternally()
      if !ApplicationEnvironment.isRunningTests {
        await EditorPreloader.shared.prepareViewController()
      }
    }

    // Bypass the override, which routes binary files to other apps
    let (document, alreadyOpen) = try await super.openDocument(withContentsOf: url, display: false)
    guard let document = document as? EditorDocument else {
      throw CocoaError(.fileReadCorruptFile)
    }

    guard !ApplicationEnvironment.isRunningTests else {
      return
    }

    if alreadyOpen {
      document.showWindows()
      return
    }

    document.makeWindowControllers()
    guard let controller = document.windowControllers.first as? EditorWindowController else {
      throw CocoaError(.fileReadUnknown)
    }

    try await controller.showWindow(target: target, relativeTo: sourceWindow)
  }
}

// MARK: - Private

private extension AppDocumentController {
  func appearanceDidChange(isAppActive: Bool = NSApp.isActive) {
    guard isAppActive else {
      UserDefaults.forcedColorScheme = .system
      return
    }

    switch AppPreferences.General.appearance {
    case .system:
      UserDefaults.forcedColorScheme = .system
    case .light:
      UserDefaults.forcedColorScheme = .light
    case .dark:
      UserDefaults.forcedColorScheme = .dark
    }
  }
}

private extension NSOpenPanel {
  /// Re-layouts the accessory view to work around internal AppKit bugs.
  ///
  /// For example, the animation of opening documents will sometimes be skipped.
  func relayoutAccessoryView() {
    accessoryView?.needsLayout = true
  }
}

private extension URL {
  /// Rejects binary files and directories other than TextBundles.
  func ensureCanOpenInternally() throws {
    let values = try resourceValues(forKeys: [.isRegularFileKey, .isDirectoryKey])
    let isTextBundle = values.isDirectory == true && pathExtension.lowercased() == "textbundle"
    guard values.isRegularFile == true || isTextBundle, !isBinaryFile else {
      throw CocoaError(.fileReadCorruptFile)
    }
  }
}
