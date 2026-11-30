//
//  EditorViewController+Properties.swift
//  MarkEditMac
//
//  Created by cyan on 11/30/26.
//

import AppKit
import MarkEditKit

extension EditorViewController {
  var document: EditorDocument? {
    representedObject as? EditorDocument
  }

  var editorText: String? {
    get async {
      guard hasFinishedLoading else {
        return nil
      }

      return try? await bridge.core.getEditorText()
    }
  }

  var tableOfContents: [HeadingInfo]? {
    get async {
      guard hasFinishedLoading else {
        return nil
      }

      return try? await bridge.toc.getTableOfContents()
    }
  }

  var spellChecker: NSSpellChecker {
    NSSpellChecker.shared
  }

  var isFindPanelFirstResponder: Bool {
    guard findPanel.mode != .hidden else {
      return false
    }

    return findPanel.isFirstResponder || replacePanel.isFirstResponder
  }

  var isReadOnlyMode: Bool {
    get {
      document?.isReadOnlyMode ?? false
    }
    set {
      document?.isReadOnlyMode = newValue
    }
  }
}
