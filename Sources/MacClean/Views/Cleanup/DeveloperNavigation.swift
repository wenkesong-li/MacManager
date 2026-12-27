import SwiftUI
import MacCleanKit

/// Each tab keeps its own scan, selection and shortcuts when navigating.
struct DeveloperNavigation: View {
    @Environment(AppState.self) private var state
    let page: SidebarItem

    var body: some View {
        HStack(spacing: 4) {
            tab(.diskHogs, L10n.tr("开发工具", "Developer tools"), "hammer")
            tab(.devControl, SidebarItem.devControl.title, "switch.2")
            tab(.skills, SidebarItem.skills.title, "sparkles.rectangle.stack")
            tab(.aiBuilds, SidebarItem.aiBuilds.title, "shippingbox")
        }
        .padding(5)
        .toolSurface()
        .accessibilityElement(children: .contain)
    }

    private func tab(_ id: SidebarItem, _ title: String, _ icon: String) -> some View {
        let current = page == id
        return Button {
            state.selectedSidebarItem = id
        } label: {
            HStack(spacing: 7) {
                Image(systemName: icon)
                Text(title).lineLimit(1).minimumScaleFactor(0.78)
            }
            .font(.system(size: 13, weight: current ? .semibold : .medium))
            .frame(maxWidth: .infinity, minHeight: 34)
            .foregroundStyle(current ? Color.white : Color.primary)
            .background(current ? Color(red: 0.32, green: 0.30, blue: 0.82) : .clear,
                        in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .modifier(ToolFeedback(radius: 11))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(current ? .isSelected : [])
    }
}
