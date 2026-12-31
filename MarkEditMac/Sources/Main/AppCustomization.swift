//
//  AppCustomization.swift
//  MarkEditMac
//
//  Created by cyan on 2/24/23.
//

import Foundation
import ExtensionCore
import MarkEditCore
import MarkEditKit
import Synchronization

/**
 Style sheet, script and config files to change the appearance and behavior of the app.

 Files are located at ~/Library/Containers/app.cyan.markedit/Data/Documents/
 */
struct AppCustomization {
  enum FileType {
    case editorStyle
    case stylesDirectory
    case editorScript
    case scriptsDirectory
    case debugDirectory
    case pandoc
    case statisticsRules
    case settings
    case languageOverride
    case extensions

    var fileName: String {
      switch self {
      case .editorStyle: return "editor.css"
      case .stylesDirectory: return "styles"
      case .editorScript: return "editor.js"
      case .scriptsDirectory: return "scripts"
      case .debugDirectory: return "debug"
      case .pandoc: return "pandoc.yaml"
      case .statisticsRules: return "statistics-rules.json"
      case .settings: return "settings.json"
      case .languageOverride: return "user.markeditlang"
      case .extensions: return "extensions.json"
      }
    }

    var isDirectory: Bool {
      switch self {
      case .stylesDirectory, .scriptsDirectory, .debugDirectory: return true
      default: return false
      }
    }
  }

  static let editorStyle = Self(fileType: .editorStyle)
  static let stylesDirectory = Self(fileType: .stylesDirectory)
  static let editorScript = Self(fileType: .editorScript)
  static let scriptsDirectory = Self(fileType: .scriptsDirectory)
  static let debugDirectory = Self(fileType: .debugDirectory)
  static let pandoc = Self(fileType: .pandoc)
  static let statisticsRules = Self(fileType: .statisticsRules)
  static let settings = Self(fileType: .settings)
  static let languageOverride = Self(fileType: .languageOverride)
  static let extensions = Self(fileType: .extensions)

  static func createFiles() {
    editorStyle.createFile()
    stylesDirectory.createFile()
    editorScript.createFile()
    scriptsDirectory.createFile()
    pandoc.createFile("from: gfm\nstandalone: true\npdf-engine: context\n")
    statisticsRules.createFile("[]")
    settings.createFile(AppRuntimeConfig.defaultContents)
    extensions.createFile(ExtensionConfig.defaultContents)

    if AppRuntimeConfig.disableDebugFiles {
      try? FileManager.default.removeItem(at: debugDirectory.fileURL)
    } else {
      debugDirectory.createFile()
    }
  }

  var fileURL: URL {
    let url = ApplicationEnvironment.documentsDirectory.appending(
      path: fileType.fileName,
      directoryHint: fileType.isDirectory ? .isDirectory : .notDirectory
    )

    // Installing a pack must only replace the file in MarkEdit's Documents folder
    return fileType == .languageOverride ? url : url.resolvingSymbolicLink
  }

  var fileContents: String {
    createContents(url: fileURL) ?? ""
  }

  static func userStyles(installed: [ExtensionConfig.Installed]) -> [String] {
    guard !isSafeMode else {
      return []
    }

    let customizations = installed.filter { !$0.isCssTheme }
    return enabledFiles(of: .stylesheet, in: customizations).compactMap {
      stylesDirectory.createContents(url: $0.url)
    } + [editorStyle.fileContents]
  }

  static func userStyles(for theme: AppTheme) -> String {
    guard !isSafeMode, let url = theme.cssTheme?.fileURL else {
      return ""
    }

    do {
      return try String(contentsOf: url, encoding: .utf8)
    } catch {
      Logger.log(.error, "Unable to load CSS theme \(url.lastPathComponent): \(error)")
      return ""
    }
  }

  static func userScripts(
    installed: [ExtensionConfig.Installed] = ExtensionConfig.installed
  ) -> [(id: String, path: String, source: String)] {
    guard !isSafeMode else {
      return []
    }

    let scripts = enabledFiles(of: .script, in: installed) + [
      (id: "local:editor.js", url: editorScript.fileURL),
    ]

    return scripts.compactMap { script in
      guard let source = editorScript.createContents(url: script.url) else {
        return nil
      }

      return (
        script.id,
        script.url.path(percentEncoded: false),
        source
      )
    }
  }

  static func prepareExtensionsForLaunch() {
    let index = ExtensionRegistry.cachedIndex
    let icons = ScriptMenuIcons(index: index)
    menuIcons.withLock { $0 = icons }
    ExtensionConfig.reconcileInstalled(
      registry: index,
      retiringLegacyScripts: true
    )
  }

  static var scriptMenuIcons: ScriptMenuIcons {
    menuIcons.withLock { $0 }
  }

  struct ScriptMenuIcons: Sendable {
    private let names: [String: String]

    init(index: ExtensionIndex?) {
      let entries = index?.extensions ?? []
      names = Dictionary(entries.map { ($0.id, $0.icon) }) { first, _ in first }
        .compactMapValues { $0 }
    }

    func icon(for id: String, installed: [ExtensionConfig.Installed]) -> String {
      if let icon = names[id] {
        return icon
      }

      let isLocal = installed.first { $0.id == id }?.version == nil
      return isLocal ? Icons.wrenchAndScrewdriver : Icons.puzzlepieceExtension
    }
  }

  // MARK: - Private

  private static let menuIcons = Mutex(ScriptMenuIcons(index: nil))
  private let fileType: FileType

  private init(fileType: FileType) {
    self.fileType = fileType
  }

  @discardableResult
  private func createFile(_ contents: String = "") -> Bool {
    guard !FileManager.default.fileExists(atPath: fileURL.path) else {
      return false
    }

    if fileType.isDirectory {
      try? FileManager.default.createDirectory(at: fileURL, withIntermediateDirectories: true)
    } else {
      try? contents.toData()?.write(to: fileURL)
    }

    return true
  }

  private func createContents(url: URL) -> String? {
    guard let contents = (try? Data(contentsOf: url))?.toString(), !contents.isEmpty else {
      return nil
    }

    switch fileType {
    case .editorScript, .scriptsDirectory:
      return EditorUserAsset.script(for: url, contents: contents)
    case .editorStyle, .stylesDirectory:
      return EditorUserAsset.style(for: url, contents: contents)
    default:
      return contents
    }
  }

  private static func enabledFiles(
    of fileType: ExtensionConfig.FileType,
    in installed: [ExtensionConfig.Installed]
  ) -> [(id: String, url: URL)] {
    installed.compactMap { entry in
      guard entry.enabled != false else {
        return nil
      }

      let documents = ApplicationEnvironment.documentsDirectory
      let url: URL? = if fileType == .script, entry.legacyScript != nil {
        entry.legacyScriptURL(in: documents)
      } else if entry.fileType == fileType {
        entry.fileURL(in: documents)
      } else {
        nil
      }

      guard let url else {
        return nil
      }

      return (entry.id, url.resolvingSymbolicLink)
    }
  }
}

// MARK: - Safe Mode

extension AppCustomization {
  private static let safeModeKey = "launch-safe-mode"

  static let isSafeMode: Bool = {
    let enabled = ApplicationEnvironment.preferences.bool(forKey: safeModeKey)
    ApplicationEnvironment.preferences.removeObject(forKey: safeModeKey)
    return enabled
  }()

  static func requestSafeMode() {
    ApplicationEnvironment.preferences.set(true, forKey: safeModeKey)
  }

  static func cancelSafeMode() {
    ApplicationEnvironment.preferences.removeObject(forKey: safeModeKey)
  }
}
