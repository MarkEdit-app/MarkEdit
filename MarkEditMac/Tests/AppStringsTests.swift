//
//  AppStringsTests.swift
//  MarkEditMacTests
//
//  Created by cyan on 12/16/26.
//

import AppKit
import XCTest
@testable import MarkEdit

@MainActor
final class AppStringsTests: XCTestCase {
  private let fixture = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()
    .appending(path: "Files/user.markeditlang")

  func testLaunchLanguagesPreserveBuiltInPreferenceOrder() {
    XCTAssertEqual(AppStrings.preferredBuiltInLanguage(for: ["fr-FR", "en-GB"]), "en")
    XCTAssertEqual(AppStrings.preferredBuiltInLanguage(for: ["fr"]), "en")
    XCTAssertEqual(AppStrings.preferredBuiltInLanguage(for: ["fr-CA", "zh-HK", "en"]), "en")
    XCTAssertEqual(AppStrings.preferredBuiltInLanguage(for: ["zh-Hant", "en"]), "en")
    XCTAssertEqual(AppStrings.preferredBuiltInLanguage(for: ["zh-Hant", "zh-CN", "en"]), "zh-Hans")
    XCTAssertEqual(AppStrings.preferredBuiltInLanguage(for: ["de", "fr", "zh-CN"]), "zh-Hans")
    XCTAssertEqual(AppStrings.preferredBuiltInLanguage(for: ["de", "ja"]), "en")
  }

  func testInstalledPackTakesPriorityOverLanguagePreferences() throws {
    for preferences in [["en"], ["zh-Hans", "fr"], ["de", "fr-CA", "en"]] {
      let strings = try load(fixture, preferences: preferences)
      XCTAssertEqual(strings.launchLanguage, "fr")
    }
  }

  func testPackLanguageUsesRegionalMatchOrBuiltInFallback() throws {
    let german = try makePack(language: "de-DE", labels: ["Bold": "Fett"])
    XCTAssertEqual(try load(german, preferences: ["en"]).launchLanguage, "de")

    let esperanto = try makePack(language: "eo", labels: ["Bold": "Grasa"])
    let strings = try load(esperanto, preferences: ["fr", "zh-CN"])
    XCTAssertEqual(strings.launchLanguage, "zh-Hans")
    XCTAssertEqual(String(localized: "Bold", bundle: strings.bundle), "Grasa")
  }

  func testLaunchWithoutPackUsesBuiltInLanguage() {
    let expected = AppStrings.preferredBuiltInLanguage(for: Locale.preferredLanguages)
    XCTAssertEqual(Bundle.main.preferredLocalizations.first, expected)
  }

  func testTraditionalChinesePacksUsePreferredBuiltInFallback() throws {
    for language in ["zh-Hant", "zh-HK"] {
      let pack = try makePack(language: language, labels: ["Bold": "粗體"], menu: ["WAq-55-Lug.title": "粗體"])
      let strings = try load(pack, preferences: ["en"])
      XCTAssertEqual(strings.launchLanguage, language)
      XCTAssertEqual(String(localized: "Bold", bundle: strings.bundle), "粗體")
      XCTAssertEqual(String(localized: "Italic", bundle: strings.bundle), "Italic")
      XCTAssertTrue(strings.hasLocalizedMenu)
      XCTAssertEqual(strings.bundle.localizedString(forKey: "WAq-55-Lug.title", value: nil, table: "Main"), "粗體")
      XCTAssertEqual(strings.bundle.localizedString(forKey: "K67-Wt-aYF.title", value: nil, table: "Main"), "Italic")
    }
  }

