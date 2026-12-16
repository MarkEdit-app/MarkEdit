//
//  LanguagePackInstaller.swift
//  MarkEditMac
//
//  Created by cyan on 12/16/26.
//

import AppKit
import MarkEditKit

@MainActor
enum LanguagePackInstaller {
  // AppKit can deliver a multi-file selection one URL at a time
  private static var pendingURL: URL?

  static func handles(_ url: URL) -> Bool {
    url.isFileURL && url.pathExtension.lowercased() == "markeditlang"
  }

  static func open(_ url: URL) {
    AppDeferredTasks.performWhenReady(stage: .appFinishedLaunching) {
      enqueue(url) { url in
        install(
          from: url,
          present: { $0.runModal() },
          relaunch: { NSApp.relaunchSafely() }
        )
      }
    }
  }

  static func enqueue(_ url: URL, install: @escaping @MainActor (URL) -> Void) {
    pendingURL = url
    DispatchQueue.main.async {
      guard pendingURL == url else {
        return
      }

      pendingURL = nil
      install(url)
    }
  }

  static func install(
    from url: URL,
    present: (NSAlert) -> NSApplication.ModalResponse,
    relaunch: () -> Void
  ) {
    let prompt = Localized.LanguagePack.self
    let candidate: (language: String, data: Data)
    do {
      candidate = try AppStrings.installationCandidate(at: url)
    } catch {
      Logger.log(.error, "Cannot load language pack: \(error)")
      let alert = NSAlert()
      alert.messageText = prompt.failedTitle
      alert.informativeText = AppStrings.isInvalidPack(error) ? prompt.invalidPack : error.localizedDescription
      _ = present(alert)
      return
    }

    let destination = AppCustomization.languageOverride.fileURL
    let locale = AppStrings.current?.recoveryLocale ?? .current
    let name = locale.localizedString(forIdentifier: candidate.language) ?? candidate.language
    let alert = NSAlert()
    alert.messageText = String(format: prompt.titleFormat, name)
    alert.informativeText = String(format: prompt.messageFormat, prompt.restoreDefaultLanguage)
    alert.addButton(withTitle: prompt.installAndRelaunch)
    alert.addButton(withTitle: prompt.cancel).keyEquivalent = "\u{1b}"

    guard present(alert) == .alertFirstButtonReturn else {
      return
    }

    do {
      try candidate.data.write(to: destination, options: .atomic)
    } catch {
      Logger.log(.error, "Cannot save language pack: \(error)")
      let alert = NSAlert()
      alert.messageText = prompt.failedTitle
      alert.informativeText = error.localizedDescription
      _ = present(alert)
      return
    }

    relaunch()
  }

  static func updateMenuItem(_ item: NSMenuItem) {
    var isDirectory: ObjCBool = false
    if FileManager.default.fileExists(
      atPath: AppCustomization.languageOverride.fileURL.path(percentEncoded: false),
      isDirectory: &isDirectory
    ) && !isDirectory.boolValue {
      item.title = Localized.LanguagePack.restoreDefaultLanguage + "…"
      item.action = #selector(AppDelegate.restoreDefaultLanguage(_:))
    } else {
      item.title = Localized.LanguagePack.getLanguagePacks
      item.action = #selector(AppDelegate.getLanguagePacks(_:))
    }
  }

  static func restore(
    present: (NSAlert) -> NSApplication.ModalResponse,
    relaunch: () -> Void
  ) {
    let prompt = Localized.LanguagePack.self
    let alert = NSAlert()
    alert.messageText = prompt.restoreTitle
    alert.informativeText = prompt.restoreMessage
    alert.addButton(withTitle: prompt.restoreAndRelaunch)
    alert.addButton(withTitle: prompt.cancel).keyEquivalent = "\u{1b}"

    guard present(alert) == .alertFirstButtonReturn else {
      return
    }

    // Unlike removeItem, unlink cannot recursively delete a directory at this path
    let url = AppCustomization.languageOverride.fileURL
    guard unlink(url.path) == 0 else {
      let error = NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
      Logger.log(.error, "Cannot remove language pack: \(error)")
      let failure = NSAlert()
      failure.messageText = prompt.restoreFailedTitle
      failure.informativeText = error.localizedDescription
      _ = present(failure)
      return
    }

    relaunch()
  }
}

// MARK: - Private

private extension Localized {
  enum LanguagePack {
    static let getLanguagePacks = LocalizedStringResource("Get Language Packs…", comment: "Command in the MarkEdit menu to open the language pack website").recoveryString()
    static let titleFormat = LocalizedStringResource("Install %@?", comment: "Language pack confirmation title, with the localized language name").recoveryString()
    static let messageFormat = LocalizedStringResource("This replaces any installed language pack.\n\nTo remove this pack, choose “%@” from the MarkEdit menu.", comment: "Language pack replacement instructions, with the name of the restore command").recoveryString()
    static let installAndRelaunch = LocalizedStringResource("Install and Relaunch", comment: "Install the language pack and restart MarkEdit immediately").recoveryString()
    static let cancel = LocalizedStringResource("Cancel", comment: "Button title, cancel an action").recoveryString()
    static let failedTitle = LocalizedStringResource("Couldn’t install the language pack.", comment: "Alert title when a language pack cannot be loaded or saved").recoveryString()
    static let invalidPack = LocalizedStringResource("Choose a valid .markeditlang file.", comment: "Message for an invalid or unsupported language pack").recoveryString()
    static let restoreDefaultLanguage = LocalizedStringResource("Restore Default Language", comment: "Command in the MarkEdit menu to remove the installed language pack").recoveryString()
    static let restoreTitle = LocalizedStringResource("Restore the default language?", comment: "Language pack removal confirmation title").recoveryString()
    static let restoreMessage = LocalizedStringResource("This removes the installed language pack.", comment: "Language pack removal confirmation message").recoveryString()
    static let restoreAndRelaunch = LocalizedStringResource("Restore and Relaunch", comment: "Remove the language pack and restart MarkEdit").recoveryString()
    static let restoreFailedTitle = LocalizedStringResource("Couldn’t restore the default language.", comment: "Alert title when the installed language pack cannot be removed").recoveryString()
  }
}
