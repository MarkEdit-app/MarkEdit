//
//  AppPreferences.swift
//  MarkEditMac
//
//  Created by cyan on 12/25/22.
//

import AppKit
import AppKitExtensions
import UniformTypeIdentifiers
import MarkEditCore
import MarkEditKit
import FontPicker

/**
 UserDefaults wrapper with handy getters and setters.
 */
enum AppPreferences {
  enum General {
    @Storage(key: "general.appearance", defaultValue: .system)
    static var appearance: Appearance

    @Storage(key: "general.new-window-behavior", defaultValue: .openDocument)
    static var newWindowBehavior: NewWindowBehavior

    @Storage(key: "general.new-filename-extension", defaultValue: .md)
    static var newFilenameExtension: NewFilenameExtension

    @Storage(key: "general.default-text-encoding", defaultValue: .utf8)
    static var defaultTextEncoding: EditorTextEncoding

    @Storage(key: "general.show-hidden-files", defaultValue: false)
    static var showHiddenFiles: Bool {
      didSet {
        performWindowUpdates {
          ($0.contentViewController as? WorkspaceViewController)?.refresh()
        }
      }
    }

    @Storage(key: "general.has-used-quick-search", defaultValue: false)
    static var hasUsedQuickSearch: Bool

    @Storage(key: "general.default-line-endings", defaultValue: .lf)
    static var defaultLineEndings: LineEndings {
      didSet {
        performUpdates { $0.setDefaultLineBreak(defaultLineEndings.characters) }
      }
    }

    /**
     Bookmark data used to access files outside the app sandbox.

     Due to historical issues, this can be either a file bookmark, or an array of file bookmarks.
     */
    @Storage(key: "general.granted-folder-bookmark", defaultValue: nil)
    static var fileBookmarks: Data?

    static var quitAlwaysKeepsWindows: Bool {
      get {
        ApplicationEnvironment.preferences.bool(forKey: NSQuitAlwaysKeepsWindows)
      }
      set {
        ApplicationEnvironment.preferences.set(newValue, forKey: NSQuitAlwaysKeepsWindows)
      }
    }
  }

  enum Editor {
    @Storage(key: "editor.light-theme", defaultValue: AppTheme.GitHubLight.editorTheme)
    static var lightTheme: String {
      didSet {
        Task { @MainActor in
          AppTheme.current.updateAppearance(animateChanges: true)
        }
      }
    }

    @Storage(key: "editor.dark-theme", defaultValue: AppTheme.GitHubDark.editorTheme)
    static var darkTheme: String {
      didSet {
        Task { @MainActor in
          AppTheme.current.updateAppearance(animateChanges: true)
        }
      }
    }

    @Storage(key: "editor.font-style", defaultValue: .systemMono)
    static var fontStyle: FontStyle {
      didSet {
        performUpdates { $0.setFontFace(fontStyle.webFontFace) }
      }
    }

    @Storage(key: "editor.font-size", defaultValue: FontPicker.defaultFontSize)
    static var fontSize: Double {
      didSet {
        performUpdates { $0.setFontSize(fontSize) }
      }
    }

    @Storage(key: "editor.show-line-numbers", defaultValue: true)
    static var showLineNumbers: Bool {
      didSet {
        performUpdates { $0.setShowLineNumbers(enabled: showLineNumbers) }
      }
    }

    @Storage(key: "editor.show-active-line-indicator", defaultValue: true)
    static var showActiveLineIndicator: Bool {
      didSet {
        performUpdates { $0.setShowActiveLineIndicator(enabled: showActiveLineIndicator) }
      }
    }

    @Storage(key: "editor.show-selection-status", defaultValue: true)
    static var showSelectionStatus: Bool {
      didSet {
        performUpdates { $0.setShowSelectionStatus(enabled: showSelectionStatus) }
      }
    }

    @Storage(key: "editor.invisibles-behavior", defaultValue: .selection)
    static var invisiblesBehavior: EditorInvisiblesBehavior {
      didSet {
        performUpdates { $0.setInvisiblesBehavior(behavior: invisiblesBehavior) }
      }
    }