  func testFrenchPackTranslatesAppAndMenuTogether() throws {
    let strings = try load(fixture)
    let bundle = strings.bundle
    XCTAssertEqual(String(localized: "General", bundle: bundle), "Général")
    XCTAssertEqual(String(localized: "Unfold", bundle: bundle), "Déplier")
    XCTAssertEqual(String(localized: "title", bundle: bundle), "titre")
    XCTAssertEqual(String(localized: "Column", bundle: bundle), "Colonne")
    XCTAssertEqual(String(localized: "Item", bundle: bundle), "Élément")
    XCTAssertEqual(String(localized: "Italic", bundle: bundle), "Italique")
    XCTAssertEqual(Localized.QuickSearch.placeholder(for: .contents, bundle: bundle), "Recherche rapide\u{a0}: texte")
    XCTAssertTrue(strings.hasLocalizedMenu)
    XCTAssertNotNil(NSNib(nibNamed: "Main", bundle: bundle))
    XCTAssertEqual(bundle.localizedString(forKey: "WAq-55-Lug.title", value: nil, table: "Main"), "Gras")
    XCTAssertEqual(bundle.localizedString(forKey: "K67-Wt-aYF.title", value: nil, table: "Main"), "Italique")
    XCTAssertEqual(String(localized: "%d of %d", bundle: bundle), String(localized: "%d of %d"))
  }

  func testPartialXMLPackUsesBuiltInFallback() throws {
    let pack = try makePack(
      labels: ["Bold": "Gras", "Display & Preview": "Affichage et aperçu"],
      menu: ["WAq-55-Lug.title": "Gras"],
      format: .xml
    )

    let strings = try load(pack)
    XCTAssertEqual(String(localized: "Bold", bundle: strings.bundle), "Gras")
    XCTAssertEqual(String(localized: "Display & Preview", bundle: strings.bundle), "Affichage et aperçu")
    XCTAssertEqual(strings.bundle.localizedString(forKey: "WAq-55-Lug.title", value: nil, table: "Main"), "Gras")
    XCTAssertEqual(String(localized: "Italic", bundle: strings.bundle), String(localized: "Italic"))
    XCTAssertEqual(strings.bundle.localizedString(forKey: "K67-Wt-aYF.title", value: nil, table: "Main"), String(localized: "Italic"))
  }

  func testEmptyTranslationsFallBackWithoutDiscardingValidEntries() throws {
    let pack = try makePack(
      labels: ["Bold": "Gras", "Italic": "", "Obsolete key": "", "%d of %d": ""],
      menu: ["WAq-55-Lug.title": "Gras", "K67-Wt-aYF.title": ""]
    )

    let strings = try load(pack, preferences: ["en"])
    XCTAssertEqual(String(localized: "Bold", bundle: strings.bundle), "Gras")
    XCTAssertEqual(String(localized: "Italic", bundle: strings.bundle), "Italic")
    XCTAssertEqual(Localized.Search.indexOfMatches.formatted(2, 5, strings: strings), "2 of 5")
    XCTAssertEqual(strings.bundle.localizedString(forKey: "WAq-55-Lug.title", value: nil, table: "Main"), "Gras")
    XCTAssertEqual(strings.bundle.localizedString(forKey: "K67-Wt-aYF.title", value: nil, table: "Main"), "Italic")

    let empty = try makePack(labels: ["Bold": ""], menu: ["WAq-55-Lug.title": ""])
    XCTAssertThrowsError(try load(empty))
  }

  func testPartialPackUsesSameBuiltInLanguageForLabelsAndFormats() throws {
    let pack = try makePack(labels: ["Bold": "Gras", "Unavailable Bookmark %d": "Signet %@"])
    let strings = try load(pack, preferences: ["fr", "zh-Hans", "en"])
    XCTAssertEqual(String(localized: "Bold", bundle: strings.bundle), "Gras")
    XCTAssertEqual(String(localized: "Italic", bundle: strings.bundle), "斜体")
    XCTAssertEqual(Localized.Search.indexOfMatches.formatted(2, 5, strings: strings), "2/5")
    XCTAssertEqual(Localized.Search.indexOfMatches.formatted(1234, 2345, strings: strings), "1234/2345")
    XCTAssertEqual(Localized.Bookmarks.unavailable.formatted(2, strings: strings), "不可用的书签 2")
    XCTAssertEqual(Localized.FileVersion.versionCountFormat.formatted(2, strings: strings), "要删除的版本数：2")
  }

