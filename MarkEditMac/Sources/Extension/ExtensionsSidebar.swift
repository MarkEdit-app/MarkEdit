import ExtensionCore
import SwiftUI

struct ExtensionsSidebar: View {
  private static let destinations: [ExtensionsModel.Mode] = [
    .discover,
    .featured,
    .installed,
    .updates,
  ]

  private static let categoryModes: [ExtensionsModel.Mode] = [
    .extensions,
    .themes,
  ] + ExtensionEntry.Group.allCases.map(ExtensionsModel.Mode.group)

  private static let iconColumnWidth: Double = 16
  private static let iconSpacing: Double = 12
  private static let nativeCellInset: Double = 6

  @Environment(\.controlActiveState)
  private var controlActiveState
  @Bindable var model: ExtensionsModel

  let searchField: NSSearchField
  let focusSidebarList: () -> Void

  var preferredWidth: Double {
    func textWidth(_ title: String) -> Double {
      ceil((title as NSString).size(withAttributes: [
        .font: NSFont.preferredFont(forTextStyle: .body),
      ]).width)
    }

    let modes = Self.destinations + Self.categoryModes
    let rowWidths = modes.map { mode in
      let badgeWidth = mode == .updates
        ? textWidth(max(999, model.availableUpdateCount).formatted()) + 16
        : 0

      return Self.iconColumnWidth + Self.iconSpacing + textWidth(mode.title) + badgeWidth
    }

    let listInsets: Double = 40
    return max(240, listInsets + max(textWidth(Localized.Extension.categories), rowWidths.max() ?? 0))
  }

  var body: some View {
    List(selection: $model.sidebarSelection) {
      ForEach(Self.destinations, id: \.self) { mode in
        row(mode)
      }

      Section(Localized.Extension.categories) {
        ForEach(Self.categoryModes, id: \.self) { mode in
          row(mode)
        }
      }
    }
    .listStyle(.sidebar)
    .safeAreaInset(edge: .top, spacing: 4) {
      SidebarSearchField(field: searchField, text: model.searchQuery)
        .controlSize(.large)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
  }
}

// MARK: - Private

private extension ExtensionsSidebar {
  func row(_ mode: ExtensionsModel.Mode) -> some View {
    Button {
      model.sidebarSelection = mode
      focusSidebarList()
    } label: {
      HStack(spacing: Self.iconSpacing) {
        Image(systemName: mode.icon)
          .imageScale(.large)
          .symbolRenderingMode(.monochrome)
          .foregroundColor(
            model.sidebarHasFocus &&
            model.sidebarSelection == mode &&
            controlActiveState != .inactive ? nil : .accentColor
          )
          .frame(width: Self.iconColumnWidth)
          .accessibilityHidden(true)
        Text(mode.title)
          .lineLimit(nil)
          .fixedSize(horizontal: false, vertical: true)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .badge(mode == .updates ? model.availableUpdateCount : 0)
    .badgeProminence(.increased)
    .listRowInsets(EdgeInsets(
      top: 0,
      leading: Self.iconSpacing - Self.nativeCellInset,
      bottom: 0,
      trailing: 0
    ))
    .tag(mode)
  }
}

private struct SidebarSearchField: NSViewRepresentable {
  let field: NSSearchField
  let text: String

  func makeNSView(context: Context) -> NSSearchField { field }
  func updateNSView(_ field: NSSearchField, context: Context) {
    if field.stringValue != text {
      field.stringValue = text
    }
  }
}
