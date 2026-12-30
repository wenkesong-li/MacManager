import SwiftUI
import MacCleanKit

/// Search is read-only. Opening a result never initiates an operation.
struct ToolFinder: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss
    @AppStorage("sidebar.layout.v1") private var layout = SidebarLayout()
    @AppStorage("homeTools") private var homeTools = HomeTools.defaults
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
                ManagerSymbol("magnifyingglass").font(.title2).foregroundStyle(Color.managerAccent)
                    .accessibilityHidden(true)
                TextField(L10n.tr("搜索工具或功能", "Find a tool or feature"), text: $query)
                    .textFieldStyle(.plain).font(.system(size: 17)).focused($typing)
                    .onSubmit { if let highlight { launch(highlight) } }
                    .onKeyPress(.downArrow) { move(1, in: pages, from: highlight) }
                    .onKeyPress(.upArrow) { move(-1, in: pages, from: highlight) }
                    .onExitCommand { dismiss() }
                if !query.isEmpty {
                    Button { query = ""; typing = true } label: {
                        ManagerSymbol("xmark.circle.fill")
                    }
                    .buttonStyle(ToolIconStyle(compact: true))
                    .help(L10n.tr("清空搜索", "Clear search"))
                    .accessibilityLabel(L10n.tr("清空搜索", "Clear search"))
                }
                Button(L10n.tr("取消", "Cancel")) { dismiss() }
                    .buttonStyle(ToolActionStyle(.secondary, compact: true))
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 17).padding(.vertical, 14)
            .background(Color.managerAccent.opacity(0.045))
            Divider()
            if pages.isEmpty {
                ToolEmptyState.search(text: query)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(pages) { item in
                                if browsing, let section = sectionHeading(item) {
                                    Text(section).font(.callout.weight(.semibold)).foregroundStyle(Color.managerMuted)
                                        .padding(.horizontal, 10).padding(.top, 10).padding(.bottom, 4)
                                        .accessibilityAddTraits(.isHeader)
                                }
                                row(item, active: item == highlight).id(item)
                            }
                        }
                        .padding(10)
                    }
                    .onChange(of: highlight) { _, value in
                        if let value { proxy.scrollTo(value) }
                    }
                    .onChange(of: query) { _, _ in
                        if !browsing, let first = pages.first { proxy.scrollTo(first, anchor: .top) }
                    }
                    .id(browsing)
                }
            }
            Divider()
            HStack {
                Text(L10n.tr("↑ ↓  选择    ↩  打开", "↑ ↓  Select     ↩  Open"))
                Spacer()
                Text(L10n.format("\(pages.count) 个工具", "\(pages.count) tools")).monospacedDigit()
                    .fixedSize()
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Color.managerMuted.opacity(0.08), in: Capsule())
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
                ToolGlyph(item: item, size: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item == .smartScan ? item.sidebarTitle : item.title)
                        .font(.system(size: 14, weight: active ? .semibold : .medium))
                        .foregroundStyle(active ? Color.managerAccent : Color.primary)
                        .fixedSize(horizontal: false, vertical: true)
                    if item.title != item.sidebarParent.sidebarTitle && item != .smartScan {
                        Text(item.sidebarParent.sidebarTitle).font(.caption).foregroundStyle(Color.managerMuted)
                    }
                }
                .layoutPriority(1)
                Spacer(minLength: 4)
                if layout.hidden.contains(item) {
                    ManagerSymbol("eye.slash").foregroundStyle(.secondary)
                        .help(L10n.tr("已在侧栏隐藏", "Hidden from sidebar"))
                }
                if let binding = ShortcutCenter.shared.active(.page(item)) {
                    Text(binding.display)
                        .font(.callout.weight(.medium).monospacedDigit())
                        .foregroundStyle(Color.managerMuted)
                        .padding(.horizontal, 6).padding(.vertical, 3)
                        .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
                        .fixedSize()
                }
                ManagerSymbol(item.opensInOwnWindow ? "arrow.up.right" : "return")
                    .accessibilityHidden(true)
                    .foregroundStyle(Color.managerAccent).opacity(active || item.opensInOwnWindow ? 1 : 0)
            }
            .padding(.horizontal, 11).padding(.vertical, 7).frame(minHeight: 46)
            .background(Color.managerAccent.opacity(active ? 0.105 : 0), in: RoundedRectangle(cornerRadius: 9))
            .overlay {
                if active {
                    RoundedRectangle(cornerRadius: 9)
                        .strokeBorder(Color.managerAccent.opacity(0.23)).allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
            .modifier(ToolFeedback(radius: 9, tint: .managerAccent))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
        .help(item.launchHelp)
        .contextMenu {
            if item != .smartScan && item != .settings {
                Button(HomeTools.toggleTitle(item, homeTools)) { HomeTools.toggle(item, in: &homeTools) }
                if !item.opensInOwnWindow && state.launchRelatedTool == nil {
                    Button(L10n.tr("在独立窗口打开", "Open in separate window")) {
                        dismiss()
                        DispatchQueue.main.async { ManagerStatus.shared.openTool(item) }
                    }
                }
            }
        }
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