  func testPartialPackPrefersMatchingBuiltInTranslations() throws {
    for menu in [[:], ["WAq-55-Lug.title": "自定义粗体"]] {
      let pack = try makePack(language: "zh-CN", labels: ["Bold": "自定义粗体"], menu: menu)
      let strings = try load(pack, preferences: ["en"])
      XCTAssertEqual(strings.launchLanguage, "zh-Hans")
      XCTAssertEqual(String(localized: "Bold", bundle: strings.bundle), "自定义粗体")
      XCTAssertEqual(String(localized: "Italic", bundle: strings.bundle), "斜体")
      XCTAssertEqual(Localized.Search.indexOfMatches.formatted(2, 5, strings: strings), "2/5")
      XCTAssertEqual(strings.hasLocalizedMenu, !menu.isEmpty)
      if strings.hasLocalizedMenu {
        XCTAssertEqual(strings.bundle.localizedString(forKey: "K67-Wt-aYF.title", value: nil, table: "Main"), "斜体")
      }
    }
  }

  func testFrenchDisplayFormats() throws {
    let strings = try load(fixture)
    XCTAssertEqual(Localized.Search.indexOfMatches.formatted(2, 5, strings: strings), "2 sur 5")
    XCTAssertEqual(Localized.Bookmarks.unavailable.formatted(3, strings: strings), "Signet 3 indisponible")
    XCTAssertEqual(Localized.FileVersion.versionCountFormat.formatted(1, strings: strings), "Nombre de versions à supprimer\u{a0}: 1")
    XCTAssertEqual(Localized.Extension.uninstallConfirmFormat.formatted("Example", strings: strings), "Désinstaller «\u{a0}Example\u{a0}»\u{a0}?")
    XCTAssertEqual(Localized.Updater.downloadingMenuTitle.formatted("...", strings: strings), "Téléchargement...")
    XCTAssertEqual(
      Localized.Scripting.jsEvaluationErrorMessage.formatted(4, 7, "error %1$d", strings: strings),
      "Échec de l’évaluation JavaScript à la ligne 4, colonne 7\u{a0}: error %1$d"
    )
  }

  func testRecoveryLanguageIgnoresMatchingBuiltInPackLanguage() throws {
    let pack = try makePack(language: "zh-CN", labels: ["Bold": "自定义粗体", "Cancel": "Override"])
    let strings = try load(pack, preferences: ["en"])
    let restore = LocalizedStringResource("Restore Default Language")
    XCTAssertEqual(restore.builtInString(strings: strings), "恢复默认语言")
    XCTAssertEqual(restore.recoveryString(strings: strings), "Restore Default Language")
    XCTAssertEqual(LocalizedStringResource("Cancel").recoveryString(strings: strings), "Cancel")

    let english = try makePack(language: "en-GB", labels: ["Bold": "Bold"])
    let chinese = try load(english, preferences: ["fr", "zh-CN"])
    XCTAssertEqual(restore.recoveryString(strings: chinese), "恢复默认语言")
    XCTAssertEqual(LocalizedStringResource("Restore and Relaunch").recoveryString(strings: chinese), "恢复并重新启动")
  }

  func testDisplayFormatsCheckArgumentsBeforeSubstituting() throws {
    let pack = try makePack(labels: [
      "%d of %d": "%2$d résultats, position %1$d",
      "Unavailable Bookmark %d": "Signet %@",
      "JavaScript evaluation failed at line %d, column %d: %@": "%3$@ (%1$d, %2$d)",
      "Wrong file extension for type “%@”, use “.%@” instead.": "Type %@ : utilisez .%@",
      "Update to %@": "Mettre à jour vers %1$@ %@",
    ])

    let strings = try load(pack)
    XCTAssertEqual(Localized.Search.indexOfMatches.formatted(2, 5, strings: strings), "5 résultats, position 2")
    XCTAssertEqual(Localized.Scripting.jsEvaluationErrorMessage.formatted(4, 7, "error %1$d", strings: strings), "error %1$d (4, 7)")
    XCTAssertEqual(Localized.Scripting.extensionMismatchErrorMessage.formatted("A %@", "md", strings: strings), "Type A %@ : utilisez .md")
    XCTAssertEqual(Localized.Bookmarks.unavailable.formatted(1, strings: strings), Localized.Bookmarks.unavailable.formatted(1, strings: nil))

    let update = Localized.Extension.updateToFormat
    XCTAssertEqual(update.formatted("1.0", strings: strings), update.formatted("1.0", strings: nil))
  }

