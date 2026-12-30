//
//  EditorViewController+Completion.swift
//  MarkEditMac
//
//  Created by cyan on 2/27/23.
//

import AppKit
import AppKitExtensions
import MarkEditCore
import MarkEditKit

extension EditorViewController {
  func requestCompletions(anchor: CompletionAnchor, words: [String], userInitiated: Bool) {
    guard let partialRange = anchor.partialWordRange else {
      Logger.log(.error, "Invalid word completion range")
      return cancelCompletion()
    }

    let prefix = anchor.prefix.isEmpty ? " " : anchor.prefix
    completionContext.fromIndex = anchor.replacementFrom
    completionContext.toIndex = anchor.replacementFrom + partialRange.length
    var completions = words

    document?.prepareSpellDocTag()
    let spellDocTag = document?.spellDocTag ?? 0

    // Explicitly do some harmless updates
    spellChecker.automaticallyIdentifiesLanguages = true
    spellChecker.updatePanels()

    if AppPreferences.Assistant.standardWords {
      completions.append(contentsOf: spellChecker.completions(
        forPartialWordRange: partialRange,
        in: anchor.lineText,
        language: nil,
        inSpellDocumentWithTag: spellDocTag
      ) ?? [])
    }

    if AppPreferences.Assistant.guessedWords {
      completions.append(contentsOf: spellChecker.guesses(
        forWordRange: partialRange,
        in: anchor.lineText,
        language: nil,
        inSpellDocumentWithTag: spellDocTag
      ) ?? [])

      // Misspelled correction as a guess
      if let correction = spellChecker.correction(
        forWordRange: partialRange,
        in: anchor.lineText,
        language: "",
        inSpellDocumentWithTag: spellDocTag
      ) {
        completions.append(correction)
      }
    }

    // If there is an exact match, always make it the first element
    if let index = completions.firstIndex(of: prefix), index > 0 {
      completions.insert(completions.remove(at: index), at: 0)
    }

    updateCompletionPanel(isVisible: !completions.isEmpty)
    updateCompletionPanel(completions: completions.deduplicated, query: prefix, caretRect: anchor.rect.cgRect)

    if userInitiated && completions.isEmpty {
      NSSound.beep()
    }
  }

  func commitCompletion(insert: String = "") {
    bridge.core.insertText(
      text: completionContext.selectedText + insert,
      from: completionContext.fromIndex,
      to: completionContext.toIndex
    )

    cancelCompletion()
  }

  func cancelCompletion() {
    updateCompletionPanel(isVisible: false)
  }
}

// MARK: - Panels

private extension EditorViewController {
  func updateCompletionPanel(isVisible: Bool) {
    let changed = completionContext.isPanelVisible != isVisible
    if isVisible {
      completionContext.appearance = view.effectiveAppearance
      completionContext.tintColor = transientTintColor(for: .current)
    }

    if completionContext.isPanelVisible != isVisible {
      completionContext.isPanelVisible = isVisible
    }

    if changed {
      bridge.completion.setState(panelVisible: isVisible)

      if isVisible {
        NSSpellChecker.shared.declineCorrectionIndicator(for: webView)
      }
    }
  }

  func updateCompletionPanel(completions: [String], query: String, caretRect: CGRect) {
    guard completionContext.isPanelVisible, let parentWindow = view.window else {
      return
    }

    completionContext.updateCompletions(
      completions,
      query: query,
      parentWindow: parentWindow,
      editorFrame: webView.convert(webView.bounds, to: nil),
      caretRect: caretRect.offsetBy(dx: 0, dy: contentRectOffset)
    )
  }
}
