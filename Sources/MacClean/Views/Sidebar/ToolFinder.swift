import SwiftUI
import MacCleanKit

/// Search is read-only. Opening a result never initiates an operation.
struct ToolFinder: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss
    @AppStorage("sidebar.layout.v1") private var layout = SidebarLayout()
    @State private var query = ""
    @State private var choice: SidebarItem?
    @FocusState private var typing: Bool

    private var browsing: Bool { query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var results: [SidebarItem] {
        if !browsing { return SidebarItem.ToolQuery(query).results }
        let order = state.workspace.recent + layout.groups.flatMap { layout.all(in: $0) } + [.settings]
        var used = Set<SidebarItem>()
        return order.filter { used.insert($0).inserted }
    }

    var body: some View {
        let pages = results
        let highlight = choice.flatMap { pages.contains($0) ? $0 : nil } ?? pages.first
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass").font(.title2).foregroundStyle(Color.managerAccent)
                TextField(L10n.tr("搜索工具或功能", "Find a tool or feature"), text: $query)
                    .textFieldStyle(.plain).font(.system(size: 17)).focused($typing)
                    .onSubmit { if let highlight { launch(highlight) } }
                    .onKeyPress(.downArrow) { move(1, in: pages, from: highlight) }
                    .onKeyPress(.upArrow) { move(-1, in: pages, from: highlight) }
                    .onExitCommand { dismiss() }
                if !query.isEmpty {
                    Button { query = ""; typing = true } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .buttonStyle(ToolIconStyle(compact: true))
                    .help(L10n.tr("清空搜索", "Clear search"))
                    .accessibilityLabel(L10n.tr("清空搜索", "Clear search"))
                }
                Button(L10n.tr("取消", "Cancel")) { dismiss() }
                    .buttonStyle(ToolActionStyle(.secondary, compact: true))
                    .keyboardShortcut(.cancelAction)
            }
            .padding(17)
            Divider()
            if pages.isEmpty {
                ContentUnavailableView.search(text: query)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(pages) { item in
                                if browsing, let section = sectionHeading(item) {
                                    Text(section).font(.caption.bold()).foregroundStyle(Color.managerMuted)
                                        .padding(.horizontal, 10).padding(.top, 10).padding(.bottom, 4)
                                }
                                row(item, active: item == highlight).id(item)
                            }
                        }
                        .padding(10)
                    }
                    .onChange(of: highlight) { _, value in
                        if let value { proxy.scrollTo(value) }
                    }
                    .id(browsing)
                }
            }
            Divider()
            HStack {
                Text(L10n.tr("↑ ↓  选择    ↩  打开", "↑ ↓  Select     ↩  Open"))
                Spacer()
                Text(L10n.tr("\(pages.count) 个工具", "\(pages.count) tools")).monospacedDigit()
            }
            .font(.callout).foregroundStyle(Color.managerMuted)
            .padding(.horizontal, 18).padding(.vertical, 10)
        }
        .background(Color.managerPanel)
        .frame(width: 540, height: 430)
        .onAppear { typing = true }
        // Reset even across an empty result set, when the scroll view is absent.
        .onChange(of: query) { choice = nil }
    }

    private func sectionHeading(_ item: SidebarItem) -> String? {
        let recent = state.workspace.recent
        if item == recent.first { return L10n.tr("最近使用", "Recently used") }
        if recent.contains(item) { return nil }
        if item == .settings { return L10n.tr("偏好设置", "Preferences") }
        guard let group = layout.group(of: item),
              layout.all(in: group).first(where: { !recent.contains($0) }) == item else { return nil }
        return group.title
    }

    private func row(_ item: SidebarItem, active: Bool) -> some View {
        Button { launch(item) } label: {
            HStack(spacing: 11) {
                ToolGlyph(item: item, size: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item == .smartScan ? item.sidebarTitle : item.title)
                        .font(.system(size: 14, weight: .medium))
                        .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    if item.title != item.sidebarParent.sidebarTitle && item != .smartScan {
                        Text(item.sidebarParent.sidebarTitle).font(.caption).foregroundStyle(Color.managerMuted)
                    }
                }
                .layoutPriority(1)
                Spacer(minLength: 4)
                if layout.hidden.contains(item) {
                    Image(systemName: "eye.slash").foregroundStyle(.secondary)
                        .help(L10n.tr("已在侧栏隐藏", "Hidden from sidebar"))
                }
                if let binding = ShortcutCenter.shared.active(.page(item)) {
                    Text(binding.display).monospaced().foregroundStyle(.secondary)
                }
                Image(systemName: item.opensInOwnWindow ? "arrow.up.right" : "return")
                    .accessibilityHidden(true)
                    .foregroundStyle(Color.managerAccent).opacity(active || item.opensInOwnWindow ? 1 : 0)
            }
            .padding(.horizontal, 10).padding(.vertical, 5).frame(minHeight: 42)
            .background(Color.managerAccent.opacity(active ? 0.105 : 0), in: RoundedRectangle(cornerRadius: 9))
            .contentShape(Rectangle())
            .modifier(ToolFeedback(radius: 9, tint: .managerAccent))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
        .help(item.launchHelp)
    }

    private func move(_ delta: Int, in pages: [SidebarItem], from current: SidebarItem?) -> KeyPress.Result {
        guard let current, let index = pages.firstIndex(of: current) else { return .ignored }
        choice = pages[(index + delta + pages.count) % pages.count]
        return .handled
    }

    private func launch(_ item: SidebarItem) {
        dismiss()
        if item.opensInOwnWindow || state.launchRelatedTool != nil {
            DispatchQueue.main.async { ManagerStatus.shared.open(item) }
        } else {
            state.workspace.show(item)
        }
    }
}
