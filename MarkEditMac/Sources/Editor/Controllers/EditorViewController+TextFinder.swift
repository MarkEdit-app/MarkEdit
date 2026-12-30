//
//  EditorViewController+TextFinder.swift
//  MarkEditMac
//
//  Created by cyan on 12/18/22.
//

import AppKit
import MarkEditKit

extension EditorViewController {
  func updateTextFinderMode(
    _ mode: EditorFindMode,
    searchTerm: String? = nil,
    explicitly: Bool = false,
    startsEditing: Bool = true
  ) {
    guard !hasUnfinishedAnimations else {
      return
    }

    if mode != .hidden {
      configureFieldEditor()
      removeFloatingUIElements()

      // Open the find panel with a query update from other apps
      if findPanel.mode == .hidden && nativeSearchQueryChanged {
        updateTextFinderQuery()
      }

      // When the user explicitly changes the mode to replace (from the find panel menu),
      // the focus should still be the find field.
      let textField = (mode == .replace && !explicitly) ? replacePanel.textField : findPanel.searchField
      textField.selectAll()

      if startsEditing && !textField.isFirstResponder(in: view.window) {
        textField.focusRingType = .none
        textField.startEditing(in: view.window)

        // Delay showing the focus ring to make the animation more natural
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
          textField.focusRingType = .default
          textField.startEditing(in: self.view.window, alwaysRefocus: true)
        }
      }
    }

    if let searchTerm {
      findPanel.searchField.stringValue = searchTerm
      if searchTerm.isEmpty {
        findPanel.updateResult(counter: .init(numberOfItems: 0, currentIndex: -1), emptyInput: true)
      }
    }

    let needsUpdate = {
      // From the find panel menu, the user explicitly wants to change the mode
      if explicitly {
        return findPanel.mode != mode
      }

      // If the target mode is find and the current mode is not hidden, we will also skip
      return findPanel.mode != mode && (mode != .find || findPanel.mode == .hidden)
    }()

    guard needsUpdate else {
      return
    }

    hasUnfinishedAnimations = true
    findPanel.mode = mode
    findPanel.resetMenu()

    // Move the focus back to editor
    if mode == .hidden {
      startTextEditing()
      bridge.search.setState(enabled: false)
    }

    // Unhide panels by checking the mode, see below for details about this UI trick
    if mode != .hidden {
      findPanel.isHidden = false
    }

    if mode == .replace {
      replacePanel.isHidden = false
    }

