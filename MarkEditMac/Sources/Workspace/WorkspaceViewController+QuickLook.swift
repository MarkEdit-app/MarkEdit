//
//  WorkspaceViewController+QuickLook.swift
//  MarkEditMac
//
//  Created by cyan on 12/21/26.
//

import AppKit
import AppKitExtensions
import MarkEditKit
import QuickLookUI

extension WorkspaceViewController {
  func openPreview(at url: URL, request: Int, inNewTab: Bool = false) async throws {
    if inNewTab {
      guard let document, let window = view.window, !isClosing else {
        throw CancellationError()
      }

      try await document.openTab(relativeTo: window) { tab in
        tab.activate(nil, preview: url)
      }
    } else {
      try await prepareToSwitch(request: request)
      activate(nil, preview: url)
    }
  }

  func updatePreview(_ url: URL?) {
    // Bridging a file reference to Swift URL converts it back to a fixed path
    previewReference = url.flatMap {
      CFURLCreateFileReferenceURL(nil, $0 as CFURL, nil)?.takeRetainedValue()
    }

    guard let url else {
      previewView?.close()
      previewView?.removeFromSuperview()
      previewView = nil
      return
    }

    if previewView == nil {
      guard let preview = QLPreviewView(frame: detail.view.bounds, style: .normal) else {
        return Logger.log(.error, "Could not create Quick Look preview")
      }

      preview.autostarts = false
      preview.translatesAutoresizingMaskIntoConstraints = false
      detail.view.addSubview(preview)
      NSLayoutConstraint.activate([
        preview.leadingAnchor.constraint(equalTo: detail.view.leadingAnchor),
        preview.trailingAnchor.constraint(equalTo: detail.view.trailingAnchor),
        preview.topAnchor.constraint(equalTo: detail.view.safeAreaLayoutGuide.topAnchor),
        preview.bottomAnchor.constraint(equalTo: detail.view.bottomAnchor),
      ])

      previewView = preview
    } else {
      document?.history.refreshReferences(to: url)

      if let item = (view.window?.toolbar?.items.first {
        $0.itemIdentifier == .openExternally
      }) {
        item.label = externalOpenTitle(for: url)
        (item.view as? NSButton)?.title = item.label
      }
    }

    previewView?.previewItem = url as NSURL
  }

  func reconcilePreview() {
    guard let previewURL else {
      return
    }

    if let moved = previewReference?.filePathURL?.standardizedFileURL {
      guard moved != previewURL.standardizedFileURL else {
        return
      }

      let rootPath = root.url.resolvingSymlinksInPath().standardizedFileURL.pathComponents
      self.previewURL = moved.pathComponents.starts(with: rootPath) ? moved : nil
    } else if FileManager.default.fileExists(atPath: previewURL.path) {
      // An atomic replacement keeps the path but invalidates the URL's cached file identity
      self.previewURL?.removeAllCachedResourceValues()
      updatePreview(self.previewURL)
      previewView?.refreshPreviewItem()
      return
    } else {
      self.previewURL = nil
    }

    updateDetail()
  }

  func externalOpenTitle(for url: URL) -> String {
    if url.pathExtension.lowercased() == "app" {
      return Localized.Workspace.openApp.formatted(url.lastPathComponent)
    }

    guard let appURL = NSWorkspace.shared.urlForApplication(toOpen: url),
          let app = Bundle(url: appURL), app.bundleIdentifier != Bundle.main.bundleIdentifier else {
      return Localized.Workspace.openExternally
    }

    let name = app.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
      ?? app.object(forInfoDictionaryKey: "CFBundleName") as? String
      ?? appURL.deletingPathExtension().lastPathComponent

    return Localized.Workspace.openInApp.formatted(name)
  }

  @objc func openPreviewExternally() {
    if let url = previewURL {
      openExternally(url)
    }
  }

  func openExternally(_ url: URL) {
    if Bundle.main.isDefaultApp(toOpen: url) {
      NSWorkspace.shared.activateFileViewerSelecting([url])
    } else if !NSWorkspace.shared.openOrReveal(url: url) {
      presentError(CocoaError(.fileReadUnknown, userInfo: [NSURLErrorKey: url]))
    }
  }
}
