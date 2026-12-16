//
//  AppStrings+Extras.swift
//  MarkEditMac
//
//  Created by cyan on 12/15/26.
//

import Foundation
import MarkEditKit

extension Bundle {
  static var appStrings: Bundle {
    AppStrings.current?.bundle ?? .main
  }

  static func makeBundle(
    language: String,
    strings: [String: String],
    appResources: URL,
    menu: [String: String]
  ) throws -> Bundle {
    let manager = FileManager.default
    let url = manager.temporaryDirectory.appending(path: "\(UUID().uuidString).bundle")
    let contents = url.appending(path: "Contents")
    let localized = contents.appending(path: "Resources/\(language).lproj")
    try manager.createDirectory(at: url, withIntermediateDirectories: false)

    do {
      try manager.createDirectory(at: localized, withIntermediateDirectories: true)
      let info = ["CFBundlePackageType": "BNDL", "CFBundleDevelopmentRegion": language]
      let encoder = PropertyListEncoder()
      try encoder.encode(info).write(to: contents.appending(path: "Info.plist"))
      try encoder.encode(strings).write(to: localized.appending(path: "Localizable.strings"))

      if !menu.isEmpty {
        // Named nib loading pairs Base.lproj/Main.nib with the language's Main.strings
        let base = contents.appending(path: "Resources/Base.lproj")
        let nib = appResources.appending(path: "Base.lproj/Main.storyboardc/MainMenu.nib")
        try manager.createDirectory(at: base, withIntermediateDirectories: false)
        try manager.copyItem(at: nib, to: base.appending(path: "Main.nib"))
        try encoder.encode(menu).write(to: localized.appending(path: "Main.strings"))
      }

      guard let bundle = Bundle(url: url) else {
        throw CocoaError(.fileReadCorruptFile)
      }

      return bundle
    } catch {
      removeTemporaryBundle(at: url)
      throw error
    }
  }

  static func removeTemporaryBundle(at url: URL) {
    do {
      try FileManager.default.removeItem(at: url)
    } catch {
      Logger.log(.error, "Failed to remove temporary strings bundle: \(error)")
    }
  }
}

extension LocalizedStringResource {
  /// Resolve a main-bundle resource in the pack's built-in fallback language.
  /// A French pack can make French the app language without adding French resources
  /// to the main bundle. An implicit lookup could then return English instead of Chinese.
  func builtInString(strings: AppStrings? = .current) -> String {
    localized(in: strings?.builtInLocale)
  }

  func recoveryString(strings: AppStrings? = .current) -> String {
    localized(in: strings?.recoveryLocale)
  }

  private func localized(in locale: Locale?) -> String {
    var resource = self
    if let locale {
      resource.locale = locale
    }

    return String(localized: resource)
  }

  /// Substitute arguments into a validated pack template as plain text. Only built-in
  /// templates go through String(format:), which interprets placeholders as argument types.
  func formatted(_ arguments: any CVarArg..., strings: AppStrings? = .current) -> String {
    if let translated = strings?.render(key: key, arguments: arguments) {
      return translated
    }

    return String(format: builtInString(strings: strings), arguments: arguments)
  }
}

// A language pack must not change what the user is asked to authorize.
// Xcode extracts these labels into the app catalog, but the "Export Language Pack Keys"
// build phase deliberately excludes this file.
extension Localized {
  enum SecretStorage {
    static let title = LocalizedStringResource("Allow “%@” to Read a Saved Credential?", comment: "Secret access confirmation title, with the extension identity").builtInString()
    static let message = LocalizedStringResource("Credential: %@\nRequested by: %@\n\nThe extension may retain and reuse the credential after this read.", comment: "Secret access confirmation message, with the secret key followed by the requesting script's breadcrumb path").builtInString()
    static let allowThisRead = LocalizedStringResource("Allow This Read", comment: "Button to approve one script read from Keychain").builtInString()
    static let learnMore = LocalizedStringResource("Learn More…", comment: "Button title, open related documentation").builtInString()
    static let dontAllowRead = LocalizedStringResource("Don’t Allow Read", comment: "Button to deny a script read from Keychain").builtInString()
  }

  enum InstallFromURL {
    static let title = LocalizedStringResource("Install Extension from URL", comment: "Title for the install-from-URL prompt").builtInString()
    static let confirmTitleFormat = LocalizedStringResource("Install “%@”?", comment: "Title (format) for the extension install confirmation").builtInString()
    static let urlFormat = LocalizedStringResource("**URL:** %@", comment: "Extension URL line (format) in the install confirmation").builtInString()
    static let unreviewedWarning = LocalizedStringResource("⚠️ This source is not reviewed by MarkEdit. Only continue if you trust it.", comment: "Caution shown before installing an extension from a raw URL").builtInString()
    static let installButton = LocalizedStringResource("Install", comment: "Button title to confirm installing an extension").builtInString()
    static let cancel = LocalizedStringResource("Cancel", comment: "Button title, cancel an action").builtInString()
  }
}
