//
//  AppStrings.swift
//  MarkEditMac
//

import Foundation
import MarkEditKit

/// A snapshot of the language pack's translations at launch.
/// The app supplies the menu nib; the pack supplies only text.
final class AppStrings: Sendable {
  static let current: AppStrings? = {
    do {
      return try load(
        from: AppCustomization.languageOverride.fileURL,
        safeMode: AppCustomization.isSafeMode
      )
    } catch let failure as Failure {
      Logger.log(.error, "Ignoring language override: \(failure)")
      return nil
    } catch {
      // Formatting a Foundation error can cache the app language before we choose the fallback
      let reason = error as NSError
      Logger.log(.error, "Ignoring language override: \(reason.domain) \(reason.code)")
      return nil
    }
  }()

  let bundle: Bundle
  let hasLocalizedMenu: Bool
  let launchLanguage: String
  let builtInLocale: Locale
  let recoveryLocale: Locale

  private let displayFormats: [String: String]
  private let quickSearchTargets: [String: String]

  private static let development = Bundle.main.developmentLocalization ?? "en"
  private static let externalLanguages: [String] = {
    guard let localizations = Bundle.main.infoDictionary?["CFBundleLocalizations"] else {
      Logger.assertFail("Missing CFBundleLocalizations in Info.plist")
      return []
    }

    return localizations as? [String] ?? []
  }()

  // Foundation falls back to the first candidate when nothing matches
  private static let builtInLanguages = [development] + Bundle.main.localizations.filter {
    $0 != development && $0 != "Base" && !externalLanguages.contains($0)
  }

  private static let supportedLanguages = builtInLanguages + externalLanguages

  /// Use the installed pack's language for AppKit and WebKit, or the preferred built-in language without a pack.
  /// Call before the first localized lookup in `Bundle.main`.
  static func prepareLaunchLanguage() {
    let preferences = Locale.preferredLanguages
    let selected = current?.launchLanguage ?? preferredBuiltInLanguage(for: preferences)
    let systemDefault = Bundle.preferredLocalizations(
      from: supportedLanguages,
      forPreferences: preferences
    ).first

    guard selected != systemDefault else {
      return
    }

    // Foundation caches the app language and locale on first use. Restore AppleLanguages
    // immediately afterward so web content still sees the user's language preferences.
    let defaults = UserDefaults.standard
    let original = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
    var arguments = original
    arguments["AppleLanguages"] = [selected]
    defaults.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
    defer {
      defaults.setVolatileDomain(original, forName: UserDefaults.argumentDomain)
    }

    _ = Bundle.main.preferredLocalizations
    _ = Locale.current
  }

  static func preferredBuiltInLanguage(for preferences: [String]) -> String {
    Bundle.preferredLocalizations(
      from: builtInLanguages,
      forPreferences: preferences
    ).first ?? development
  }

  static func load(from url: @autoclosure () -> URL, safeMode: Bool) throws -> AppStrings? {
    guard !safeMode else {
      return nil
    }

    let location = url()
    guard FileManager.default.fileExists(atPath: location.path) else {
      return nil
    }

    return try AppStrings(contentsOf: location)
  }

  /// Validate the exact bytes we'll install, even if the source changes while the alert is open.
  static func installationCandidate(at url: URL) throws -> (language: String, data: Data) {
    let data = try read(url)
    let pack = try decode(data)
    let candidate = try AppStrings(pack: pack, preferences: Locale.preferredLanguages)
    candidate.removeTemporaryBundle()
    return (pack.language, data)
  }

  static func isInvalidPack(_ error: any Error) -> Bool {
    error is DecodingError || error is Failure
  }

  convenience init(
    contentsOf url: URL,
    preferences: [String] = Locale.preferredLanguages
  ) throws {
    try self.init(pack: Self.decode(Self.read(url)), preferences: preferences)
  }

