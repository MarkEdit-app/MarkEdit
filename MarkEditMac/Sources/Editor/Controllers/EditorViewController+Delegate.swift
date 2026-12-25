//
//  EditorViewController+Delegate.swift
//  MarkEditMac
//
//  Created by cyan on 12/27/22.
//

import AppKit
import AppKitExtensions
import WebKit
import MarkEditCore
import MarkEditKit
import FileDrop

// MARK: - WKNavigationDelegate

extension EditorViewController: WKNavigationDelegate {
  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation?) {
    hasFinishedNavigation = true
  }
}

// MARK: - WKUIDelegate

extension EditorViewController: WKUIDelegate {
  func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
    guard let url = navigationAction.request.url else {
      return nil
    }

    let basePath = document?.folderURL?.absoluteString ?? ""
    let localPath = url.absoluteString
      // E.g., http://localhost/
      .replacingOccurrences(
        of: EditorWebView.baseURL?.absoluteString ?? "",
        with: basePath
      )
      // E.g., image-loader://
      .replacingOccurrences(
        of: "\(EditorImageLoader.scheme)://",
        with: basePath
      )

    // Instead of creating a new WebView, opening the link using the system default behavior.
    //
    // It's a local file when it starts with baseURL, replace it with folder path.
    if let url = URL(string: localPath) {
      NSWorkspace.shared.openOrReveal(url: url)
    }

    return nil
  }
}

// MARK: - EditorWebViewActionDelegate

extension EditorViewController: EditorWebViewActionDelegate {
  func editorWebViewIsReadOnlyMode(_ webView: EditorWebView) -> Bool {
    isReadOnlyMode
  }

  func editorWebViewSearchActionsMenuItem(_ webView: EditorWebView) -> NSMenuItem? {
    searchActionsMenuItem
  }

  func editorWebViewResignFirstResponder(_ webView: EditorWebView) {
    // resignFirstResponder is called when webView.isHidden = true
    guard hasFinishedLoading && !webView.isHidden else {
      return
    }

    bridge.search.updateHasSelection()
  }

  func editorWebView(_ webView: EditorWebView, mouseDownWith event: NSEvent) {
    cancelCompletion()
  }

  func editorWebView(_ webView: EditorWebView, didSelect menuAction: EditorWebViewMenuAction) {
    switch menuAction {
    case .findSelection:
      findSelection(self)
    case .selectAllOccurrences:
      selectAllOccurrences()
    }
  }

  func editorWebView(_ webView: EditorWebView, didDrop fileURLs: [URL]) {
    let lineBreak = document?.stringValue.getLineBreak(
      defaultValue: AppPreferences.General.defaultLineEndings.characters
    ) ?? "\n"

    let textToDrop: String? = {
      // Shift-drop inlines text file contents; otherwise files become links.
      // Single pass preserves the original drop order across the inline/link mix.
      let preferInline = NSApp.shiftKeyIsPressed
      let parts: [String] = fileURLs.map { fileURL in
        if preferInline, !fileURL.isBinaryFile, let text = (try? Data(contentsOf: fileURL))?.toString() {
          return text
        }

        return FileDropHandler.handle(fileURL: fileURL, documentURL: document?.fileURL)
      }

      return parts.isEmpty ? nil : parts.joined(separator: lineBreak)
    }()

    if let textToDrop {
      bridge.core.performTextDrop(text: textToDrop)
    }
  }

  func editorWebView(
    _ webView: EditorWebView,
    didPerform textAction: EditorTextAction,
    sender: Any?
  ) {
    switch textAction {
    case .undo:
      bridge.history.undo()
    case .redo:
      bridge.history.redo()
    case .selectAll:
      bridge.selection.selectWholeDocument()
    }
  }

  func editorWebViewEditorState(_ webView: EditorWebView) async -> (hasFocus: Bool, hasSelection: Bool) {
    guard let state = try? await bridge.core.getEditorState() else {
      return (true, false) // Default: has focus, no selection
    }

    return (state.hasFocus, state.hasSelection)
  }
}

// MARK: - EditorModuleCoreDelegate