  func testQuickSearchFallsBackPerPhrase() throws {
    let pack = try makePack(labels: ["Quick Search for headings": "Rechercher des titres"])
    let search = Localized.QuickSearch.self
    let strings = try load(pack, preferences: ["fr", "zh-Hans"])
    XCTAssertEqual(search.placeholder(for: .headings, bundle: strings.bundle), "Rechercher des titres")
    XCTAssertEqual(search.placeholder(for: .all, bundle: strings.bundle), "快速搜索文件、文本和指令")
  }

  func testUnusableKeysDoNotActivatePack() throws {
    for key in ["Obsolete key", "Allow This Read", "Don’t Allow Read", "Learn More…"] {
      let pack = try makePack(labels: [key: "Exemple"])
      XCTAssertThrowsError(try load(pack), key)
    }

    let pack = try makePack(menu: ["Ckk-yw-fiv.title": "Fenêtre", "6iB-Ox-Xb3.title": "Masqué"])
    XCTAssertThrowsError(try load(pack))
  }

  func testAuthorizationPromptsAreExcludedFromTranslations() throws {
    let protected = [
      "Install Extension from URL": "Override",
      "Install “%@”?": "Override %@",
      "**URL:** %@": "Override %@",
      "⚠️ This source is not reviewed by MarkEdit. Only continue if you trust it.": "Override",
      "Allow “%@” to Read a Saved Credential?": "Override %@",
      "Credential: %@\nRequested by: %@\n\nThe extension may retain and reuse the credential after this read.": "Override %@ %@",
      "Allow This Read": "Override",
      "Don’t Allow Read": "Override",
      "Learn More…": "Override",
      "Get Language Packs…": "Override",
      "Restore Default Language": "Override",
      "Restore the default language?": "Override",
      "This removes the installed language pack.": "Override",
      "Restore and Relaunch": "Override",
    ]

    let ordinary = [
      "Install": "Installer", "Install from URL…": "Installer à partir d’une URL…",
      "Cancel": "Annuler", "Add Bookmarks": "Ajouter des signets", "Uninstall": "Désinstaller", "Official": "Officielle",
      "title": "Titre…", "Column": "Colonne (A)", "Item": "Élément n°",
    ]

    let pack = try makePack(labels: protected.merging(ordinary) { _, value in value })
    let strings = try load(pack)

    for key in protected.keys {
      XCTAssertNil(strings.render(key: key, arguments: ["Example", "Example"]), key)
      XCTAssertEqual(strings.bundle.localizedString(forKey: key, value: nil, table: nil), Bundle.main.localizedString(forKey: key, value: nil, table: nil))
    }

    for (key, value) in ordinary {
      XCTAssertEqual(strings.bundle.localizedString(forKey: key, value: nil, table: nil), value)
    }

    let chinese = try load(pack, preferences: ["fr", "zh-Hans", "en"])
    XCTAssertEqual(LocalizedStringResource("Allow This Read").builtInString(strings: chinese), "允许此次读取")
  }
}

// MARK: - Language pack loading

extension AppStringsTests {
  func testMissingOverrideAndSafeMode() throws {
    let missing = AppCustomization.languageOverride.fileURL
    XCTAssertNil(try AppStrings.load(from: missing, safeMode: false))
    XCTAssertFalse(FileManager.default.fileExists(atPath: missing.path))
    XCTAssertNil(try AppStrings.load(from: fixture, safeMode: true))
  }

