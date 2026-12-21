//
//  CssThemeTests.swift
//
//  Created by cyan on 12/1/26.
//

import AppKit
import MarkEditKit
import XCTest
@testable import ExtensionCore
@testable import MarkEdit

@MainActor
final class CssThemeTests: XCTestCase {
  func testRegistryThemesAndAppearanceSelection() throws {
    let bothEntry = entry(id: "both", scheme: .both)
    let darkEntry = entry(id: "dark", scheme: .dark)
    let both = try stylesheet(id: "both", css: "/* registered */", enabled: false, theme: .init(entry: bothEntry))
    let dark = try stylesheet(id: "dark", css: "/* registered */", theme: .init(entry: darkEntry))
    let local = try stylesheet(id: "local", css: "/* local customization */")
    let legacy = ExtensionConfig.Installed(
      id: "legacy", version: "1", url: nil, sha256: nil, file: both.file, enabled: true, installDate: nil
    )

    let installed = [both, dark, local]
    let themes = AppTheme.installedCssThemes(installed: installed)
    XCTAssertEqual(themes.map { $0.cssTheme?.id }, ["both", "both", "dark"])

    let lightTheme = try XCTUnwrap(themes.first)
    let bothDarkTheme = try XCTUnwrap(themes.first { $0.isDark })
    let darkTheme = try XCTUnwrap(themes.last)

    let styles = AppCustomization.userStyles(installed: installed + [legacy]).joined()
    XCTAssertTrue(styles.contains("local customization"))
    XCTAssertFalse(styles.contains("registered"))

    let beforeRegistration = ExtensionConfig.Installed(
      id: both.id, version: nil, url: nil, sha256: nil, file: both.file, enabled: true, installDate: nil
    )

    XCTAssertFalse(ExtensionInstaller.requiresRelaunch(for: both, replacing: nil))
    XCTAssertTrue(ExtensionInstaller.requiresRelaunch(for: both, replacing: beforeRegistration))

    let originalLight = AppPreferences.Editor.lightTheme
    let originalDark = AppPreferences.Editor.darkTheme
    defer {
      AppPreferences.Editor.lightTheme = originalLight
      AppPreferences.Editor.darkTheme = originalDark
    }

    let legacyScript = AppCustomization.scriptsDirectory.fileURL.appending(path: "\(UUID().uuidString).js")
    try Data("/* legacy theme */".utf8).write(to: legacyScript)
    addTeardownBlock { try FileManager.default.removeItem(at: legacyScript) }

    let migrated = ExtensionConfig.Installed(
      id: both.id,
      version: "1",
      url: nil,
      sha256: nil,
      file: both.file,
      enabled: false,
      installDate: nil,
      theme: both.theme,
      legacyScript: legacyScript.lastPathComponent
    )

    XCTAssertTrue(AppTheme.cssThemes(for: migrated).isEmpty)
    XCTAssertFalse(AppCustomization.userStyles(installed: [migrated]).joined().contains("registered"))

    for record in [migrated, migrated.settingEnabled(true)] {
      XCTAssertTrue(ExtensionInstaller.requiresRelaunch(for: record, replacing: nil))
      AppTheme.selectInstalledCssTheme(record)

      XCTAssertEqual(AppPreferences.Editor.lightTheme, originalLight)
      XCTAssertEqual(AppPreferences.Editor.darkTheme, originalDark)

      let scripts = AppCustomization.userScripts(installed: [record])
      XCTAssertEqual(scripts.contains { $0.id == record.id }, record.enabled != false)
    }

    AppTheme.selectInstalledCssTheme(both)
    XCTAssertEqual(AppPreferences.Editor.lightTheme, lightTheme.selectionName)
    XCTAssertEqual(AppPreferences.Editor.darkTheme, bothDarkTheme.selectionName)

    AppTheme.selectInstalledCssTheme(dark)
    XCTAssertEqual(AppPreferences.Editor.lightTheme, lightTheme.selectionName)
    XCTAssertEqual(AppPreferences.Editor.darkTheme, darkTheme.selectionName)

    AppTheme.deselectCssTheme(id: dark.id)
    XCTAssertEqual(AppPreferences.Editor.lightTheme, lightTheme.selectionName)
    XCTAssertEqual(AppPreferences.Editor.darkTheme, AppTheme.GitHubDark.selectionName)
  }

  func testManagerUsesCssReleaseAndTracksPendingRetirement() throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: "CssThemeManager-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let originalDocuments = ExtensionEnvironment.documentsDirectory
    let originalCaches = ExtensionEnvironment.cachesDirectory

    ExtensionEnvironment.documentsDirectory = directory
    ExtensionEnvironment.cachesDirectory = directory
    defer {
      ExtensionEnvironment.documentsDirectory = originalDocuments
      ExtensionEnvironment.cachesDirectory = originalCaches
    }

