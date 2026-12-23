//
//  AppIntent+Extension.swift
//  MarkEditMac
//
//  Created by cyan on 3/10/23.
//

import AppIntents
import AppKit

extension AppIntent {
  /// Returns the current active editor, or nil if not applicable.
  @MainActor var currentEditor: EditorViewController? {
    // An empty folder or Quick Look preview must not target a document behind it
    if let window = NSApp.orderedWindows.first(where: { $0 is EditorWindow }) {
      return window.activeEditor
    }

    return NSApp.currentEditor
  }
}