  func testPlainStringsOnlyAndUnsupportedVersion() throws {
    let pack = try makePack(labels: ["Bold": "Gras"])
    let strings = try load(pack, preferences: ["fr", "en"])
    XCTAssertFalse(strings.hasLocalizedMenu)
    XCTAssertEqual(String(localized: "Bold", bundle: strings.bundle), "Gras")

    let unsupported = try makePack(labels: ["Bold": "Gras"], version: 2)
    XCTAssertThrowsError(try load(unsupported))
  }

  func testPlainPackUsesBuiltInMenuWhenPackLanguageHasNoStoryboard() throws {
    let pack = try makePack(labels: ["Italic": "Italique"])
    let strings = try load(pack, preferences: ["zh-Hans", "en"])
    XCTAssertEqual(strings.launchLanguage, "fr")
    XCTAssertTrue(strings.hasLocalizedMenu)
    XCTAssertNotNil(NSNib(nibNamed: "Main", bundle: strings.bundle))
    XCTAssertEqual(strings.bundle.localizedString(forKey: "K67-Wt-aYF.title", value: nil, table: "Main"), "斜体")
    XCTAssertEqual(String(localized: "Italic", bundle: strings.bundle), "Italique")
  }

  func testMenuOnlyPackTranslatesTitles() throws {
    let pack = try makePack(menu: ["WAq-55-Lug.title": "Gras", "zSM-YV-rGb.title": "Override"])
    let strings = try load(pack)
    XCTAssertEqual(strings.bundle.localizedString(forKey: "WAq-55-Lug.title", value: nil, table: "Main"), "Gras")
    XCTAssertEqual(strings.bundle.localizedString(forKey: "zSM-YV-rGb.title", value: nil, table: "Main"), "Override")
  }

  func testRejectsInvalidLanguageAndMalformedPacks() throws {
    let invalidLanguage = try makePack(language: "../fr", labels: ["Bold": "Gras"])
    XCTAssertThrowsError(try load(invalidLanguage))

    let malformed = try makePack(labels: ["Bold": 42])
    XCTAssertThrowsError(try load(malformed))

    let unsupportedXML = try makePack(labels: ["Bold": "Gras"], version: 2, format: .xml)
    XCTAssertThrowsError(try load(unsupportedXML))

    try Data("<plist><dict>".utf8).write(to: malformed)
    XCTAssertThrowsError(try load(malformed))
  }
}

// MARK: - Language pack installation

extension AppStringsTests {
  func testLanguagePackFileRouting() throws {
    XCTAssertTrue(LanguagePackInstaller.handles(fixture))
    XCTAssertTrue(LanguagePackInstaller.handles(URL(fileURLWithPath: "/French.MARKEDITLANG")))
    XCTAssertFalse(LanguagePackInstaller.handles(URL(fileURLWithPath: "/Notes.md")))
    XCTAssertFalse(LanguagePackInstaller.handles(try XCTUnwrap(URL(string: "https://example.com/fr.markeditlang"))))
  }