    @Storage(key: "editor.typewriter-mode", defaultValue: false)
    static var typewriterMode: Bool {
      didSet {
        performUpdates { $0.setTypewriterMode(enabled: typewriterMode) }
      }
    }

    @Storage(key: "editor.focus-mode", defaultValue: false)
    static var focusMode: Bool {
      didSet {
        performUpdates { $0.setFocusMode(enabled: focusMode) }
      }
    }

    @Storage(key: "editor.line-wrapping", defaultValue: true)
    static var lineWrapping: Bool {
      didSet {
        performUpdates { $0.setLineWrapping(enabled: lineWrapping) }
      }
    }

    @Storage(key: "editor.line-height", defaultValue: .normal)
    static var lineHeight: LineHeight {
      didSet {
        performUpdates { $0.setLineHeight(lineHeight.multiplier) }
      }
    }

    @Storage(key: "editor.tab-key-behavior", defaultValue: .insertTab)
    static var tabKeyBehavior: TabKeyBehavior {
      didSet {
        performUpdates { $0.setTabKeyBehavior(tabKeyBehavior) }
      }
    }

    @Storage(key: "editor.indent-unit", defaultValue: .twoSpaces)
    static var indentUnit: IndentUnit {
      didSet {
        performUpdates { $0.setIndentUnit(indentUnit) }
      }
    }

    static var smartQuotesEnabled: Bool {
      guard ApplicationEnvironment.preferences.object(forKey: WKAutomaticQuoteSubstitutionEnabled) != nil else {
        return NSSpellChecker.isAutomaticQuoteSubstitutionEnabled
      }

      return ApplicationEnvironment.preferences.bool(forKey: WKAutomaticQuoteSubstitutionEnabled)
    }

    static func smartQuotesOptionToggled() {
      performUpdates { $0.setSmartQuotesEnabled(enabled: smartQuotesEnabled) }
    }
  }

  enum Assistant {
    @Storage(key: "assistant.insert-final-newline", defaultValue: false)
    static var insertFinalNewline: Bool

    @Storage(key: "assistant.trim-trailing-whitespace", defaultValue: false)
    static var trimTrailingWhitespace: Bool

    @Storage(key: "assistant.words-in-document", defaultValue: true)
    static var wordsInDocument: Bool {
      didSet {
        performUpdates { $0.setCompleteFromDocument(enabled: wordsInDocument) }
      }
    }

    @Storage(key: "assistant.standard-words", defaultValue: true)
    static var standardWords: Bool

    @Storage(key: "assistant.guessed-words", defaultValue: false)
    static var guessedWords: Bool

    @Storage(key: "assistant.inline-predictions", defaultValue: true)
    static var inlinePredictions: Bool {
      didSet {
        Task { @MainActor in
          NSSpellChecker.InlineCompletion.spellCheckerEnabled = inlinePredictions
          performUpdates { $0.setInlinePredictions(enabled: inlinePredictions) }
        }
      }
    }

    @Storage(key: "assistant.suggest-while-typing", defaultValue: false)
    static var suggestWhileTyping: Bool {
      didSet {
        performUpdates { $0.setSuggestWhileTyping(enabled: suggestWhileTyping) }
      }
    }
  }

  enum Search {
    @Storage(key: "search.case-sensitive", defaultValue: false)
    static var caseSensitive: Bool

    @Storage(key: "search.diacritic-insensitive", defaultValue: false)
    static var diacriticInsensitive: Bool

    @Storage(key: "search.whole-word", defaultValue: false)
    static var wholeWord: Bool

    @Storage(key: "search.literal-search", defaultValue: false)
    static var literalSearch: Bool

    @Storage(key: "search.regular-expression", defaultValue: false)
    static var regularExpression: Bool
  }

  enum Window {
    @Storage(key: "window.introduced-toolbar-item-ids", defaultValue: [])
    static var introducedToolbarItemIDs: Set<String>

    @Storage(key: "window.extension-toolbar-cache", defaultValue: [:])
    static var extensionToolbarCache: [String: ToolbarItemDefaults]

    @Storage(key: "window.toolbar-mode", defaultValue: .normal)
    static var toolbarMode: ToolbarMode {
      didSet {
        performWindowUpdates { $0.toolbarMode = toolbarMode }
      }
    }

