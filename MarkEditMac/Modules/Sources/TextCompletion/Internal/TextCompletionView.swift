//
//  TextCompletionView.swift
//
//  Created by cyan on 3/3/23.
//

import AppKit
import SwiftUI

@MainActor
struct TextCompletionView: View {
  private var state: TextCompletionState
  private let localizable: TextCompletionLocalizable
  private let commitCompletion: @MainActor () -> Void

  private enum Constants {
    static let fontSize: Double = 14
    static let minimumItemWidth: Double = 112
    static let maximumItemWidth: Double = 320
    static let itemHeight: Double = 24
    static let itemPadding: Double = 4
  }

  init(
    state: TextCompletionState,
    localizable: TextCompletionLocalizable,
    commitCompletion: @escaping @MainActor () -> Void
  ) {
    self.state = state
    self.localizable = localizable
    self.commitCompletion = commitCompletion
  }

  var body: some View {
    VStack {
      ScrollViewReader { scrollView in
        ScrollView(showsIndicators: false) {
          VStack(spacing: 0) {
            ForEach(0..<state.items.count, id: \.self) { index in
              ZStack(alignment: .leading) {
                if index == state.selectedIndex {
                  Color.accentColor.clipShape(RoundedRectangle(
                    cornerRadius: 5.5,
                    style: .continuous
                  ))
                }

                Text({
                  var text = AttributedString(state.items[index])
                  if !state.query.isEmpty, let range = text.range(of: state.query, options: .caseInsensitive) {
                    text[range].font = .system(size: Constants.fontSize, weight: .medium)

                    if index != state.selectedIndex {
                      text[range].foregroundColor = .primary
                    }
                  }

                  return text
                }())
                .font(.system(size: Constants.fontSize))
                .lineLimit(1)
                .foregroundColor(index == state.selectedIndex ? .white : .primary.opacity(0.75))
                .padding([.leading, .trailing], Constants.itemPadding + 2)
              }
              .frame(
                maxWidth: .infinity,
                idealHeight: Constants.itemHeight,
                alignment: .leading
              )
              .accessibilityHint(index == state.selectedIndex ? localizable.selectedHint : "")
              .contentShape(Rectangle())
              .simultaneousGesture(
                selectionDragGesture.onChanged { _ in
                  state.selectedIndex = index
                }
                .onEnded {
                  let bounds = CGRect(
                    x: 0,
                    y: 0,
                    width: Constants.minimumItemWidth + 4,
                    height: Constants.itemHeight
                  )

                  if bounds.contains($0.location) {
                    commitCompletion()
                  }
                }
              )
              .simultaneousGesture(completionTapGesture(index: index))
            }
          }
        }
        .contentMargins(.vertical, Constants.itemPadding, for: .scrollContent)
        .onChange(of: state.selectedIndex) {
          scrollView.scrollTo(state.selectedIndex)
        }
      }
    }
    .padding(.horizontal, Constants.itemPadding)
    .onHover { isHovered in
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) {
        if isHovered {
          NSCursor.arrow.push()
        } else {
          NSCursor.pop()
        }
      }
    }
  }

  static func panelSize(itemCount: Int, preferredWidth: Double) -> CGSize {
    let width = min(max(preferredWidth, Constants.minimumItemWidth), Constants.maximumItemWidth)
    let height = Double(min(8, itemCount)) * Constants.itemHeight
    return CGSize(
      width: width + 2 * Constants.itemPadding,
      height: height + 2 * Constants.itemPadding
    )
  }
}

// MARK: - Private

private extension TextCompletionView {
  var selectionDragGesture: DragGesture {
    if #available(macOS 27.0, *) {
      // Finger drags belong to the scroll view, not row selection
      DragGesture(minimumDistance: 0, inputKinds: .pointer)
    } else {
      DragGesture(minimumDistance: 0)
    }
  }

  func completionTapGesture(index: Int) -> (some Gesture)? {
    if #available(macOS 27.0, *) {
      SpatialTapGesture(inputKinds: .directTouch).onEnded { _ in
        state.selectedIndex = index
        commitCompletion()
      }
    } else {
      nil
    }
  }
}
