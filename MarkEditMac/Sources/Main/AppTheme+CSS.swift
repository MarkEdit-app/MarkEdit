//
//  AppTheme+CSS.swift
//  MarkEditMac
//
//  Created by cyan on 12/1/26.
//

import AppKit
import ExtensionCore
import MarkEditKit

extension AppTheme {
  struct CssTheme: Hashable {
    let id: String
    let name: String
    let fileURL: URL
  }

  var selectionName: String {
    guard let cssTheme else {
      return editorTheme
    }

    return Self.cssThemeSelectionName(id: cssTheme.id, isDark: isDark)
  }

  static func installedCssThemes(
    installed: [ExtensionConfig.Installed] = ExtensionConfig.installed
  ) -> [Self] {
    installed.flatMap { cssThemes(for: $0) }
  }

  static func installedCssTheme(named name: String) -> Self? {
    for installed in ExtensionConfig.installed {
      let lightName = cssThemeSelectionName(id: installed.id, isDark: false)
      let darkName = cssThemeSelectionName(id: installed.id, isDark: true)
      guard name == lightName || name == darkName else {
        continue
      }

      if let theme = (cssThemes(for: installed).first { $0.selectionName == name }) {
        return theme
      }
    }

    return nil
  }

  static func cssThemes(for installed: ExtensionConfig.Installed) -> [Self] {
    guard installed.legacyScript == nil, installed.fileType == .stylesheet, let theme = installed.theme,
          let fileURL = installed.fileURL(in: ApplicationEnvironment.documentsDirectory),
          FileManager.default.fileExists(atPath: fileURL.path) else {
      return []
    }

    return [false, true].compactMap { isDark in
      guard theme.colorScheme == .both || theme.colorScheme == (isDark ? .dark : .light) else {
        return nil
      }

      let base = isDark ? GitHubDark : GitHubLight
      let pattern = colorPattern(
        theme.colorPatterns,
        colorScheme: theme.colorScheme,
        isDark: isDark
      ) ?? base.colorPattern

      return Self(
        isDark: isDark,
        editorTheme: base.editorTheme,
        windowBackground: NSColor(hexCode: UInt32(pattern[0].dropFirst(), radix: 16) ?? 0),
        colorPattern: pattern,
        prefersTintedColors: true,
        cssTheme: CssTheme(
          id: installed.id,
          name: theme.name.hasSuffix(" Theme") ? String(theme.name.dropLast(" Theme".count)) : theme.name,
          fileURL: fileURL
        )
      )
    }
  }

  static func colorPattern(
    _ patterns: [String]?,
    colorScheme: ExtensionEntry.ColorScheme?,
    isDark: Bool
  ) -> [String]? {
    guard let patterns, !patterns.isEmpty else {
      return nil
    }

    let index = colorScheme == .both && isDark && patterns.count >= 2 ? 1 : 0
    let colors = patterns[index]
      .split(separator: ",")
      .map { $0.trimmingCharacters(in: .whitespaces) }
      .filter { !$0.isEmpty }
      .map { color in
        color.hasPrefix("#") && color.count == 4
          ? "#" + color.dropFirst().map { String(repeating: String($0), count: 2) }.joined()
          : color
      }

    guard !colors.isEmpty,
          colors.allSatisfy({ $0.hasPrefix("#") && $0.count == 7 && UInt32($0.dropFirst(), radix: 16) != nil }) else {
      Logger.log(.error, "Invalid theme color pattern: \(patterns[index])")
      return nil
    }

    return colors
  }

  @MainActor
  static func selectInstalledCssTheme(_ installed: ExtensionConfig.Installed) {
    for theme in cssThemes(for: installed) {
      if theme.isDark {
        AppPreferences.Editor.darkTheme = theme.selectionName
      } else {
        AppPreferences.Editor.lightTheme = theme.selectionName
      }
    }
  }

  @MainActor
  static func selectMigratedCssThemes(
    pendingIDs: Set<String>,
    installed: [ExtensionConfig.Installed] = ExtensionConfig.installed
  ) {
    for theme in installed where pendingIDs.contains(theme.id) && theme.enabled != false {
      selectInstalledCssTheme(theme)
    }
  }

  @MainActor
  static func deselectCssTheme(id: String) {
    let names = [false, true].map { cssThemeSelectionName(id: id, isDark: $0) }
    if names.contains(AppPreferences.Editor.lightTheme) {
      AppPreferences.Editor.lightTheme = GitHubLight.selectionName
    }

    if names.contains(AppPreferences.Editor.darkTheme) {
      AppPreferences.Editor.darkTheme = GitHubDark.selectionName
    }
  }
}

// MARK: - Private

private extension AppTheme {
  static func cssThemeSelectionName(id: String, isDark: Bool) -> String {
    "$cssTheme:\(id):\(isDark ? "dark" : "light")"
  }
}
