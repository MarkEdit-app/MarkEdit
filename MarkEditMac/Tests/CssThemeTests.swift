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
    _ = try await editor.bridge.core.resetEditor(text: "Keep this text", selectionRange: nil, documentChanged: true)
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
    theme: ExtensionConfig.Theme? = nil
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
      theme: theme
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
