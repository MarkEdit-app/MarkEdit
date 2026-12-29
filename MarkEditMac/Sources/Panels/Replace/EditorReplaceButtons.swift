//
//  EditorReplaceButtons.swift
//  MarkEditMac
//
//  Created by cyan on 12/27/22.
//

import AppKit
import SharedUI

final class EditorReplaceButtons: RoundedButtonGroup {
  @MainActor
  private enum Constants {
    static let font: NSFont = .systemFont(ofSize: 12)
  }

  init(replaceAction: @escaping (() -> Void), replaceAllAction: @escaping (() -> Void)) {
    let replaceButton = TitleOnlyButton(title: Localized.Search.replace, font: Constants.font)
    replaceButton.addAction(replaceAction)

    let replaceAllButton = TitleOnlyButton(title: Localized.General.all, font: Constants.font)
    replaceAllButton.addAction(replaceAllAction)

    super.init(leadingButton: replaceButton, trailingButton: replaceAllButton)
  }
}