  func testInstallReplacesPackWithConfirmedBytesBeforeRelaunch() throws {
    let destination = AppCustomization.languageOverride.fileURL
    let source = try makePack(
      labels: ["Bold": "Gras", "Install and Relaunch": "Override", "Cancel": "Override"],
      format: .xml
    )

    let first = try Data(contentsOf: source)
    let second = try Data(contentsOf: makePack(language: "de", labels: ["Bold": "Fett"]))
    try second.write(to: destination)
    addTeardownBlock {
      try FileManager.default.removeItem(at: destination)
    }

    var installedAtRelaunch: Data?
    LanguagePackInstaller.install(
      from: source,
      present: { alert in
        XCTAssertTrue(
          alert.messageText.contains(Locale.current.localizedString(forIdentifier: "fr") ?? "fr")
        )

        let command = String(localized: "Restore Default Language")
        XCTAssertTrue(alert.informativeText.contains("“\(command)”"))
        XCTAssertTrue(alert.informativeText.contains("MarkEdit"))
        XCTAssertNil(alert.accessoryView)
        XCTAssertEqual(alert.buttons.map(\.title), [
          String(localized: "Install and Relaunch"), String(localized: "Cancel"),
        ])

        XCTAssertEqual(alert.buttons.last?.keyEquivalent, "\u{1b}")
        do {
          try second.write(to: source)
        } catch {
          XCTFail("Cannot change the source while confirming: \(error)")
        }

        return .alertFirstButtonReturn
      },
      relaunch: {
        do {
          installedAtRelaunch = try Data(contentsOf: destination)
        } catch {
          XCTFail("Cannot read the installed pack: \(error)")
        }
      }
    )

    XCTAssertEqual(installedAtRelaunch, first)
  }

  func testOpeningMultiplePacksOffersOnlyTheLastOne() async throws {
    let first = try makePack(labels: ["Bold": "Gras"])
    let second = try makePack(language: "de", labels: ["Bold": "Fett"])
    var offered = [URL]()
    for url in [first, second] {
      LanguagePackInstaller.enqueue(url) { offered.append($0) }
    }

    await withCheckedContinuation { continuation in
      DispatchQueue.main.async { continuation.resume() }
    }

    XCTAssertEqual(offered, [second])
  }