extension EditorViewController: EditorModuleCoreDelegate {
  func editorCoreWindowDidLoad(_ sender: EditorModuleCore) {
    hasFinishedLoading = true
    if let pendingTheme {
      self.pendingTheme = nil
      setTheme(pendingTheme)
    }

    resetEditor()
    notifyAppReady()
  }

  func editorCoreWindowResize(
    _ sender: EditorModuleCore,
    method: NativeModuleCoreNotifyWindowResizeMethod,
    size: CGSize
  ) {
    switch method {
    case .to: view.window?.setFrameSize(size)
    case .by: view.window?.resizeBy(size)
    }
  }

  func editorCoreWindowMove(
    _ sender: EditorModuleCore,
    method: NativeModuleCoreNotifyWindowMoveMethod,
    point: CGPoint
  ) {
    switch method {
    case .to: view.window?.moveToWebPoint(point)
    case .by: view.window?.moveByWebPoint(point)
    }
  }

  func editorCoreWindowClose(_ sender: EditorModuleCore) {
    if document?.workspace != nil {
      view.window?.performClose(nil)
      return
    }

    view.window?.close()
  }

  func editorCoreEditorDidBecomeIdle(_ sender: EditorModuleCore) {
    guard view.window != nil || document?.workspace != nil else {
      // Fail fast since the editor is not available
      return
    }

    if document?.shouldSaveWhenIdle == true {
      document?.saveContent()
      bridge.history.markContentClean()
    } else {
      document?.updateContent()
    }
  }

  func editorCoreBackgroundColorDidChange(_ sender: EditorModuleCore, color: UInt32, alpha: Double) {
    webBackgroundColor = NSColor(hexCode: color, alpha: alpha)
    updateWindowColors(.current)
    updateVisibleTransientTintColors(for: .current)
    AppPreferences.Window.cachedBackgroundColor = .init(hex: color, alpha: alpha)
  }

  func editorCoreViewportScaleDidChange(_ sender: EditorModuleCore) {
    // Remove all floating UI elements since view coordinates are changed
    removeFloatingUIElements()
  }

  func editorCoreViewDidUpdate(
    _ sender: EditorModuleCore,
    contentEdited: Bool,
    compositionEnded: Bool,
    isDirty: Bool,
    selectedLineColumn: LineColumnInfo
  ) {
    if compositionEnded {
      // Update the selection only when composition ended,
      // to avoid flickers caused by false positives of text selections,
      // i.e., marked text is considered "selected".
      //
      // This is meaningful especially for input methods like Pinyin.
      editorCoreCompositionEnded(sender, selectedLineColumn: selectedLineColumn)
    }

    if contentEdited {
      if findPanel.mode != .hidden {
        updateSearchCounter()
      }
    } else {
      cancelCompletion()
    }

    // The content is edited once contentEdited is true, it cannot go back
    hasBeenEdited = hasBeenEdited || contentEdited

    if contentEdited {
      document?.isOutdated = true

      if view.window === NSApp.appDelegate?.quickSearchSourceWindow {
        NSApp.appDelegate?.quickSearchController?.refreshDocument()
      }

      // Window restoration is enabled, explicit autosave to prevent data loss
      if document?.fileURL == nil && AppPreferences.General.quitAlwaysKeepsWindows {
        document?.autosaveDelayed()
      }

      // Only update the dirty state when it's edited,
      // the app can launch with an unsaved state (e.g., force quit), it should remain dirty.
      //
      // The content is always dirty if it was edited as a temporary document
      document?.markContentDirty(isDirty || (hasBeenEdited && document?.fileURL == nil))
    }
  }

  func editorCoreContentHeightDidChange(_ sender: EditorModuleCore, bottomPanelHeight: Double) {
    self.bottomPanelHeight = bottomPanelHeight
    self.layoutStatusView()
  }

  func editorCoreContentOffsetDidChange(_ sender: EditorModuleCore) {
    // Remove all floating UI elements since view coordinates are changed
    removeFloatingUIElements()
  }

