//
//  NSWindow+Extension.swift
//
//  Created by cyan on 1/25/23.
//

import AppKit

public extension NSWindow {
  var isWritingToolsAffordance: Bool {
    Self.writingToolsWindowClassNames.contains(className)
  }

  // MARK: - Hierarchy

  /// Titlebar view under `NSTitlebarContainerView` that offers primary elements.
  var titlebarView: NSView? {
    titlebarContainerView?.firstDescendant { (view: NSView) in
      view.className == "NSTitlebarView"
    }
  }

  /// Decoration view under `NSTitlebarContainerView` that draws supplementary elements.
  var titlebarDecorationView: NSView? {
    titlebarContainerView?.firstDescendant { (view: NSView) in
      view.className == "_NSTitlebarDecorationView" && view.subviews.isEmpty
    }
  }

  /// Background effect view under `NSTitlebarContainerView` that offers blur or glassy effects.
  ///
  /// This can be under `NSTitlebarContainerView` or `NSTitlebarView`, depends on the system version.
  var titlebarBackgroundView: NSView? {
    titlebarContainerView?.firstDescendant { (view: NSView) in
      view is NSVisualEffectView || view.className == "NSTitlebarBackgroundView"
    }
  }

  /// Document title view under the `NSTitlebarView` that draws the document title.
  var titlebarDocumentTitleView: NSView? {
    titlebarView?.firstDescendant { (view: NSView) in
      view is NSTextField
    }
  }

  /// Draggable button that draws the document type.
  var titlebarDocumentButton: NSView? {
    titlebarView?.firstDescendant { (view: NSView) in
      view.className == "NSThemeDocumentButton"
    }
  }

  /// The rounded background behind the native tab buttons.
  var tabBarTrackView: NSView? {
    // AppKit moves the shared tab bar to the selected window's titlebar accessory
    for accessory in titlebarAccessoryViewControllers {
      let scroll = accessory.viewIfLoaded?.firstDescendant { (view: NSView) in
        view.className == "NSTabBarScrollView"
      }

      if let track = scroll?.superview {
        return track
      }
    }

    return nil
  }

  // MARK: - Convenience

  /// Change the frame size, treat the top-left corner as the anchor point.
  func setFrameSize(_ target: CGSize, display flag: Bool = false, animated: Bool = false) {
    let size = frameRect(forContentRect: CGRect(origin: .zero, size: target)).size
    let frame = CGRect(origin: frame.origin, size: size).offsetBy(dx: 0, dy: frame.height - size.height)
    setFrame(frame, display: flag, animate: animated)
  }

  /// Change the frame size by a delta, treat the top-left corner as the anchor point.
  func resizeBy(_ delta: CGSize) {
    setFrameSize(CGSize(width: frame.width + delta.width, height: frame.height + delta.height))
  }

  /// Move the window to a web-style point, converting from top-left to bottom-left origin.
  func moveToWebPoint(_ point: CGPoint) {
    guard let screen else {
      return
    }

    setFrameOrigin(CGPoint(x: point.x, y: screen.frame.maxY - point.y - frame.height))
  }

  /// Move the window by a web-style delta, where positive y goes down.
  func moveByWebPoint(_ delta: CGPoint) {
    setFrameOrigin(CGPoint(x: frame.origin.x + delta.x, y: frame.origin.y - delta.y))
  }

  /// Move the window to the center of a screen, with an offset to look optically more centered.
  func centerOnScreen(_ screen: NSScreen? = .main, offset: Double = 20) {
    guard let visibleFrame = (screen ?? self.screen)?.visibleFrame else {
      return
    }

    setFrameOrigin(CGPoint(
      x: visibleFrame.minX + (visibleFrame.width - frame.size.width) * 0.5,
      y: visibleFrame.minY + (visibleFrame.height - frame.size.height) * 0.5 + offset
    ))
  }

  /// Cascade from the source's top-left corner without inheriting its dimensions.
  func cascadeRect(from rect: CGRect) -> CGRect {
    let topLeft = cascadeTopLeft(from: CGPoint(x: rect.minX, y: rect.maxY))
    return CGRect(origin: CGPoint(x: topLeft.x, y: topLeft.y - frame.height), size: frame.size)
  }

  /// Get the popUp button associated with an NSMenu.
  ///
  /// There's no public API to programmatically show the menu assigned to an NSToolbarItem.
  func popUpButton(with menuIdentifier: NSUserInterfaceItemIdentifier) -> NSPopUpButton? {
    titlebarContainerView?.firstDescendant { (button: NSPopUpButton) in
      button.menu?.identifier == menuIdentifier
    }
  }

  /// Returns the underlying view of an NSToolbarItem, your trustworthy friend.
  ///
  /// There's something called `NSToolbarItem.view`, it's non-nil only when we overwrite it.
  func toolbarButton(with itemIdentifier: NSToolbarItem.Identifier) -> NSButton? {
    titlebarContainerView?.firstDescendant { (button: NSButton) in
      guard button.className == "NSToolbarButton" else {
        return false
      }

      guard let item = button.value(forKey: "item") as? NSToolbarItem else {
        return false
      }

      return item.itemIdentifier == itemIdentifier
    }
  }
}

// MARK: - NSSplitView

public extension NSSplitView {
  /// AppKit places a separate titlebar background over each pane of a split view.
  var titlebarBackgroundViews: [NSView] {
    subviews.filter { $0.className == "NSTitlebarBackgroundView" }
  }
}

// MARK: - Private

private extension NSWindow {
  static let writingToolsWindowClassNames = [
    // Writing Tools (legacy): WTAffordanceWindow
    ["WT", "Affordance", "Window"].joined(),
    // Siri AI (new experience): NSCampoLightweightUIHostWindow
    ["NS", "Campo", "LightweightUIHostWindow"].joined(),
  ]

  var titlebarContainerView: NSView? {
    var node = currentHostingWindow.contentView
    while node?.superview != nil {
      node = node?.superview
    }

    return node?.firstDescendant { (view: NSView) in
      view.className == "NSTitlebarContainerView"
    }
  }

  var currentHostingWindow: NSWindow {
    guard NSApp.presentationOptions.contains(.fullScreen) else {
      return self
    }

    // [macOS 26] Revisit this later (#1281)
    for window in NSApp.windows {
      // NSToolbarFullScreenWindow is used when the app is in full-screen mode
      if window.isMainWindow && window.className.hasPrefix("NSToolbarFullScreen") {
        return window
      }
    }

    return self
  }
}