    // Animate layout changes
    NSAnimationContext.runAnimationGroup { context in
      context.duration = panelAnimationDuration
      findPanel.animator().alphaValue = mode == .hidden ? 0 : 1
      replacePanel.animator().alphaValue = mode == .replace ? 1 : 0
      layoutPanels(animated: true)
      layoutWebView(animated: true)
    } completionHandler: {
      self.hasUnfinishedAnimations = false

      // Must leverage isHidden to control the visibility,
      // because alpha = 0 still tracks mouse and visible to VoiceOver.
      if mode == .hidden {
        self.findPanel.isHidden = true
      }

      if mode != .replace {
        self.replacePanel.isHidden = true
      }
    }
  }

  /**
   Move the focus between two text fields in search panel.

   Returns true to stop event propagation.
   */
  func updateTextFinderModeIfNeeded(_ event: NSEvent) -> Bool {
    guard isFindPanelFirstResponder else {
      return false
    }

    // Handle keyboard events when focus is not in the editor
    switch event.userModifierFlags {
    case .command:
      updateTextFinderMode(.find)
      return true
    case [.option, .command]:
      updateTextFinderMode(.replace)
      return true
    default:
      return false
    }
  }

  func updateTextFinderQuery(refocus: Bool = true, addToRecents: Bool = true) {
    let options = SearchOptions(
      search: searchTerm,
      caseSensitive: AppPreferences.Search.caseSensitive,
      diacriticInsensitive: AppPreferences.Search.diacriticInsensitive,
      wholeWord: AppPreferences.Search.wholeWord,
      literal: AppPreferences.Search.literalSearch,
      regexp: AppPreferences.Search.regularExpression,
      refocus: refocus,
      replace: replacePanel.textField.stringValue
    )

    if addToRecents {
      findPanel.searchField.addToRecents(searchTerm: searchTerm)
    }

    findPanel.resetMenu()

    // Submit the query before any following navigation, replacement or panel dismissal
    Task.immediate {
      if let counter = try? await bridge.search.updateQuery(options: options), searchTerm == options.search {
        updateTextFinderPanels(counter: counter)
      }
    }

    if AppRuntimeConfig.nativeSearchQuerySync {
      nativeSearchQueryChanged = false
      NSPasteboard.find.string = searchTerm
    }
  }

  func updateNativeSearchQuery() {
    guard let query = NSPasteboard.find.string, query != findPanel.searchField.stringValue else {
      return
    }

    findPanel.searchField.stringValue = query
    findPanel.searchField.selectAll()
    nativeSearchQueryChanged = true

    if findPanel.isFirstResponder {
      updateTextFinderQuery()
    } else {
      findPanel.clearCounter()
    }
  }

  func updateSearchCounter() {
    Task { [searchTerm] in
      if let counter = try? await bridge.search.getCounterInfo(), self.searchTerm == searchTerm {
        updateTextFinderPanels(counter: counter)
      }
    }
  }

  func findSelectionInTextFinder() {
    Task {
      guard let text = try? await bridge.selection.getText(), !text.isEmpty else {
        return
      }

      findPanel.searchField.stringValue = text
      updateTextFinderQuery(refocus: false)
    }
  }

  func findNextInTextFinder() {
    Task {
      await navigateFindResults(backwards: false)
    }
  }

  func findPreviousInTextFinder() {
    Task {
      await navigateFindResults(backwards: true)
    }
  }

  func replaceNextInTextFinder() {
    bridge.search.replaceNext()
  }

  func replaceAllInTextFinder() {
    bridge.search.replaceAll()
  }

  func selectAllOccurrences() {
    bridge.search.selectAllOccurrences()
  }

  func selectNextOccurrence() {
    Task {
      if let foundNext = try? await bridge.search.selectNextOccurrence(), !foundNext {
        NSSound.beep()
      }
    }
  }

  func performSearchOperation(_ operation: SearchOperation) {
    bridge.search.performOperation(operation: operation)

    if operation == .selectAll || operation == .selectAllInSelection {
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { self.startTextEditing() }
    }
  }
}

// MARK: - Private

private extension EditorViewController {
  enum States {
    @MainActor static var configuredFieldEditor = false
  }

  var fieldEditor: NSText? {
    view.window?.fieldEditor(true, for: nil)
  }

  var searchTerm: String {
    findPanel.searchField.stringValue
  }

  var panelAnimationDuration: TimeInterval {
    AppDesign.reduceMotion ? 0.0 : 0.2
  }

  func configureFieldEditor() {
    guard !States.configuredFieldEditor else {
      return
    }

    let menu = fieldEditor?.menu
    menu?.addItem(.separator())

    menu?.addItem(withTitle: Localized.General.insertTab) { [weak self] in
      self?.fieldEditor?.insertText("\t")
    }

    menu?.addItem(withTitle: Localized.General.insertLineBreak) { [weak self] in
      self?.fieldEditor?.insertText("\n")
    }

    menu?.addItem(.separator())
    States.configuredFieldEditor = true
  }

  func updateTextFinderPanels(counter: SearchCounterInfo) {
    findPanel.updateResult(counter: counter, emptyInput: searchTerm.isEmpty)
    replacePanel.updateResult(numberOfItems: counter.numberOfItems)
  }

  func navigateFindResults(backwards: Bool) async {
    if nativeSearchQueryChanged {
      updateTextFinderQuery(refocus: false)
    }

    guard !searchTerm.isEmpty else {
      NSSound.beep()
      return
    }

    let term = searchTerm
    let navigate = backwards ? bridge.search.findPrevious : bridge.search.findNext
    guard let result = try? await navigate(term), term == searchTerm else {
      return
    }

    updateTextFinderPanels(counter: result.counter)
    if result.counter.numberOfItems == 0 || (result.hadSelectedMatch && result.counter.numberOfItems == 1) {
      NSSound.beep()
    }
  }
}