  func editorCoreCompositionEnded(_ sender: EditorModuleCore, selectedLineColumn: LineColumnInfo) {
    statusView.updateLineColumn(selectedLineColumn)
    layoutStatusView()

    if AppRuntimeConfig.restoreLastSelection {
      EditorSelectionHistory.save(
        info: selectedLineColumn,
        for: document?.fileURL
      )
    }
  }

  func editorCoreLinkClicked(_ sender: EditorModuleCore, link: String) {
    // Ignore local file fragments before decoding so %23 stays part of the filename
    var link = link
    if let hash = link.firstIndex(of: "#"), hash != link.startIndex,
       let url = URL(string: link), url.scheme == nil || url.isFileURL {
      link = String(link[..<hash])
    }

    if let document, let workspace = document.workspace,
       let url = workspace.memberURL(for: link, from: document) {
      workspace.selectFile(url)
      return
    }

    let (url, isFile): (URL?, Bool) = {
      // Try url with schemes first, e.g., https://github.com
      if let url = URL(string: link), url.scheme?.isEmpty == false {
        return (url, false)
      }

      let path = link.removingPercentEncoding ?? link

      // Absolute POSIX path, e.g. /Users/cyan/foo.png from an untitled-doc drop.
      if path.hasPrefix("/") {
        return (URL(filePath: path), true)
      }

      // Fallback to local files relative to the document, e.g., file:///Users/cyan/...
      return (document?.folderURL?.appending(path: path), true)
    }()

    // Open or reveal the url
    if let url, NSWorkspace.shared.openOrReveal(url: url) {
      return
    }

    // Failed, fallback to opening the document folder
    if isFile, let baseURL = document?.folderURL {
      NSWorkspace.shared.activateFileViewerSelecting([baseURL])
      return
    }

    // Failed eventually
    Logger.log(.info, "Failed to open link: \(link)")
  }

  func editorCorePreviewClicked(_ sender: EditorModuleCore) {
    Task {
      let response = await showAlert(
        title: Localized.Editor.previewDeprecationTitle,
        message: Localized.Editor.previewDeprecationMessage,
        buttons: [Localized.Editor.getPreviewButtonTitle, Localized.General.cancel]
      )

      if response == .alertFirstButtonReturn {
        ExtensionInstaller.install(queryDict: ["id": "markedit-preview"])
      }
    }
  }

  func editorCoreLightWarning(_ sender: EditorModuleCore) {
    NSSound.beep()
  }
}

// MARK: - EditorModuleCompletionDelegate

extension EditorViewController: EditorModuleCompletionDelegate {
  // swiftlint:disable:next function_parameter_count
  func editorCompletion(
    _ sender: EditorModuleCompletion,
    request prefix: String,
    anchor: TextTokenizeAnchor,
    partialRange: NSRange,
    tokenizedWords: [String],
    userInitiated: Bool,
  ) {
    requestCompletions(
      prefix: prefix,
      anchor: anchor,
      partialRange: partialRange,
      tokenizedWords: tokenizedWords,
      userInitiated: userInitiated
    )
  }

  func editorCompletionTokenizeWholeDocument(_ sender: EditorModuleCompletion) -> Bool {
    AppPreferences.Assistant.wordsInDocument
  }

  func editorCompletionDidCommit(_ sender: EditorModuleCompletion, insert: String?) {
    commitCompletion(insert: insert ?? "")
  }

  func editorCompletionDidCancel(_ sender: EditorModuleCompletion) {
    cancelCompletion()
  }

  func editorCompletionDidSelectPrevious(_ sender: EditorModuleCompletion) {
    completionContext.selectPrevious()
  }

  func editorCompletionDidSelectNext(_ sender: EditorModuleCompletion) {
    completionContext.selectNext()
  }

  func editorCompletionDidSelectTop(_ sender: EditorModuleCompletion) {
    completionContext.selectTop()
  }

  func editorCompletionDidSelectBottom(_ sender: EditorModuleCompletion) {
    completionContext.selectBottom()
  }
}

// MARK: - EditorModuleAPIDelegate

