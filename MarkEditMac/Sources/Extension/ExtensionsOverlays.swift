//
//  ExtensionsOverlays.swift
//  MarkEditMac
//
//  Created by cyan on 7/16/26.
//

import SwiftUI
import SharedUI

/// Loading / empty / registry-error state shown over the (otherwise empty) list.
struct ExtensionsStateView: View {
  let model: ExtensionsModel

  var body: some View {
    if let loadingMessage = model.loadingMessage {
      LabeledProgressView(
        title: loadingMessage,
        progress: model.updateProgress.map {
          Double($0.completed) / Double($0.total)
        }
      )
    } else if (model.phase == .idle || model.phase == .loading) && !model.hasLoadedIndex {
      // Only spin on a cold start with no catalog yet
      ProgressView()
    } else if model.items.isEmpty {
      // Gate on the live item count so a mode switch doesn't flash a stale empty message
      EmptyStateView(
        message: emptyMessage,
        systemImage: isRegistryError ? Icons.cupAndHeatWaves : Icons.puzzlepieceExtension,
        action: isRegistryError ? retryButton : nil
      )
    }
  }
}

/// Bottom bar showing information like "relaunch needed".
struct ExtensionsInfoBar: View {
  let model: ExtensionsModel

  var body: some View {
    if model.pendingRelaunch {
      ActionableInfoBar(
        message: Localized.Extension.relaunchNotice,
        systemImage: Icons.lightbulbMaxFill,
        iconColor: .yellow
      ) {
        Button(Localized.Extension.relaunchButton) {
          model.relaunch()
        }
      }
    }
  }
}

// MARK: - Private

private extension ExtensionsStateView {
  var retryButton: Button<Text> {
    Button(Localized.Extension.retry) {
      Task {
        await model.load(forceRefresh: true)
      }
    }
  }

  var isRegistryError: Bool {
    model.sidebarSelection?.isLocalList != true && model.phase == .failed
  }

  var emptyMessage: String {
    if isRegistryError {
      return Localized.Extension.registryUnreachable
    }

    return model.sidebarSelection?.emptyMessage ?? Localized.Extension.emptyCatalog
  }
}