    addTeardownBlock {
      try FileManager.default.removeItem(at: directory)
    }

    let theme = ExtensionEntry(
      id: "palette",
      name: "Palette",
      description: "",
      author: "",
      homepage: "",
      category: .theme,
      colorScheme: .both,
      colorPatterns: nil,
      featured: nil,
      latest: .init(version: "2", url: "https://example.com/palette.js", sha256: "", minAppVersion: nil, notes: "JS notes"),
      latestCss: .init(
        version: "1",
        url: "https://github.com/example/palette/releases/download/v1/palette.css",
        sha256: "",
        minAppVersion: nil,
        notes: nil
      )
    )

    let cache = ExtensionEnvironment.indexCacheDirectory
    try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
    try JSONEncoder().encode(ExtensionIndex(schemaVersion: 1, extensions: [theme]))
      .write(to: cache.appending(path: "index.json"))
    let script = ExtensionConfig.Installed(
      id: theme.id, version: "2", url: nil, sha256: nil, file: "Palette.js", enabled: true, installDate: nil
    )

    XCTAssertTrue(ExtensionConfig.upsertInstalled(script))
    let model = ExtensionsModel()
    model.primeFromCache()
    model.mode = .themes

    XCTAssertEqual(model.items.first?.version, "1")
    model.mode = .installed

    let item = try XCTUnwrap(model.items.first)
    XCTAssertEqual(item.updateVersion, "1")
    XCTAssertEqual(item.version, "2")
    XCTAssertEqual(item.latestReleaseURL?.absoluteString, "https://github.com/example/palette/releases/tag/v1")
    XCTAssertNil(item.updateNotes)
    XCTAssertNil(item.updateSummary)
    XCTAssertFalse(model.pendingRelaunch)

    let migrated = ExtensionConfig.Installed(
      id: theme.id,
      version: "1",
      url: nil,
      sha256: nil,
      file: "palette.css",
      enabled: true,
      installDate: nil,
      theme: .init(entry: theme),
      legacyScript: script.file
    )

    XCTAssertTrue(ExtensionConfig.upsertInstalled(migrated))
    model.primeFromCache()