extension EditorViewController: EditorModuleAPIDelegate {
  func editorAPI(_ sender: EditorModuleAPI, openDocument fileURL: URL, target: OpenDocumentTarget) async -> Bool {
    guard let controller = NSDocumentController.shared as? AppDocumentController else {
      Logger.log(.error, "Missing AppDocumentController")
      return false
    }

    do {
      try await controller.openDocument(at: fileURL, target: target, relativeTo: viewIfLoaded?.window)
      return true
    } catch {
      Logger.log(.error, "Failed to open document: \(error.localizedDescription)")
      return false
    }
  }

  func editorAPISaveDocument(_ sender: EditorModuleAPI) async -> Bool {
    guard let document else {
      return false
    }

    return await document.waitUntilSaveCompleted(userInitiated: true)
  }

  func editorAPICloseDocument(_ sender: EditorModuleAPI) -> Bool {
    guard let document else {
      return false
    }

    if document.workspace != nil, document.hasPendingWorkspaceChanges {
      Logger.log(.info, "Cannot close an edited folder member before saving")
      return false
    }

    document.close()
    return true
  }

  func editorAPIGetWorkspaceInfo(_ sender: EditorModuleAPI) -> [String: Any]? {
    guard let document, let file = document.fileURL,
          let workspace = document.workspace?.document, let root = workspace.fileURL else {
      return nil
    }

    return [
      "rootPath": root.path,
      "currentFilePath": file.path,
      "openFilePaths": workspace.tabs.compactMap { $0.visibleURL?.path },
    ]
  }

  func editorAPI(_ sender: EditorModuleAPI, addMainMenuItems items: [(String, WebMenuItem)]) {
    addMainMenuItems(items: items)
  }

  func editorAPI(_ sender: EditorModuleAPI, addToolbarItems items: [WebToolbarItem]) {
    addToolbarItems(items)
  }

  func editorAPI(_ sender: EditorModuleAPI, invalidateToolbarItem id: String) {
    invalidateToolbarItem(id)
  }

  func editorAPI(_ sender: EditorModuleAPI, showContextMenu items: [WebMenuItem], location: WebPoint, highlightedIndex: Int?) {
    showContextMenu(items: items, location: location.cgPoint, highlightedIndex: highlightedIndex)
  }

  func editorAPI(
    _ sender: EditorModuleAPI,
    alertWith title: String?,
    message: String?,
    buttons: [String]?
  ) async -> Int {
    let response = await showAlert(title: title, message: message, buttons: buttons)
    return response.rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
  }

  func editorAPI(_ sender: EditorModuleAPI, showTextBox title: String?, placeholder: String?, defaultValue: String?) async -> String? {
    await showTextBox(title: title, placeholder: placeholder, defaultValue: defaultValue)
  }

  func editorAPI(_ sender: EditorModuleAPI, showSavePanel data: Data, fileName: String?) async -> Bool {
    await showSavePanel(data: data, fileName: fileName)
  }

  func editorAPI(_ sender: EditorModuleAPI, runService name: String, input: String?) async -> Bool {
    let pboard = NSPasteboard.general
    pboard.string = input ?? ""

    // The pasteboard item is used as input, but it's not done synchronously
    let result = NSPerformService(name, pboard)
    try? await Task.sleep(for: .seconds(0.5))
    return result
  }

  func editorAPIOpenFile(_ sender: EditorModuleAPI, fileURL: URL) -> Bool {
    NSWorkspace.shared.openOrReveal(url: fileURL)
  }

  func editorAPIGetFileURL(_ sender: EditorModuleAPI, path: String?) -> URL? {
    guard let path else {
      return document?.fileURL
    }

    return URL(filePath: path)
  }

  func editorAPI(_ sender: EditorModuleAPI, restoreFileVersionContent content: String) async -> Bool {
    guard let document else {
      return false
    }

    document.stringValue = content
    resetEditor(resetSelection: true)
    await waitUntilEditorReset()
    return await document.waitUntilSaveCompleted()
  }

  func editorAPITerminateApp(_ sender: EditorModuleAPI) {
    NSApp.terminateSafely()
  }

  func editorAPIRelaunchApp(_ sender: EditorModuleAPI) {
    NSApp.relaunchSafely()
  }
}

// MARK: - EditorModuleFoundationModelsDelegate

