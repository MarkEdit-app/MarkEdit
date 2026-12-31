//
//  EditorPreloader.swift
//  MarkEditMac
//
//  Created by cyan on 12/15/22.
//

import AppKit
import MarkEditCore
import MarkEditKit
import WebKit

/**
 Preloads an `EditorViewController` so the next document can open without paying the WebView load cost.
 */
@MainActor
final class EditorPreloader {
  static let shared = EditorPreloader()

  func scheduleWarmUp(after delay: TimeInterval = 0) {
    guard !ApplicationEnvironment.isRunningTests else {
      return
    }

    // Let the presenting UI proceed without waiting for editor construction
    DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
      self.warmUp()
    }
  }

  func warmUp() {
    // Deliberately synchronous, AppKit doesn't drain the main queue until the app finishes launching
    if preloadedController == nil {
      preloadedController = EditorViewController()
    } else {
      // A new document may need the editor before its delayed preload fires
      _ = preloadedController?.webView
    }
  }

  /// Wait only for navigation so the window can appear while the editor initializes.
  func prepareViewController() async {
    warmUp()
    await preloadedController?.waitUntilNavigationFinished()
  }

  func takeViewController() -> EditorViewController {
    let controller = preloadedController ?? EditorViewController()
    preloadedController = EditorViewController(preloadDelay: 0.2)

    return controller
  }

  /// All editors, whether with or without a visible window.
  func viewControllers() -> [EditorViewController] {
    let windows = NSApp.windows.compactMap {
      $0 as? EditorWindow
    }

    let controllers = windows.flatMap { window -> [EditorViewController] in
      if let workspace = window.contentViewController as? WorkspaceViewController {
        return workspace.editors
      }

      return [window.activeEditor].compactMap { $0 }
    }

    return controllers.filter { $0 !== preloadedController } + [preloadedController].compactMap { $0 }
  }

  // MARK: - Private

  private var preloadedController: EditorViewController?

  private init() {}
}
