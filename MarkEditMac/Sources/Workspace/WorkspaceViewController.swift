//
//  WorkspaceViewController.swift
//  MarkEditMac
//
//  Created by cyan on 12/20/26.
//

import AppKit
import AppKitExtensions
import MarkEditKit
import QuickLookUI
import SharedUI
import SwiftUI

final class WorkspaceViewController: NSSplitViewController {
  static let sidebarControls: [NSToolbarItem.Identifier] = [.toggleSidebar, .sidebarTrackingSeparator]
  static let sidebarItems: [NSToolbarItem.Identifier] = [.flexibleSpace] + sidebarControls
  static let openExternallyItem = NSToolbarItem.Identifier("OpenExternally")

  let root: WorkspaceNode
  let outline = WorkspaceOutlineView()
  let detail = NSViewController()

  weak var currentEditor: EditorViewController?
  var editors = [EditorViewController]() // Must be strong references
  var selectionID = 0
  var pendingURL: URL?
  var pendingFocusURL: URL?
  var reopenTask: Task<Void, Never>?

  var isClosing = false
  var closeSnapshot: CloseSnapshot?
  var closeWaiters = [CheckedContinuation<Bool, Never>]()

  var isUpdatingOutline = false
  var refreshTask: Task<Void, Never>?
  var pendingReveal: (url: URL, rename: Bool, expand: Bool)?

  var previewView: QLPreviewView?
  var previewURL: URL?
  var previewReference: NSURL?

  var visibleURL: URL? {
    currentEditor?.document?.fileURL ?? previewURL
  }

  private(set) weak var document: WorkspaceDocument?
  private var isOpeningDefaultFile = false

  private let placeholder = NSHostingView(rootView: EmptyStateView(
    message: Localized.Workspace.noDocumentSelected,
    systemImage: Icons.doc
  ))

  init(root: URL, workspace: WorkspaceDocument) {
    self.root = WorkspaceNode(url: root, kind: .folder)
    document = workspace
    super.init(nibName: nil, bundle: nil)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func viewDidLoad() {
    super.viewDidLoad()
    splitView.isVertical = true
    splitView.dividerStyle = .thin
    splitView.autosaveName = "WorkspaceSidebar"
    configureSidebar()

    let scroll = NSScrollView(frame: CGRect(x: 0, y: 0, width: 230, height: view.bounds.height))
    scroll.hasVerticalScroller = true
    scroll.drawsBackground = false
    scroll.documentView = outline
    outline.sizeLastColumnToFit()

    let sidebar = NSViewController()
    sidebar.view = scroll

    let item = NSSplitViewItem(sidebarWithViewController: sidebar)
    item.minimumThickness = 150
    item.maximumThickness = 420
    item.preferredThicknessFraction = 0.24
    item.canCollapseFromWindowResize = false
    addSplitViewItem(item)

    detail.view = NSView()
    placeholder.sizingOptions = [.intrinsicContentSize]
    placeholder.translatesAutoresizingMaskIntoConstraints = false
    detail.view.addSubview(placeholder)
    NSLayoutConstraint.activate([
      placeholder.leadingAnchor.constraint(equalTo: detail.view.leadingAnchor),
      placeholder.trailingAnchor.constraint(equalTo: detail.view.trailingAnchor),
      placeholder.centerYAnchor.constraint(
        equalTo: detail.view.safeAreaLayoutGuide.centerYAnchor,
        constant: -EmptyStateView.opticalOffset
      ),
    ])

    addSplitViewItem(NSSplitViewItem(viewController: detail))
    loadChildren(of: root, animated: false)
  }

  override func viewDidAppear() {
    super.viewDidAppear()
    updateColors(.current, backgroundColor: currentEditor?.webBackgroundColor)

    // Keep focus on the window until the initial editor can take it
    view.window?.makeFirstResponder(isOpeningDefaultFile ? nil : outline)
  }

  override func supplementalTarget(forAction action: Selector, sender: Any?) -> Any? {
    if let editor = currentEditor {
      if editor.canHandleWorkspaceAction(action) {
        return editor
      }

      if let document = editor.document, document.responds(to: action) {
        return document
      }
    }

    return super.supplementalTarget(forAction: action, sender: sender)
  }
}

// MARK: - Exposed Methods

extension WorkspaceViewController {
  func workspaceDidClose() {
    isClosing = true
    cancelPendingSelection()
    refreshTask?.cancel()
    document = nil

    for document in editors.compactMap(\.document) {
      document.close()
    }
  }

