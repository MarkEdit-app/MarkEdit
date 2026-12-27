//
//  EditorWindow.swift
//  MarkEditMac
//
//  Created by cyan on 1/12/23.
//

import AppKit
import MarkEditKit

final class EditorWindow: NSWindow {
  var toolbarMode: ToolbarMode? {
    didSet {
      toolbarStyle = toolbarMode == .compact ? .unifiedCompact : .unified
      updateToolbar()

      if oldValue == .hidden, let toolbar {
        (toolbar.delegate as? EditorViewController)?.updateExtensionToolbarItems()
        for item in toolbar.items {
          item.extensionToolbarController?.invalidateState()
        }
      }

      updateTitleBarAppearance()
    }
  }

  var reduceTransparency: Bool? {
    didSet {
      updateTitleBarAppearance()
    }
  }

  var toolbarTintColor: NSColor? {
    didSet {
      updateTitleBarAppearance()
    }
  }

  override var toolbar: NSToolbar? {
    get {
      super.toolbar
    }
    set {
      cachedToolbar = newValue
      updateToolbar()
    }
  }

  private var cachedToolbar: NSToolbar?
  private weak var cachedTitlebarBackgroundView: NSView?
  private weak var cachedTitlebarDecorationView: NSView?

  override func awakeFromNib() {
    super.awakeFromNib()
    toolbar = NSToolbar() // Required for multi-tab layout
    toolbarMode = AppPreferences.Window.toolbarMode
    tabbingMode = AppPreferences.Window.tabbingMode
    reduceTransparency = AppDesign.reduceTransparency
  }

  override func addChildWindow(_ childWindow: NSWindow, ordered place: NSWindow.OrderingMode) {
    if childWindow.isWritingToolsAffordance && AppRuntimeConfig.writingToolsAffordance.shouldSuppress {
      return
    }

    super.addChildWindow(childWindow, ordered: place)
  }

  override func layoutIfNeeded() {
    super.layoutIfNeeded()
    updateTitleBarAppearance(clearCaches: false)
  }

  /// Applies all custom title-bar tweaks derived from current state:
  /// `(isFullscreen, toolbarMode, reduceTransparency, toolbarTintColor)`.
  /// Safe to call repeatedly; also runs implicitly after each layout pass.
  func updateTitleBarAppearance(clearCaches: Bool = true) {
    if clearCaches {
      cachedTitlebarBackgroundView = nil
      cachedTitlebarDecorationView = nil
    }

    let prefersTintedToolbar = toolbarTintColor != nil
    if let track = tabBarTrackView {
      track.layerBackgroundColor = toolbarTintColor?.withAlphaComponent(0.3)
      track.layer?.cornerRadius = prefersTintedToolbar ? (track.bounds.height * 0.5) : 0
    }

    // The titlebar background view also backs the auto-hiding titlebar overlay in
    // fullscreen. When the toolbar is hidden, nothing else backs it, so keep
    // the effect view visible and fully opaque in that specific case to avoid
    // a transparent overlay.
    let needsOverlay = styleMask.contains(.fullScreen) && toolbarMode == .hidden
    if let workspace = contentViewController as? WorkspaceViewController {
      for view in workspace.splitView.titlebarBackgroundViews {
        view.isHidden = !needsOverlay
      }
    } else if let view = cachedTitlebarBackgroundView ?? titlebarBackgroundView {
      cachedTitlebarBackgroundView = view
      view.alphaValue = needsOverlay ? 1 : (prefersTintedToolbar ? 0.3 : 0.7)
      view.isHidden = !needsOverlay

      // Blend the color of contents behind the window
      (view as? NSVisualEffectView)?.blendingMode = .behindWindow
    } else {
      Logger.assertFail("Missing cachedTitlebarBackgroundView")
    }

    if cachedTitlebarDecorationView == nil {
      cachedTitlebarDecorationView = titlebarDecorationView
    }

    // Disable the separator instead of using `titlebarAppearsTransparent`,
    // which breaks "Merge All Windows".
    if let view = cachedTitlebarDecorationView {
      let selector = sel_getUid("setDrawsBottomSeparator:")
      if view.responds(to: selector) {
        unsafeBitCast(
          view.method(for: selector),
          to: (@convention(c) (NSView, Selector, Bool) -> Void).self
        )(view, selector, false)
      } else {
        Logger.assertFail("Missing setDrawsBottomSeparator: in _NSTitlebarDecorationView")
        view.isHidden = true
      }
    } else {
      Logger.assertFail("Missing cachedTitlebarDecorationView")
    }

    // Deliberately dim the icon to get on well with tinted style
    titlebarDocumentButton?.alphaValue = prefersTintedToolbar ? 0.8 : 1.0
  }
}

// MARK: - NSWindow

extension NSWindow {
  var activeEditor: EditorViewController? {
    if let workspace = contentViewController as? WorkspaceViewController {
      return workspace.currentEditor
    }

    return contentViewController as? EditorViewController
  }
}

// MARK: - Private

private extension EditorWindow {
  func updateToolbar() {
    super.toolbar = toolbarMode == .hidden ? nil : cachedToolbar

    // AppKit restores the saved layout on attachment, including when a hidden toolbar is shown
    guard let toolbar, toolbar.delegate is EditorViewController,
          !toolbar.itemIdentifiers.starts(with: NSToolbarItem.Identifier.sidebarItems) else {
      return
    }

    toolbar.itemIdentifiers = NSToolbarItem.Identifier.sidebarItems + toolbar.itemIdentifiers.filter {
      !NSToolbarItem.Identifier.sidebarControls.contains($0)
    }
  }
}
