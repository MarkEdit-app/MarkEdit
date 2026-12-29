//
//  EditorReplacePanel.swift
//  MarkEditMac
//
//  Created by cyan on 12/26/22.
//

import AppKit

@MainActor
protocol EditorReplacePanelDelegate: AnyObject {
  func editorReplacePanel(_ sender: EditorReplacePanel, replacementDidChange replacement: String)
  func editorReplacePanelDidPressTabKey(_ sender: EditorReplacePanel, isBacktab: Bool)
  func editorReplacePanelDidClickReplaceNext(_ sender: EditorReplacePanel)
  func editorReplacePanelDidClickReplaceAll(_ sender: EditorReplacePanel)
}

final class EditorReplacePanel: EditorPanelView {
  weak var delegate: EditorReplacePanelDelegate?

  var layoutInfo: (textFieldFrame: CGRect, buttonsFrame: CGRect) = (.zero, .zero) {
    didSet {
      needsLayout = true
    }
  }

  private(set) lazy var textField = {
    let textField = EditorReplaceTextField()
    textField.delegate = self
    return textField
  }()

  private lazy var replaceButtons = EditorReplaceButtons(
    replaceAction: { [weak self] in
      guard let self else { return }
      self.delegate?.editorReplacePanelDidClickReplaceNext(self)
    },
    replaceAllAction: { [weak self] in
      guard let self else { return }
      self.delegate?.editorReplacePanelDidClickReplaceAll(self)
    }
  )

  override init() {
    super.init()
    alphaValue = 0
    isHidden = true

    addSubview(textField)
    addSubview(replaceButtons)
  }

  override func layout() {
    super.layout()
    textField.frame = layoutInfo.textFieldFrame
    replaceButtons.frame = layoutInfo.buttonsFrame
  }
}

// MARK: - Exposed Methods

extension EditorReplacePanel {
  func updateResult(numberOfItems: Int) {
    replaceButtons.isEnabled = numberOfItems > 0
  }
}

// MARK: - NSTextFieldDelegate

extension EditorReplacePanel: NSTextFieldDelegate {
  func controlTextDidChange(_ notification: Notification) {
    delegate?.editorReplacePanel(self, replacementDidChange: textField.stringValue)
  }

  func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
    switch (selector, replaceButtons.isEnabled, NSApp.isFullKeyboardAccessEnabled) {
    case (#selector(insertTab(_:)), _, false):
      delegate?.editorReplacePanelDidPressTabKey(self, isBacktab: false)
      return true
    case (#selector(insertBacktab(_:)), _, false):
      delegate?.editorReplacePanelDidPressTabKey(self, isBacktab: true)
      return true
    case (#selector(insertNewline(_:)), true, _):
      delegate?.editorReplacePanelDidClickReplaceNext(self)
      return true
    default:
      return false
    }
  }
}