  func updateDetail() {
    let editor = currentEditor
    let previous = detail.children.first as? EditorViewController
    let keepFocus = (view.window?.firstResponder as? NSView)?.isDescendant(of: outline) == true

    if previous !== editor {
      previous?.removeFloatingUIElements()
      previous?.bridge.core.handleFocusLost()
      previous?.view.removeFromSuperview()
      previous?.removeFromParent()

      if let editor {
        detail.view.layerBackgroundColor = nil
        detail.addChild(editor)
        editor.view.frame = detail.view.bounds
        editor.view.autoresizingMask = [.width, .height]
        detail.view.addSubview(editor.view)
        editor.configureToolbar()
        editor.resetUserDefinedMenuItems()
      }
    }

    placeholder.isHidden = editor != nil || previewURL != nil
    if editor == nil, previewURL == nil || previewView == nil {
      view.window?.toolbar = makeWorkspaceToolbar()
      updateColors(.current)
    }

    updatePreview(previewURL)
    if !keepFocus {
      if let editor {
        editor.refreshEditFocus()
      } else {
        view.window?.makeFirstResponder(outline)
      }
    }

    view.window?.windowController?.synchronizeWindowTitleWithDocumentName()
    reveal(visibleURL)
  }

  func updateColors(_ theme: AppTheme, backgroundColor: NSColor? = nil) {
    let color = backgroundColor ?? theme.windowBackground
    let tinted = theme.prefersTintedColors || color.isTintedColor
    if currentEditor == nil {
      view.window?.appearance = theme.resolvedAppearance
      (view.window as? EditorWindow)?.toolbarTintColor = tinted ? color : nil
      detail.view.layerBackgroundColor = color
    }

    // In fullscreen AppKit hosts the toolbar in a separate window above both panes
    if let window = view.window, window.styleMask.contains(.fullScreen), window.isMainWindow {
      window.titlebarView?.layerBackgroundColor = color
    }

    let tint = tinted ? color.withAlphaComponent(0.2).resolvedColor() : nil
    let ancestors = sequence(first: outline as NSView) { $0.superview }
    if let glass = (ancestors.first { $0 is NSGlassEffectView }) as? NSGlassEffectView {
      glass.tintColor = tint
    } else {
      outline.backgroundColor = tint ?? .clear
    }
  }

  func makeWorkspaceToolbar() -> NSToolbar {
    let identifier = previewURL == nil ? "WorkspaceToolbar" : "WorkspacePreviewToolbar"
    let toolbar = NSToolbar(identifier: identifier)
    toolbar.displayMode = .iconOnly
    toolbar.delegate = self
    return toolbar
  }

  func openDefaultFile(matching matches: @escaping (URL) -> Bool, encoding: EditorTextEncoding?) {
    isOpeningDefaultFile = true
    placeholder.isHidden = true

    performAction(refreshSidebar: false) { tab in
      defer {
        tab.isOpeningDefaultFile = false
        tab.placeholder.isHidden = tab.visibleURL != nil

        if !tab.isClosing, tab.visibleURL == nil,
           let window = tab.view.window, window.firstResponder === window {
          window.makeFirstResponder(tab.outline)
        }
      }

      // A sidebar refresh can cancel and replace the initial listing
      while let load = tab.root.load {
        await load.value
        if load == tab.root.load {
          break
        }
      }

      guard tab.selectionID == 0, !tab.isClosing else {
        return
      }

      guard let file = (tab.root.children.first { $0.kind == .document && matches($0.url) }) else {
        return
      }

      let controller = NSDocumentController.shared as? AppDocumentController
      let registered = controller?.registerOpenEncoding(encoding, for: file.url) == true
      defer {
        // A cancelled or failed open may never reach the document's read method
        if registered {
          _ = AppDocumentController.takeEncoding(for: file.url)
        }
      }

      try await tab.openMember(at: file.url)
    }
  }
}

// MARK: - NSToolbarDelegate

extension WorkspaceViewController: NSToolbarDelegate {
  func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
    Self.sidebarItems + (previewURL == nil ? [] : [.flexibleSpace, Self.openExternallyItem])
  }

  func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
    toolbarDefaultItemIdentifiers(toolbar)
  }

  func toolbar(
    _ toolbar: NSToolbar,
    itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
    willBeInsertedIntoToolbar flag: Bool
  ) -> NSToolbarItem? {
    guard itemIdentifier == Self.openExternallyItem, let url = previewURL else {
      return nil
    }

    let item = NSToolbarItem(itemIdentifier: itemIdentifier)
    item.label = externalOpenTitle(for: url)
    item.target = self
    item.action = #selector(openPreviewExternally)
    item.view = NSButton(title: item.label, target: self, action: item.action)
    return item
  }
}