extension EditorViewController: EditorModuleFoundationModelsDelegate {
  func editorFoundationModelsApplyStreamUpdate(
    _ sender: EditorModuleFoundationModels,
    streamID: String,
    response: LanguageModelResponse
  ) {
    bridge.foundationModels.applyStreamUpdate(streamID: streamID, response: response)
  }
}

// MARK: - EditorModuleSecretStorageDelegate

extension EditorViewController: EditorModuleSecretStorageDelegate {
  func confirmSecretAccess(extensionID: String, path: String, key: String) async throws {
    let scriptURL = URL(fileURLWithPath: path)
    let displayPath = scriptURL == AppCustomization.editorScript.fileURL
      ? "Documents ‣ editor.js"
      : "Documents ‣ scripts ‣ \(scriptURL.lastPathComponent)"
    let alert = NSAlert()
    alert.alertStyle = .warning
    alert.icon = NSApp.applicationIconImage
    alert.messageText = String(format: Localized.SecretStorage.title, extensionID)
    alert.informativeText = String(format: Localized.SecretStorage.message, key, displayPath)
    alert.addButton(withTitle: Localized.SecretStorage.allowThisRead)

    let learnMoreButton = alert.addButton(withTitle: Localized.SecretStorage.learnMore)
    learnMoreButton.addAction {
      NSWorkspace.shared.safelyOpenURL(string: "https://github.com/MarkEdit-app/MarkEdit/wiki/Manual#extension-credentials")
    }

    // The "Cancel" button will always be the last one as long as Escape key is assigned
    alert.addButton(withTitle: Localized.SecretStorage.dontAllowRead).keyEquivalent = "\u{1b}"

    if await presentSheetModal(alert) != .alertFirstButtonReturn {
      throw SecretStorageError.cancelled
    }
  }
}

// MARK: - EditorFindPanelDelegate

extension EditorViewController: EditorFindPanelDelegate {
  func editorFindPanel(_ sender: EditorFindPanel, modeDidChange mode: EditorFindMode) {
    updateTextFinderMode(mode, explicitly: true)
  }

  func editorFindPanel(_ sender: EditorFindPanel, searchTermDidChange searchTerm: String, addToRecents: Bool) {
    updateTextFinderQuery(addToRecents: addToRecents)
  }

  func editorFindPanelActionsMenuItem(_ sender: EditorFindPanel) -> NSMenuItem? {
    searchActionsMenuItem
  }

  func editorFindPanelDidChangeOptions(_ sender: EditorFindPanel) {
    updateTextFinderQuery()
  }

  func editorFindPanelDidPressTabKey(_ sender: EditorFindPanel, isBacktab: Bool) {
    if isBacktab {
      startTextEditing()
    } else {
      replacePanel.textField.startEditing(in: view.window)
    }
  }

  func editorFindPanelDidClickNext(_ sender: EditorFindPanel) {
    findNextInTextFinder()
  }

  func editorFindPanelDidClickPrevious(_ sender: EditorFindPanel) {
    findPreviousInTextFinder()
  }
}

// MARK: - EditorReplacePanelDelegate

extension EditorViewController: EditorReplacePanelDelegate {
  func editorReplacePanel(_ sender: EditorReplacePanel, replacementDidChange replacement: String) {
    updateTextFinderQuery()
  }

  func editorReplacePanelDidPressTabKey(_ sender: EditorReplacePanel, isBacktab: Bool) {
    if isBacktab {
      findPanel.searchField.startEditing(in: view.window)
    } else {
      startTextEditing()
    }
  }

  func editorReplacePanelDidClickReplaceNext(_ sender: EditorReplacePanel) {
    replaceNextInTextFinder()
  }

  func editorReplacePanelDidClickReplaceAll(_ sender: EditorReplacePanel) {
    replaceAllInTextFinder()
  }
}

// MARK: - App ready

private extension EditorViewController {
  /// Ensures the event is sent only once during the app lifecycle.
  static var hasAppReadyNotified = false

  func notifyAppReady() {
    guard !Self.hasAppReadyNotified else {
      return
    }

    Self.hasAppReadyNotified = true
    bridge.api.notifyAppReady()
  }
}
