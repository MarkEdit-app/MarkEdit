//
//  AppStringsTests.swift
//  MarkEditMacTests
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
    XCTAssertEqual(AppStrings.preferredBuiltInLanguage(for: ["fr-CA", "zh-HK", "en"]), "zh-Hant")
    XCTAssertEqual(AppStrings.preferredBuiltInLanguage(for: ["de", "fr", "zh-CN"]), "zh-Hans")
    XCTAssertEqual(AppStrings.preferredBuiltInLanguage(for: ["de", "ja"]), "en")
  }

  func testInstalledPackTakesPriorityOverLanguagePreferences() throws {
    for preferences in [["en"], ["zh-Hant", "fr"], ["de", "fr-CA", "en"]] {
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

  func testFrenchPackTranslatesAppAndMenuTogether() throws {
    let strings = try load(fixture)
    let bundle = strings.bundle
    XCTAssertEqual(String(localized: "General", bundle: bundle), "Général")
    XCTAssertEqual(String(localized: "Unfold", bundle: bundle), "Déplier")
    XCTAssertEqual(String(localized: "title", bundle: bundle), "titre")
    XCTAssertEqual(String(localized: "Column", bundle: bundle), "Colonne")
    XCTAssertEqual(String(localized: "Item", bundle: bundle), "Élément")
    XCTAssertEqual(String(localized: "Italic", bundle: bundle), "Italique")
    XCTAssertTrue(strings.hasLocalizedMenu)
    XCTAssertNotNil(NSNib(nibNamed: "Main", bundle: bundle))
    XCTAssertEqual(bundle.localizedString(forKey: "WAq-55-Lug.title", value: nil, table: "Main"), "Gras")
    XCTAssertEqual(bundle.localizedString(forKey: "K67-Wt-aYF.title", value: nil, table: "Main"), "Italique")
    XCTAssertEqual(String(localized: "%d of %d", bundle: bundle), String(localized: "%d of %d"))
  }

  func testPartialTranslationUsesBuiltInFallback() throws {
    let pack = try makePack(labels: ["Bold": "Gras"], menu: ["WAq-55-Lug.title": "Gras"])
    let strings = try load(pack)
    XCTAssertEqual(String(localized: "Bold", bundle: strings.bundle), "Gras")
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
    let strings = try load(pack, preferences: ["fr", "zh-Hant", "en"])
    XCTAssertEqual(String(localized: "Bold", bundle: strings.bundle), "Gras")
    XCTAssertEqual(String(localized: "Italic", bundle: strings.bundle), "斜體")
    XCTAssertEqual(Localized.Search.indexOfMatches.formatted(2, 5, strings: strings), "2/5")
    XCTAssertEqual(Localized.Search.indexOfMatches.formatted(1234, 2345, strings: strings), "1234/2345")
    XCTAssertEqual(Localized.Bookmarks.unavailable.formatted(2, strings: strings), "無法使用的書籤 2")
    XCTAssertEqual(Localized.FileVersion.versionCountFormat.formatted(2, strings: strings), "要刪除的版本數：2")
  }

  func testPartialPackPrefersMatchingBuiltInTranslations() throws {
    for menu in [[:], ["WAq-55-Lug.title": "自訂粗體"]] {
      let pack = try makePack(language: "zh-HK", labels: ["Bold": "自訂粗體"], menu: menu)
      let strings = try load(pack, preferences: ["en"])
      XCTAssertEqual(strings.launchLanguage, "zh-Hant")
      XCTAssertEqual(String(localized: "Bold", bundle: strings.bundle), "自訂粗體")
      XCTAssertEqual(String(localized: "Italic", bundle: strings.bundle), "斜體")
      XCTAssertEqual(Localized.Search.indexOfMatches.formatted(2, 5, strings: strings), "2/5")
      XCTAssertEqual(strings.hasLocalizedMenu, !menu.isEmpty)

      if strings.hasLocalizedMenu {
        XCTAssertEqual(strings.bundle.localizedString(forKey: "K67-Wt-aYF.title", value: nil, table: "Main"), "斜體")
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

    XCTAssertEqual(
      Localized.QuickSearch.placeholder(for: Localized.QuickSearch.contentsTarget, strings: strings),
      "Recherche rapide\u{a0}: texte"
    )
  }

  func testDisplayFormatsCheckArgumentsBeforeSubstituting() throws {
    let pack = try makePack(labels: [
      "%d of %d": "%2$d résultats, position %1$d",
      "Unavailable Bookmark %d": "Signet %@",
      "JavaScript evaluation failed at line %d, column %d: %@": "%3$@ (%1$d, %2$d)",
      "Wrong file extension for type “%@”, use “.%@” instead.": "Type %@ : utilisez .%@",
      "Quick Search for %@": "Chercher %1$@ %@",
      "text": "texte",
    ])

    let strings = try load(pack)
    XCTAssertEqual(Localized.Search.indexOfMatches.formatted(2, 5, strings: strings), "5 résultats, position 2")
    XCTAssertEqual(Localized.Scripting.jsEvaluationErrorMessage.formatted(4, 7, "error %1$d", strings: strings), "error %1$d (4, 7)")
    XCTAssertEqual(Localized.Scripting.extensionMismatchErrorMessage.formatted("A %@", "md", strings: strings), "Type A %@ : utilisez .md")
    XCTAssertEqual(Localized.Bookmarks.unavailable.formatted(1, strings: strings), Localized.Bookmarks.unavailable.formatted(1, strings: nil))

    let target = Localized.QuickSearch.contentsTarget
    XCTAssertEqual(Localized.QuickSearch.placeholder(for: target, strings: strings), Localized.QuickSearch.placeholder(for: target, strings: nil))
  }

  func testPartialQuickSearchUsesOneLanguagePerPlaceholder() throws {
    let pack = try makePack(labels: ["Quick Search for %@": "Chercher %@", "headings": "titres"])
    let search = Localized.QuickSearch.self
    let strings = try load(pack)
    XCTAssertEqual(search.placeholder(for: search.headingsTarget, strings: strings), "Chercher titres")
    XCTAssertEqual(search.placeholder(for: search.allTarget, strings: strings), search.placeholder(for: search.allTarget, strings: nil))

    let chinese = try load(pack, preferences: ["fr", "zh-Hant"])
    XCTAssertEqual(search.placeholder(for: search.headingsTarget, strings: chinese), "Chercher titres")
    XCTAssertEqual(search.placeholder(for: search.allTarget, strings: chinese), "快速搜尋檔案、文字與指令")
  }

  func testUnusableKeysDoNotActivatePack() throws {
    for key in ["Obsolete key", "Allow This Read", "Don’t Allow Read", "Learn More…", "headings", "Quick Search for %@"] {
      let translation = key == "Quick Search for %@" ? "Chercher %@" : "Exemple"
      let pack = try makePack(labels: [key: translation])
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

    let chinese = try load(pack, preferences: ["fr", "zh-Hant", "en"])
    XCTAssertEqual(LocalizedStringResource("Allow This Read").builtInString(strings: chinese), "允許此次讀取")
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
    let strings = try load(pack, preferences: ["zh-Hant", "en"])
    XCTAssertEqual(strings.launchLanguage, "fr")
    XCTAssertTrue(strings.hasLocalizedMenu)
    XCTAssertNotNil(NSNib(nibNamed: "Main", bundle: strings.bundle))
    XCTAssertEqual(strings.bundle.localizedString(forKey: "K67-Wt-aYF.title", value: nil, table: "Main"), "斜體")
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

    let xml = try makePack(labels: ["Bold": "Gras"], format: .xml)
    XCTAssertThrowsError(try load(xml))

    try Data("invalid".utf8).write(to: xml)
    XCTAssertThrowsError(try load(xml))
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

  func load(_ pack: URL, preferences: [String]? = nil) throws -> AppStrings {
    let strings: AppStrings
    if let preferences {
      strings = try AppStrings(contentsOf: pack, preferences: preferences)
    } else {
      let loaded = try AppStrings.load(from: pack, safeMode: false)
      strings = try XCTUnwrap(loaded)
    }

    addTeardownBlock { strings.removeTemporaryBundle() }
    return strings
  }
}