    @Storage(key: "window.tabbing-mode", defaultValue: .automatic)
    static var tabbingMode: NSWindow.TabbingMode {
      didSet {
        performWindowUpdates { $0.tabbingMode = tabbingMode }
      }
    }

    @Storage(key: "window.reduce-transparency", defaultValue: false)
    static var reduceTransparency: Bool {
      didSet {
        performWindowUpdates { window in
          window.reduceTransparency = AppDesign.reduceTransparency
          window.activeEditor?.updateWindowColors(.current)
        }
      }
    }
  }

  enum Updater {
    @Storage(key: "updater.skipped-versions", defaultValue: Set())
    static var skippedVersions: Set<String>

    @Storage(key: "updater.completely-disabled", defaultValue: false)
    static var completelyDisabled: Bool

    @Storage(key: "updater.staged-update-path", defaultValue: nil)
    static var stagedUpdatePath: String?

    @Storage(key: "updater.staged-update-version", defaultValue: nil)
    static var stagedUpdateVersion: String?

    @Storage(key: "updater.staged-update-notes", defaultValue: nil)
    static var stagedUpdateNotes: String?

    @Storage(key: "updater.unapplied-update-version", defaultValue: nil)
    static var unappliedUpdateVersion: String?
  }

  enum Extensions {
    @Storage(key: "extensions.window-has-been-opened", defaultValue: false)
    static var windowHasBeenOpened: Bool
  }
}

extension FontStyle {
  var webFontFace: WebFontFace {
    WebFontFace(family: cssFontFamily, weight: cssFontWeight, style: cssFontStyle)
  }
}

extension AppPreferences {
  static func editorConfig(
    theme: String,
    layoutDirection: NSUserInterfaceLayoutDirection,
    userStyles: String? = nil,
    showPreviewButton: Bool
  ) -> EditorConfig {
    EditorConfig(
      host: .mainApp,
      text: "",
      fontFace: Editor.fontStyle.webFontFace,
      invisiblesBehavior: {
      #if DEBUG
        if ProcessInfo.processInfo.environment["DEBUG_TAKING_SCREENSHOTS"] == "YES" {
          return .always
        } else {
          return Editor.invisiblesBehavior
        }
      #else
        return Editor.invisiblesBehavior
      #endif
      }(),
      tabKeyBehavior: Editor.tabKeyBehavior.rawValue,
      localizable: EditorLocalizable.main,
      userStyles: userStyles,
      showPreviewButton: showPreviewButton,
      completeFromDocument: Assistant.wordsInDocument,
      autoCharacterPairs: AppRuntimeConfig.autoCharacterPairs,
      indentBehavior: AppRuntimeConfig.indentBehavior,
      undoGroupingInterval: AppRuntimeConfig.undoGroupingInterval,
      headerFontSizeDiffs: AppRuntimeConfig.headerFontSizeDiffs,
      visibleWhitespaceCharacter: AppRuntimeConfig.visibleWhitespaceCharacter,
      visibleLineBreakCharacter: AppRuntimeConfig.visibleLineBreakCharacter,
      searchNormalizers: AppRuntimeConfig.searchNormalizers,
      theme: theme,
      fontSize: Editor.fontSize,
      showLineNumbers: Editor.showLineNumbers,
      showActiveLineIndicator: Editor.showActiveLineIndicator,
      readOnlyMode: false,
      typewriterMode: Editor.typewriterMode,
      focusMode: Editor.focusMode,
      lineWrapping: Editor.lineWrapping,
      lineHeight: Editor.lineHeight.multiplier,
      suggestWhileTyping: Assistant.suggestWhileTyping,
      standardDirectories: URL.standardDirectories,
      runtimeInfo: RuntimeInfo(
        appVersion: Bundle.main.shortVersionString,
        appBuild: Bundle.main.bundleVersion ?? "1",
        osVersion: ProcessInfo.processInfo.semanticOSVer,
        webkitVersion: Bundle.webkitBundle?.bundleVersion ?? "",
        layoutDirection: layoutDirection == .rightToLeft ? .rtl : .ltr
      ),
      defaultLineBreak: General.defaultLineEndings.characters,
      indentUnit: Editor.indentUnit.characters,
      smartQuotesEnabled: Editor.smartQuotesEnabled
    )
  }
}

