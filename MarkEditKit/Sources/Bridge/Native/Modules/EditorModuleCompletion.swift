//
//  EditorModuleCompletion.swift
//
//  Created by cyan on 2/27/23.
//

import Foundation

@MainActor
public protocol EditorModuleCompletionDelegate: AnyObject {
  func editorCompletion(
    _ sender: EditorModuleCompletion,
    anchor: CompletionAnchor,
    words: [String],
    userInitiated: Bool
  )

  func editorCompletionDidCommit(_ sender: EditorModuleCompletion, insert: String?)
  func editorCompletionDidCancel(_ sender: EditorModuleCompletion)
  func editorCompletionDidSelectPrevious(_ sender: EditorModuleCompletion)
  func editorCompletionDidSelectNext(_ sender: EditorModuleCompletion)
  func editorCompletionDidSelectTop(_ sender: EditorModuleCompletion)
  func editorCompletionDidSelectBottom(_ sender: EditorModuleCompletion)
}

@MainActor
public final class EditorModuleCompletion: NativeModuleCompletion {
  private weak var delegate: EditorModuleCompletionDelegate?

  public init(delegate: EditorModuleCompletionDelegate) {
    self.delegate = delegate
  }

  public func requestCompletions(anchor: CompletionAnchor, words: [String], userInitiated: Bool) {
    delegate?.editorCompletion(self, anchor: anchor, words: words, userInitiated: userInitiated)
  }

  public func commitCompletion(insert: String?) {
    delegate?.editorCompletionDidCommit(self, insert: insert)
  }

  public func cancelCompletion() {
    delegate?.editorCompletionDidCancel(self)
  }

  public func selectPrevious() {
    delegate?.editorCompletionDidSelectPrevious(self)
  }

  public func selectNext() {
    delegate?.editorCompletionDidSelectNext(self)
  }

  public func selectTop() {
    delegate?.editorCompletionDidSelectTop(self)
  }

  public func selectBottom() {
    delegate?.editorCompletionDidSelectBottom(self)
  }
}

public extension CompletionAnchor {
  var partialWordRange: NSRange? {
    let length = prefix.utf16.count
    guard lineOffset >= 0, lineOffset < lineText.utf16.count,
          replacementFrom >= lineOffset + (prefix.isEmpty ? 1 : 0),
          replacementFrom <= Int.max - length,
          lineText.utf16.dropFirst(lineOffset).starts(with: (prefix.isEmpty ? " " : prefix).utf16) else {
      return nil
    }

    return NSRange(location: lineOffset, length: length)
  }
}
