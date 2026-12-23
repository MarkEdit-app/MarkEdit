//
//  WorkspaceCellView.swift
//  MarkEditMac
//
//  Created by cyan on 12/21/26.
//

import AppKit

final class WorkspaceCellView: NSTableCellView {
  static let reuseID = NSUserInterfaceItemIdentifier("WorkspaceCell")

  // AppKit makes the standard textField semibold when a source-list row is selected
  private let filename = FilenameField(labelWithString: "")
  private var onRename: ((String) -> Void)?

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    identifier = Self.reuseID

    filename.delegate = self
    filename.isEditable = true
    filename.font = .systemFont(ofSize: NSFont.systemFontSize)
    filename.lineBreakMode = .byTruncatingMiddle

    let image = NSImageView()
    let stack = NSStackView(views: [image, filename])
    stack.spacing = 6
    stack.translatesAutoresizingMaskIntoConstraints = false
    addSubview(stack)
    imageView = image

    NSLayoutConstraint.activate([
      image.widthAnchor.constraint(equalToConstant: 16),
      image.heightAnchor.constraint(equalTo: image.widthAnchor),
      stack.leadingAnchor.constraint(equalTo: leadingAnchor),
      stack.trailingAnchor.constraint(equalTo: trailingAnchor),
      stack.centerYAnchor.constraint(equalTo: centerYAnchor),
    ])
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func configure(with node: WorkspaceNode, in outline: WorkspaceOutlineView, onRename: @escaping (String) -> Void) {
    imageView?.image = NSWorkspace.shared.icon(forFile: node.url.path)
    filename.outline = outline
    filename.stringValue = node.url.lastPathComponent
    self.onRename = onRename
  }
}

// MARK: - NSTextFieldDelegate

extension WorkspaceCellView: NSTextFieldDelegate {
  func controlTextDidEndEditing(_ notification: Notification) {
    onRename?(filename.stringValue)
  }
}

// MARK: - Private

private final class FilenameField: NSTextField {
  weak var outline: WorkspaceOutlineView?
  private var checkingTypes: NSTextCheckingTypes?

  override func becomeFirstResponder() -> Bool {
    // AppKit can deliver a delayed edit after a programmatic selection change
    guard let outline, outline.numberOfSelectedRows == 1, outline.row(for: self) == outline.selectedRow,
          let node = outline.item(atRow: outline.selectedRow) as? WorkspaceNode,
          node !== outline.draggedItem, window?.attachedSheet == nil, super.becomeFirstResponder() else {
      return false
    }

    if let editor = currentEditor() as? NSTextView {
      // Disable text checking only while the shared field editor is editing a filename
      checkingTypes = editor.enabledTextCheckingTypes
      editor.enabledTextCheckingTypes = 0

      let stem = node.isFolder ? node.url.lastPathComponent : node.url.deletingPathExtension().lastPathComponent
      editor.selectedRange = NSRange(location: 0, length: stem.utf16.count)
    }

    return true
  }

  override func textDidEndEditing(_ notification: Notification) {
    restoreTextChecking()
    super.textDidEndEditing(notification)
  }

  override func abortEditing() -> Bool {
    restoreTextChecking()
    return super.abortEditing()
  }

  private func restoreTextChecking() {
    if let checkingTypes {
      (currentEditor() as? NSTextView)?.enabledTextCheckingTypes = checkingTypes
      self.checkingTypes = nil
    }
  }
}