    XCTAssertTrue(model.pendingRelaunch)
    XCTAssertNil(model.items.first?.updateVersion)
  }

  func testRetiredThemesSelectInInstalledOrder() throws {
    let first = try stylesheet(id: "first", css: "/* first */", theme: .init(entry: entry(id: "first", scheme: .both)))
    let dark = try stylesheet(id: "dark", css: "/* dark */", theme: .init(entry: entry(id: "dark", scheme: .dark)))
    let disabled = try stylesheet(
      id: "disabled", css: "/* disabled */", enabled: false, theme: .init(entry: entry(id: "disabled", scheme: .both))
    )

    let unchanged = try stylesheet(
      id: "unchanged", css: "/* existing */", theme: .init(entry: entry(id: "unchanged", scheme: .both))
    )

    let pending = try stylesheet(
      id: "pending",
      css: "/* not retired */",
      theme: .init(entry: entry(id: "pending", scheme: .both)),
      legacyScript: "pending.js"
    )

    let originalLight = AppPreferences.Editor.lightTheme
    let originalDark = AppPreferences.Editor.darkTheme
    defer {
      AppPreferences.Editor.lightTheme = originalLight
      AppPreferences.Editor.darkTheme = originalDark
    }

    let installed = [first, dark, disabled, unchanged, pending]
    AppTheme.selectMigratedCssThemes(pendingIDs: [first.id, dark.id, disabled.id, pending.id], installed: installed)
    XCTAssertEqual(AppPreferences.Editor.lightTheme, AppTheme.cssThemes(for: first).first?.selectionName)
    XCTAssertEqual(AppPreferences.Editor.darkTheme, AppTheme.cssThemes(for: dark).first?.selectionName)

    AppTheme.selectInstalledCssTheme(unchanged)
    AppTheme.selectMigratedCssThemes(pendingIDs: [], installed: installed)
    XCTAssertEqual(AppPreferences.Editor.lightTheme, AppTheme.cssThemes(for: unchanged).first?.selectionName)
    XCTAssertEqual(AppPreferences.Editor.darkTheme, AppTheme.cssThemes(for: unchanged).last?.selectionName)
  }

  func testLiveSwitchingPreservesContentAndPersonalCSS() async throws {
    let record = try stylesheet(
      id: "theme",
      css: """
      .cm-editor {
        font-size: 31px;
        --markedit-editor-color: rgb(11, 22, 33);
        --markedit-editor-background-color: rgb(200, 201, 202);
      }
      @media (prefers-color-scheme: dark) {
        .cm-editor { --markedit-editor-color: rgb(44, 55, 66); }
      }
      """,
      theme: .init(entry: entry(id: "theme", scheme: .both))
    )

    let themes = AppTheme.cssThemes(for: record)
    let light = try XCTUnwrap(themes.first)
    let dark = try XCTUnwrap(themes.last)
    let originalDocuments = ExtensionEnvironment.documentsDirectory
    let originalStyle = try Data(contentsOf: AppCustomization.editorStyle.fileURL)
    ExtensionEnvironment.documentsDirectory = ApplicationEnvironment.documentsDirectory

    defer {
      ExtensionEnvironment.documentsDirectory = originalDocuments
      do {
        try originalStyle.write(to: AppCustomization.editorStyle.fileURL)
      } catch {
        XCTFail("Unable to restore test stylesheet: \(error)")
      }
    }

    try Data(".cm-editor { --markedit-editor-background-color: rgb(1, 2, 3); }".utf8)
      .write(to: AppCustomization.editorStyle.fileURL)

    let editor = EditorViewController()
    editor.setTheme(light, animated: true)
    editor.setTheme(dark, animated: true)

    let window = NSWindow(
      contentRect: CGRect(x: 0, y: 0, width: 640, height: 480),
      styleMask: [.titled],
      backing: .buffered,
      defer: false
    )

    window.isReleasedWhenClosed = false
    window.contentView = editor.view
    window.orderFront(nil)
    defer { window.close() }

    let deadline = ContinuousClock.now + .seconds(10)
    while !editor.hasFinishedLoading, ContinuousClock.now < deadline {
      try await Task.sleep(for: .milliseconds(10))
    }

    XCTAssertTrue(editor.hasFinishedLoading)
    _ = try await editor.bridge.core.resetEditor(text: "Keep this text", selectionRange: nil, documentChanged: true, focus: true)
    try await checkColor("rgb(44, 55, 66)", editor: editor)

    let matchesFont = try await editor.webView.evaluateJavaScript(
      "getComputedStyle(window.editor.dom).fontSize === window.config.fontSize + 'px'"
    )

    // Raw rules retain their startup precedence after a live switch
    XCTAssertEqual(matchesFont as? Bool, true)

    editor.setTheme(.GitHubLight)
    let originalColor = try await editor.webView.evaluateJavaScript("getComputedStyle(window.editor.dom).color")
    let baseColor = try XCTUnwrap(originalColor as? String)

    for (theme, color) in [(light, "rgb(11, 22, 33)"), (dark, "rgb(44, 55, 66)"), (.GitHubLight, baseColor)] {
      editor.setTheme(theme)
      try await checkColor(color, editor: editor)
    }

    let content = try await editor.webView.evaluateJavaScript("window.editor.state.doc.toString()")
    XCTAssertEqual(content as? String, "Keep this text")
  }
}

// MARK: - Private

private extension CssThemeTests {
  func checkColor(_ expected: String, editor: EditorViewController) async throws {
    var color: String?
    let deadline = ContinuousClock.now + .seconds(5)
    repeat {
      color = try await editor.webView.evaluateJavaScript("getComputedStyle(window.editor.dom).color") as? String
      if color == expected {
        break
      }

      try await Task.sleep(for: .milliseconds(20))
    } while ContinuousClock.now < deadline

    XCTAssertEqual(color, expected)
    let background = try await editor.webView.evaluateJavaScript("getComputedStyle(window.editor.dom).backgroundColor")
    XCTAssertEqual(background as? String, "rgb(1, 2, 3)")
  }

  func stylesheet(
    id: String,
    css: String,
    enabled: Bool = true,
    theme: ExtensionConfig.Theme? = nil,
    legacyScript: String? = nil
  ) throws -> ExtensionConfig.Installed {
    AppCustomization.createFiles()

    let url = AppCustomization.stylesDirectory.fileURL.appending(path: "\(UUID().uuidString).css")
    try Data(css.utf8).write(to: url)
    addTeardownBlock { try FileManager.default.removeItem(at: url) }

    return .init(
      id: id,
      version: nil,
      url: nil,
      sha256: nil,
      file: url.lastPathComponent,
      enabled: enabled,
      installDate: nil,
      theme: theme,
      legacyScript: legacyScript
    )
  }

  func entry(id: String, scheme: ExtensionEntry.ColorScheme) -> ExtensionEntry {
    ExtensionEntry(
      id: id,
      name: "\(id) Theme",
      description: "",
      author: "Test",
      homepage: "https://example.com",
      category: .theme,
      colorScheme: scheme,
      colorPatterns: nil,
      featured: nil,
      latest: .init(
        version: "1",
        url: "https://example.com/\(id).css",
        sha256: "",
        minAppVersion: nil,
        notes: nil
      )
    )
  }
}
