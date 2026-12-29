//
//  TextCompletionContext.swift
//
//  Created by cyan on 3/1/23.
//

import AppKit

/**
 Panel interface used to render word completions.
 */
@MainActor
public protocol TextCompletionPanelProtocol {}

/**
 Manages the state of word completions.
 */
@MainActor
public final class TextCompletionContext {
  public var appearance: NSAppearance? {
    get {
      panel.appearance
    }
    set {
      panel.appearance = newValue
    }
  }

  public var isPanelVisible = false {
    didSet {
      if !isPanelVisible {
        panel.orderOut(nil)
        wasFlipped = false
      }
    }
  }

  public var tintColor: NSColor? {
    didSet {
      panel.tintColor = tintColor
    }
  }

  public var fromIndex: Int = 0
  public var toIndex: Int = 0
  public var selectedText: String { panel.selectedCompletion() }

  public init(
    effectViewType: NSView.Type,
    tintColor: NSColor? = nil,
    localizable: TextCompletionLocalizable,
    commitCompletion: @escaping @MainActor () -> Void
  ) {
    self.effectViewType = effectViewType
    self.tintColor = tintColor
    self.localizable = localizable
    self.commitCompletion = commitCompletion
  }

  public func updateCompletions(
    _ completions: [String],
    query: String,
    parentWindow: NSWindow,
    editorFrame: CGRect,
    caretRect: CGRect
  ) {
    if panel.parent == nil {
      parentWindow.addChildWindow(panel, ordered: .above)
    }

    // Don't make the list absurdly long
    panel.updateCompletions(Array(completions.prefix(25)), query: query)
    panel.selectTop()

    let panelPadding: Double = 10
    var panelSize = TextCompletionView.panelSize(
      itemCount: completions.count,
      preferredWidth: panel.frame.width + panelPadding * 2
    )

    panelSize.width = min(
      panelSize.width,
      editorFrame.width
    )

    let safeArea = parentWindow.contentView?.safeAreaInsets.top ?? 0
    let caretPadding: Double = 5

    // The caret's x is relative to the editor, not the window containing the sidebar
    let maxPanelX = editorFrame.width - panelSize.width - panelPadding
    var origin = CGPoint(
      x: editorFrame.minX + max(0, min(caretRect.minX - caretPadding, maxPanelX)),
      y: parentWindow.frame.height - caretRect.maxY - panelSize.height - safeArea - caretPadding
    )

    let screenY = parentWindow.convertPoint(toScreen: origin).y
    let dockHeight = (parentWindow.screen ?? NSScreen.main)?.dockHeight ?? 0

    // Too close to the bottom, or was already upside down during one typing session
    if (screenY - dockHeight - panelPadding < 0) || wasFlipped {
      origin.y = parentWindow.frame.height - caretRect.minY - safeArea + caretPadding
      wasFlipped = true
    }

    let screenOrigin = parentWindow.convertPoint(toScreen: origin)
    panel.setFrame(CGRect(origin: screenOrigin, size: panelSize), display: false)
    panel.orderFront(nil)
  }

  public func selectPrevious() {
    panel.selectPrevious()
  }

  public func selectNext() {
    panel.selectNext()
  }

  public func selectTop() {
    panel.selectTop()
  }

  public func selectBottom() {
    panel.selectBottom()
  }

  // MARK: - Private

  private lazy var panel = TextCompletionPanel(
    effectViewType: effectViewType,
    tintColor: tintColor,
    localizable: localizable,
    commitCompletion: commitCompletion
  )

  // The flag to track whether the panel was flipped during a session,
  // as the word gets longer, we will likely see fewer suggestions,
  // we don't want the panel to suddenly flip in this case.
  private var wasFlipped = false

  private let effectViewType: NSView.Type
  private let localizable: TextCompletionLocalizable
  private let commitCompletion: @MainActor () -> Void
}

// MARK: - Private

private extension NSScreen {
  @MainActor var dockHeight: Double {
    frame.height - visibleFrame.height - (NSApp.mainMenu?.menuBarHeight ?? 0)
  }
}