  func testLanguagePackMenuTracksInstalledFileEvenWithoutAnActivePack() throws {
    let delegate = try XCTUnwrap(NSApp.delegate as? AppDelegate)
    let menu = try XCTUnwrap(delegate.mainAppMenuItem?.submenu)
    let item = try XCTUnwrap(delegate.languagePackItem)
    XCTAssertIdentical(item.menu, menu)
    XCTAssertIdentical(item.target, delegate)

    menu.delegate?.menuNeedsUpdate?(menu)
    XCTAssertFalse(item.isHidden)
    XCTAssertEqual(item.title, String(localized: "Get Language Packs…"))
    XCTAssertEqual(item.action, #selector(AppDelegate.getLanguagePacks(_:)))

    let destination = AppCustomization.languageOverride.fileURL
    try FileManager.default.copyItem(at: fixture, to: destination)
    menu.delegate?.menuNeedsUpdate?(menu)
    XCTAssertFalse(item.isHidden)
    XCTAssertEqual(item.title, String(localized: "Restore Default Language") + "…")
    XCTAssertEqual(item.action, #selector(AppDelegate.restoreDefaultLanguage(_:)))

    LanguagePackInstaller.restore(
      present: { alert in
        XCTAssertEqual(alert.buttons.map(\.title), [String(localized: "Restore and Relaunch"), String(localized: "Cancel")])
        XCTAssertEqual(alert.buttons.last?.keyEquivalent, "\u{1b}")
        return .alertSecondButtonReturn
      },
      relaunch: { XCTFail("Unexpected relaunch after cancellation") }
    )

    XCTAssertEqual(
      try Data(contentsOf: destination),
      try Data(contentsOf: fixture)
    )

    var relaunched = false
    LanguagePackInstaller.restore(
      present: { _ in .alertFirstButtonReturn },
      relaunch: {
        XCTAssertFalse(FileManager.default.fileExists(atPath: destination.path))
        relaunched = true
      }
    )

    XCTAssertTrue(relaunched)
    menu.delegate?.menuNeedsUpdate?(menu)
    XCTAssertEqual(item.title, String(localized: "Get Language Packs…"))
    XCTAssertEqual(item.action, #selector(AppDelegate.getLanguagePacks(_:)))
  }

  func testRestoreDoesNotRemoveADirectoryOrRelaunchOnFailure() throws {
    let destination = AppCustomization.languageOverride.fileURL
    try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: false)
    addTeardownBlock {
      try FileManager.default.removeItem(at: destination)
    }

    let item = NSMenuItem()
    LanguagePackInstaller.updateMenuItem(item)
    XCTAssertEqual(item.action, #selector(AppDelegate.getLanguagePacks(_:)))

    var alerts = [NSAlert]()
    LanguagePackInstaller.restore(
      present: { alert in
        alerts.append(alert)
        return .alertFirstButtonReturn
      },
      relaunch: { XCTFail("Cannot relaunch after a failed removal") }
    )

    XCTAssertEqual(alerts.last?.messageText, String(localized: "Couldn’t restore the default language."))
    XCTAssertTrue(FileManager.default.fileExists(atPath: destination.path))
  }

  func testMissingLanguagePackReportsReadError() throws {
    let missing = ApplicationEnvironment.documentsDirectory.appending(path: "missing.markeditlang")
    var message: String?
    LanguagePackInstaller.install(
      from: missing,
      present: { alert in
        message = alert.informativeText
        return .alertFirstButtonReturn
      },
      relaunch: { XCTFail("Cannot relaunch after a failed read") }
    )

    XCTAssertTrue(try XCTUnwrap(message).contains(missing.lastPathComponent))
  }

  func testFailedInstallationDoesNotRelaunch() throws {
    let destination = AppCustomization.languageOverride.fileURL
    try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: false)
    addTeardownBlock {
      try FileManager.default.removeItem(at: destination)
    }

    let pack = try makePack(labels: ["Bold": "Gras"])
    var alerts = [NSAlert]()
    LanguagePackInstaller.install(
      from: pack,
      present: { alert in
        alerts.append(alert)
        return .alertFirstButtonReturn
      },
      relaunch: { XCTFail("Cannot relaunch after a failed write") }
    )

    XCTAssertEqual(alerts.count, 2)
    XCTAssertEqual(alerts.last?.messageText, String(localized: "Couldn’t install the language pack."))
  }

  func testCancellationAndInvalidPacksPreserveInstalledLanguage() throws {
    let destination = AppCustomization.languageOverride.fileURL
    let original = try Data(contentsOf: makePack(language: "de", labels: ["Bold": "Fett"]))
    try original.write(to: destination)
    addTeardownBlock {
      try FileManager.default.removeItem(at: destination)
    }

    let valid = try makePack(labels: ["Bold": "Gras"])
    let invalid = try makePack(labels: ["Unknown": "Unused"])
    for url in [valid, invalid] {
      var presented = false
      LanguagePackInstaller.install(
        from: url,
        present: { alert in
          presented = true
          if url == invalid {
            XCTAssertEqual(alert.messageText, String(localized: "Couldn’t install the language pack."))
            XCTAssertNil(alert.accessoryView)
          }

          return .alertSecondButtonReturn
        },
        relaunch: { XCTFail("Unexpected relaunch") }
      )

      XCTAssertTrue(presented)
      XCTAssertEqual(try Data(contentsOf: destination), original)
    }
  }
}

// MARK: - Fixtures

private extension AppStringsTests {
  func makePack(
    language: String = "fr",
    labels: [String: Any] = [:],
    menu: [String: String] = [:],
    version: Int = 1,
    format: PropertyListSerialization.PropertyListFormat = .binary
  ) throws -> URL {
    let pack = ApplicationEnvironment.documentsDirectory.appending(path: "\(UUID().uuidString).markeditlang")
    let contents: [String: Any] = [
      "version": version,
      "language": language,
      "labels": labels,
      "menu": menu,
    ]

    try PropertyListSerialization.data(
      fromPropertyList: contents,
      format: format,
      options: 0
    )
    .write(to: pack)

    addTeardownBlock { try FileManager.default.removeItem(at: pack) }
    return pack
  }

  func load(_ pack: URL, preferences: [String] = Locale.preferredLanguages) throws -> AppStrings {
    let loaded = try AppStrings.load(from: pack, safeMode: false, preferences: preferences)
    let strings = try XCTUnwrap(loaded)
    addTeardownBlock { strings.removeTemporaryBundle() }
    return strings
  }
}