extension AppPreferences.Window {
  struct CodableColor: Codable {
    let hex: UInt32
    let alpha: Double

    var nsColor: NSColor {
      NSColor(hexCode: hex, alpha: alpha)
    }
  }

  @Storage(key: "window.light-background-color", defaultValue: nil)
  private static var lightBackgroundColor: CodableColor?

  @Storage(key: "window.dark-background-color", defaultValue: nil)
  private static var darkBackgroundColor: CodableColor?

  @MainActor static var cachedBackgroundColor: CodableColor? {
    get {
      AppTheme.current.isDark ? darkBackgroundColor : lightBackgroundColor
    }
    set {
      if AppTheme.current.isDark {
        darkBackgroundColor = newValue
      } else {
        lightBackgroundColor = newValue
      }
    }
  }
}

// MARK: - Types

enum Appearance: String, CompactCodableEnum {
  case system
  case light
  case dark

  func resolved(with appearance: NSAppearance = NSApp.effectiveAppearance) -> NSAppearance? {
    switch self {
    case .system:
      return nil
    case .light:
      return NSAppearance(named: appearance.resolvedName(isDarkMode: false))
    case .dark:
      return NSAppearance(named: appearance.resolvedName(isDarkMode: true))
    }
  }
}

enum IndentUnit: String, CompactCodableEnum {
  case twoSpaces
  case fourSpaces
  case oneTab
  case twoTabs

  var characters: String {
    switch self {
    case .twoSpaces:
      return "  "
    case .fourSpaces:
      return "    "
    case .oneTab:
      return "\t"
    case .twoTabs:
      return "\t\t"
    }
  }
}

enum LineHeight: String, CompactCodableEnum {
  case tight
  case normal
  case relaxed

  var multiplier: Double {
    switch self {
    case .tight:
      return 1.2
    case .normal:
      return 1.5
    case .relaxed:
      return 1.8
    }
  }
}

enum NewWindowBehavior: String, CompactCodableEnum {
  case openDocument
  case newDocument
  case quickSearch
}

enum NewFilenameExtension: String, Codable, CaseIterable, Sendable {
  case md
  case markdown
  case txt

  /// Exported types, used as a key in `UTExportedTypeDeclarations` only.
  ///
  /// Markdown types are customized, like `app.markedit.*`, to avoid unpredictable association by the system.
  var exportedType: String {
    "app.markedit.\(rawValue)"
  }

  var uniformType: UTType {
    UTType(exportedType) ?? .plainText // public.plain-text
  }

  static func preferredExtension(for typeName: String) -> Self? {
    allCases.first { $0.exportedType == typeName }
  }
}

enum ToolbarMode: String, CompactCodableEnum {
  case normal
  case compact
  case hidden
}

extension NSWindow.TabbingMode: @retroactive Codable {}

// MARK: - Private

private extension AppPreferences {
  static func performUpdates(action: @escaping @MainActor (EditorViewController) -> Void) {
    Task { @MainActor in
      for editor in EditorPreloader.shared.viewControllers() {
        action(editor)
      }
    }
  }

  static func performWindowUpdates(action: @escaping @MainActor (EditorWindow) -> Void) {
    Task { @MainActor in
      for case let window as EditorWindow in NSApp.windows {
        action(window)
      }
    }
  }
}

@propertyWrapper
struct Storage<T: Codable> {
  private let key: String
  private let defaultValue: T

  init(key: String, defaultValue: T) {
    self.key = key
    self.defaultValue = defaultValue
  }

  var wrappedValue: T {
    get {
      guard let data = ApplicationEnvironment.preferences.object(forKey: key) as? Data else {
        return defaultValue
      }

      let value = try? Coders.decoder.decode(T.self, from: data)
      return value ?? defaultValue
    }
    set {
      let data = try? Coders.encoder.encode(newValue)
      ApplicationEnvironment.preferences.set(data, forKey: key)
    }
  }
}

private enum Coders {
  static let encoder = JSONEncoder()
  static let decoder = JSONDecoder()
}