  func render(key: String, arguments: [any CVarArg]) -> String? {
    guard let template = displayFormats[key] else {
      return nil
    }

    // Substitute once so placeholders inside argument values stay literal
    var output = ""
    var start = template.startIndex
    let placeholders = template.matches(of: #/%(?:([1-9])\$)?[d@]/#)
    for (offset, match) in placeholders.enumerated() {
      let index = match.1.flatMap { Int($0) } ?? (offset + 1)
      guard index <= arguments.count else {
        Logger.log(.error, "Missing argument for \(key)")
        return nil
      }

      output += template[start..<match.range.lowerBound]
      output += String(describing: arguments[index - 1])
      start = match.range.upperBound
    }

    return output + template[start...]
  }

  func quickSearchPlaceholder(for target: String) -> String? {
    guard let translated = quickSearchTargets[target] else {
      return nil
    }

    return render(key: Localized.QuickSearch.placeholderFormat.key, arguments: [translated])
  }

  func removeTemporaryBundle() {
    Bundle.removeTemporaryBundle(at: bundle.bundleURL)
  }

  // MARK: - Private

  private init(pack: LanguagePack, preferences: [String]) throws {
    // Use raw paths so a rejected pack can't lock in the app language during validation
    guard let appResources = Bundle.main.resourceURL else {
      throw Failure.missingResources
    }

    // Keep the language used to install or remove a pack independent of the pack itself
    recoveryLocale = Locale(identifier: Self.preferredBuiltInLanguage(for: preferences))

    // Prefer a built-in translation of the pack's language before falling back to the user's preferences
    let language = pack.language
    let builtInLanguage = Self.preferredBuiltInLanguage(for: [language] + preferences)
    builtInLocale = Locale(identifier: builtInLanguage)
    launchLanguage = Bundle.preferredLocalizations(
      from: Self.supportedLanguages,
      forPreferences: [language, builtInLanguage]
    ).first ?? builtInLanguage

    // The storyboard defaults to English for pack languages. Use the built-in menu
    // translations when the user prefers Chinese as a fallback.
    let needsMenuFallback = launchLanguage != builtInLanguage && builtInLanguage != Self.development
    let builtIn = appResources.appending(path: "\(builtInLanguage).lproj")
    let labels = try pack.labels.isEmpty
      ? [:]
      : Self.table(appResources.appending(path: "AppLabels.strings"))

    let defaults = try !pack.menu.isEmpty || needsMenuFallback
      ? Self.table(appResources.appending(path: "MenuDefaults.strings"))
      : [:]

    let overrides = pack.menu.filter { !$0.value.isEmpty && defaults[$0.key] != nil }
    let eligible = pack.labels.filter { !$0.value.isEmpty && labels[$0.key] != nil }
    let targets = Localized.QuickSearch.targetKeys

    // The translation repo should check "title", "Column" and "Item" for snippet delimiters
    let plain = eligible.filter { key, _ in
      !key.contains("%") && !targets.contains(key)
    }

    var formats = Self.displayFormats(in: eligible)
    quickSearchTargets = eligible.filter { targets.contains($0.key) }
    if quickSearchTargets.isEmpty {
      formats.removeValue(forKey: Localized.QuickSearch.placeholderFormat.key)
    }

    displayFormats = formats
    guard !plain.isEmpty || !overrides.isEmpty || !displayFormats.isEmpty else {
      throw Failure.emptyTranslation
    }

    hasLocalizedMenu = !overrides.isEmpty || needsMenuFallback
    let menu = try hasLocalizedMenu
      ? defaults.merging(Self.table(builtIn.appending(path: "Main.strings"))) { _, localized in localized }
      : [:]
    let fallback = try Self.table(builtIn.appending(path: "Localizable.strings"))
    bundle = try Bundle.makeBundle(
      language: language,
      strings: fallback.merging(plain) { _, translated in translated },
      appResources: appResources,
      menu: menu.merging(overrides) { _, translated in translated }
    )
  }
}

// MARK: - Private

private extension AppStrings {
  /// The installed .markeditlang file is a binary plist. Partial packs use empty
  /// dictionaries for tables they don't translate.
  struct LanguagePack: Decodable {
    let version: Int
    let language: String
    let labels: [String: String]
    let menu: [String: String]
  }

  enum Failure: Error {
    case unsupportedFormat
    case invalidLanguage
    case invalidFile
    case emptyTranslation
    case invalidTable
    case missingResources
  }

  static func decode(_ data: Data) throws -> LanguagePack {
    var format = PropertyListSerialization.PropertyListFormat.binary
    let pack = try PropertyListDecoder().decode(
      LanguagePack.self,
      from: data,
      format: &format
    )

    guard format == .binary, pack.version == 1 else {
      throw Failure.unsupportedFormat
    }

    guard pack.language.wholeMatch(of: /[a-z]{2,3}(-[A-Za-z0-9]{2,8})*/) != nil else {
      throw Failure.invalidLanguage
    }

    return pack
  }

  // Match sequential or numbered placeholders without passing pack text to String(format:)
  static func displayFormats(in strings: [String: String]) -> [String: String] {
    let token = #/%(?:[1-9]\$)?[d@]|%/#
    return strings.filter { key, value in
      guard key.contains("%") else {
        return false
      }

      let expected = key.matches(of: token).map { String($0.output) }
      let actual = value.matches(of: token).map { String($0.output) }
      let numbered = expected.enumerated().map { "%\($0.offset + 1)$\($0.element.dropFirst())" }
      guard !expected.contains("%"), actual == expected || actual.sorted() == numbered else {
        Logger.log(.error, "Ignoring invalid placeholders in language override for \(key)")
        return false
      }

      return true
    }
  }

  static func read(_ url: URL) throws -> Data {
    let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
    guard values.isRegularFile == true, values.isSymbolicLink != true else {
      throw Failure.invalidFile
    }

    return try Data(contentsOf: url)
  }

  static func table(_ url: URL) throws -> [String: String] {
    let data = try read(url)
    guard let strings = try PropertyListSerialization.propertyList(
      from: data,
      format: nil
    ) as? [String: String] else {
      throw Failure.invalidTable
    }

    return strings.filter { !$0.value.isEmpty }
  }
}
