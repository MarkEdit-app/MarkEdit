//
//  WorkspaceViewController+Closing.swift
//  MarkEditMac
//
//  Created by cyan on 12/22/26.
//

import AppKit

extension WorkspaceViewController {
  struct CloseSnapshot {
    let fileURL: URL?
  }

  func prepareToSwitch(request: Int) async throws {
    await currentEditor?.document?.waitForWorkspaceSave()
    guard request == selectionID, !isClosing, view.window?.attachedSheet == nil else {
      throw CancellationError()
    }

    guard let member = currentEditor?.document, !member.closeAlwaysConfirmsChanges else {
      return
    }

    let allowed = await reviewChanges(in: member)
    guard request == selectionID, !isClosing, currentEditor?.document === member else {
      throw CancellationError()
    }

    guard allowed else {
      reveal(member.fileURL)
      throw CancellationError()
    }
  }

  func reviewForClose() async -> Bool {
    guard !isClosing else {
      return false
    }

    isClosing = true
    defer {
      isClosing = false
    }

    cancelPendingSelection()
    let visible = currentEditor
    let snapshot = CloseSnapshot(fileURL: visible?.document?.fileURL)
    let members = [visible].compactMap { $0 } + editors.filter { $0 !== visible }

    for editor in members {
      await editor.document?.waitForWorkspaceSave()
      guard let member = editor.document, member.workspace === self, member.hasPendingWorkspaceChanges else {
        continue
      }

      if editor !== currentEditor {
        activate(editor)
      }

      guard await reviewChanges(in: member) else {
        updateEditedState()
        return false
      }
    }

    // Reviewing hidden edits may have replaced the original file or preview
    closeSnapshot = snapshot
    return true
  }
}

// MARK: - Private

private extension WorkspaceViewController {
  func reviewChanges(in member: EditorDocument) async -> Bool {
    guard !closeWaiters.isEmpty || member.hasPendingWorkspaceChanges else {
      return true
    }

    // Rapid selections and window close must share one AppKit save or confirmation
    let allowed = await withCheckedContinuation { continuation in
      closeWaiters.append(continuation)
      if closeWaiters.count == 1 {
        member.canClose(
          withDelegate: self,
          shouldClose: #selector(reviewed(_:shouldClose:contextInfo:)),
          contextInfo: nil
        )
      }
    }

    await member.waitForWorkspaceSave()
    return allowed && (member.closeAlwaysConfirmsChanges || !member.needsWorkspaceReview)
  }

  @objc func reviewed(
    _ document: NSDocument,
    shouldClose: Bool,
    contextInfo: UnsafeMutableRawPointer?
  ) {
    let waiters = closeWaiters
    closeWaiters.removeAll()
    waiters.forEach {
      $0.resume(returning: shouldClose)
    }
  }
}
