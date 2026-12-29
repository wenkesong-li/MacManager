import SwiftUI
import MacCleanKit
import UniformTypeIdentifiers

private struct HomeToolDrag: Codable, Transferable {
    let scope: UUID
    let id: String

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .json).visibility(.ownProcess)
    }
}

struct HomePinnedTools: View {
    var columnCount = 4
    var short = false
    @AppStorage(ManagerTheme.key) private var theme: ManagerTheme = .polar
    @Environment(\.reduceWorkspaceMotion) private var reduce
    @AppStorage("homeTools") private var tools = HomeTools.defaults
    @State private var scope = UUID()
    @State private var target: SidebarItem?
    @State private var editing = false
    @State private var hovered: SidebarItem?
    private let learning = HomeToolSuggestions.shared

    var body: some View {
        let pinned = HomeTools.items(tools)
        let automatic = learning.suggestions(excluding: pinned)
        let displayed = pinned + automatic
        VStack(alignment: .leading, spacing: 9) {
            if theme != .dawn {
                HStack {
                    Text(L10n.tr("常用工具", "Pinned tools", "Избранное"))
                        .font(.system(size: 16, weight: .semibold)).accessibilityAddTraits(.isHeader)
                    Spacer()
                    editTools
                }
            }
            if displayed.isEmpty {
                Button { editing = true } label: {
                    Label(L10n.tr("添加常用工具", "Pin tools"), systemImage: "plus.circle")
                        .foregroundStyle(Color.managerAccent).frame(maxWidth: .infinity, minHeight: 62)
                        .toolSurface()
                        .contentShape(Rectangle())
                }
                .buttonStyle(HomeShortcutStyle(radius: 10))
            } else {
                if theme == .dawn {
                    toolGrid(displayed, pinned: pinned)
                        .padding(.horizontal, 19).padding(.vertical, short ? 6 : 12)
                        .frame(maxWidth: 740)
                        .toolSurface()
                        .overlay(alignment: .topTrailing) {
                            editTools.padding(.top, -6).padding(.trailing, -5)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 4)
                } else {
                    toolGrid(displayed, pinned: pinned)
                }
            }
        }
        .animation(reduce ? nil : .smooth(duration: 0.31), value: theme)
        .animation(reduce ? nil : .snappy(duration: 0.26), value: displayed)
        .sheet(isPresented: $editing) {
            HomeToolEditor(pinned: pinned, automatic: learning.enabled) { updated, removed, enabled in
                learning.update(pinned: updated, removed: removed.union(Set(pinned).subtracting(updated)), enabled: enabled)
                save(updated)
            }
        }
    }

    @ViewBuilder private var editTools: some View {
        Button { editing = true } label: {
            if theme == .dawn {
                Image(systemName: "slider.horizontal.3")
                    .frame(width: 28, height: 28)
                    .background(.regularMaterial, in: Circle())
            } else {
                HStack(spacing: 6) {
                    Text(L10n.tr("全部工具", "All tools"))
                    Image(systemName: "chevron.forward").font(.caption.bold())
                }.font(.callout.weight(.semibold))
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(theme.accent)
        .accessibilityLabel(L10n.tr("编辑首页常用工具", "Edit pinned tools"))
        .help(L10n.tr("添加、移除或排序常用工具", "Add, remove or reorder pinned tools"))
    }

    private func toolGrid(_ items: [SidebarItem], pinned: [SidebarItem]) -> some View {
        let column = GridItem(.flexible(minimum: 0), spacing: 8)
        return LazyVGrid(columns: Array(repeating: column, count: columnCount), spacing: 9) {
            ForEach(items) { item in
                shortcut(item, pinned, displayed: items)
            }
        }
    }

    private func shortcut(_ item: SidebarItem, _ pinned: [SidebarItem], displayed: [SidebarItem]) -> some View {
        let recommended = !pinned.contains(item)
        let over = hovered == item && !reduce
        let neighboring = !reduce && theme == .dawn && hovered.map { other in
            guard let a = displayed.firstIndex(of: item), let b = displayed.firstIndex(of: other) else { return false }
            return a / columnCount == b / columnCount && abs(a - b) == 1
        } == true
        let enlarged = theme == .dawn
        return Button { ManagerStatus.shared.open(item) } label: {
            VStack(spacing: 7) {
                ToolGlyph(item: item, size: short ? 39 : enlarged ? 50 : 44)
                    .rotationEffect(.degrees(over ? (theme == .glacier ? -5 : 3) : 0))
                    .scaleEffect(over ? (enlarged ? 1.23 : 1.11) : neighboring ? 1.09 : 1)
                    .offset(y: over ? (enlarged ? -11 : -3) : neighboring ? -5 : 0)
                    .animation(reduce ? nil : .smooth(duration: 0.24), value: hovered)
                Text(item.title).font(.system(size: 13, weight: .medium))
                    .lineLimit(2).multilineTextAlignment(.center).minimumScaleFactor(0.84)
                    .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 5)
            }
            .frame(maxWidth: .infinity, minHeight: short ? 80 : (theme == .polar ? 104 : 93))
            .background {
                if theme == .polar { Color.clear.toolSurface() }
            }
            .overlay(alignment: .topLeading) {
                if recommended {
                    Image(systemName: "sparkles")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(theme.accent).padding(6)
                        .accessibilityHidden(true)
                }
            }
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(theme.accent, lineWidth: target == item ? 2 : 0))
            .contentShape(Rectangle())
        }
        .buttonStyle(HomeShortcutStyle())
        .help(recommended ? item.title + " · " + L10n.tr("自动推荐", "Suggested") : item.launchHelp)
        .accessibilityLabel(recommended ? item.title + " · " + L10n.tr("自动推荐", "Suggested") : item.title)
        .onHover { inside in
            if inside { hovered = item }
            else if hovered == item { hovered = nil }
        }
        .draggable(HomeToolDrag(scope: scope, id: item.deepLinkID)) {
            ToolGlyph(item: item, size: 38).padding(6)
        }
        .dropDestination(for: HomeToolDrag.self) { drops, _ in
            target = nil
            guard drops.count == 1, let drag = drops.first, drag.scope == scope,
                  let source = SidebarItem(deepLinkID: drag.id) else { return false }
            return move(source, to: item)
        } isTargeted: { active in
            if active { target = item }
            else if target == item { target = nil }
        }
        .contextMenu { actions(item, pinned) }
        .accessibilityActions { actions(item, pinned) }
    }

    @ViewBuilder private func actions(_ item: SidebarItem, _ pinned: [SidebarItem]) -> some View {
        if let index = pinned.firstIndex(of: item) {
            if index > 0 {
                Button(L10n.tr("移至首位", "Move to first")) { move(item, to: pinned[0]) }
                Button(L10n.tr("前移一位", "Move earlier")) { move(item, to: pinned[index - 1]) }
            }
            if index + 1 < pinned.count {
                Button(L10n.tr("后移一位", "Move later")) { move(item, to: pinned[index + 1]) }
            }
        }
        Button(HomeTools.toggleTitle(item, tools)) { HomeTools.toggle(item, in: &tools) }
        if !pinned.contains(item) {
            Button(L10n.tr("移除并不再推荐", "Remove and stop suggesting")) {
                learning.update(pinned: pinned, removed: [item], enabled: learning.enabled)
            }
        }
    }

    @discardableResult private func move(_ item: SidebarItem, to destination: SidebarItem) -> Bool {
        var list = HomeTools.items(tools)
        guard item != destination else { return false }
        let suggested = learning.suggestions(excluding: list)
        guard list.contains(destination) || suggested.contains(destination) else { return false }
        let to = list.firstIndex(of: destination) ?? list.count
        if let from = list.firstIndex(of: item) {
            list.remove(at: from)
        } else if !suggested.contains(item) {
            return false
        }
        // Dragging a suggestion into position explicitly pins it.
        list.insert(item, at: min(to, list.count))
        save(list)
        return true
    }

    private func save(_ list: [SidebarItem]) {
        tools = list.map(\.deepLinkID).joined(separator: ",")
    }
}

struct HomeShortcutStyle: ButtonStyle {
    var radius: CGFloat = 16

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .modifier(HomePointerLight(radius: radius, tint: .managerAccent))
            .modifier(ToolFeedback(radius: radius, pressed: configuration.isPressed, tint: .managerAccent))
    }
}

// Keep pointer updates local to a single button and leave its hit area stationary.
private struct HomePointerLight: ViewModifier {
    let radius: CGFloat
    let tint: Color
    @Environment(\.reduceWorkspaceMotion) private var reduce
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.isEnabled) private var enabled
    @State private var point: CGPoint?

    func body(content: Content) -> some View {
        if reduce || !enabled || contrast == .increased {
            content
        } else {
            content
                .overlay {
                    if let point {
                        Circle()
                            .fill(RadialGradient(colors: [tint.opacity(0.16), .clear],
                                                 center: .center, startRadius: 0, endRadius: 87))
                            .frame(width: 174, height: 174)
                            .position(point)
                            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                            .transition(.opacity)
                    }
                }
                .animation(.easeOut(duration: 0.14), value: point != nil)
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let position): point = position
                    case .ended: point = nil
                    }
                }
        }
    }
}

private struct HomeToolEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var pinned: [SidebarItem]
    @State var automatic: Bool
    let save: ([SidebarItem], Set<SidebarItem>, Bool) -> Void
    @State private var removed: Set<SidebarItem> = []

    private var suggested: [SidebarItem] {
        guard automatic else { return [] }
        return HomeToolSuggestions.shared.suggestions(excluding: pinned + Array(removed))
    }
    @State private var query = ""

    private func candidates(_ section: SidebarSection) -> [SidebarItem] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return section.shortcutItems.filter { item in
            guard item != .smartScan, !pinned.contains(item) else { return false }
            return item.matchesTool(term)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(L10n.tr("编辑首页常用工具", "Edit pinned tools")).font(.title2.bold())
                Spacer()
                Toggle(isOn: $automatic) {
                    Label(L10n.tr("自动推荐", "Suggest tools"), systemImage: "sparkles")
                }.toggleStyle(.switch).controlSize(.small)
            }
            Text(automatic
                 ? L10n.tr("近 14 天打开 3 次后，最多推荐 3 项。仅本机统计，移除后不再推荐。", "Up to 3 suggestions after 3 opens in 14 days. Counts stay on this Mac. Removed tools stay hidden.")
                 : L10n.tr("点「完成」将清除使用次数并停止统计。固定项和移除偏好会保留。", "Done clears usage and stops counting. Pins and hidden suggestions are kept."))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading) {
                    Text(L10n.tr("已固定 \(pinned.count) 项", "\(pinned.count) pinned")).font(.headline)
                    Text(L10n.tr("拖动或使用箭头排序", "Drag or use arrows to reorder")).foregroundStyle(.secondary)
                    List {
                        ForEach(pinned) { item in
                            pinnedRow(item)
                        }
                        .onMove { offsets, index in pinned.move(fromOffsets: offsets, toOffset: index) }
                        if !suggested.isEmpty {
                            Section(L10n.tr("自动推荐", "Suggested")) {
                                ForEach(suggested) { item in suggestionRow(item) }
                            }
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .overlay {
                        if pinned.isEmpty && suggested.isEmpty {
                            Text(L10n.tr("从右侧添加工具", "Add tools from the right")).foregroundStyle(.secondary)
                        }
                    }
                }
                Divider()
                VStack(alignment: .leading, spacing: 10) {
                    ToolSearchField(L10n.tr("搜索可添加的工具", "Search available tools"), text: $query)
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 7) {
                            ForEach(SidebarSection.allCases) { section in
                                let items = candidates(section)
                                if !items.isEmpty {
                                    Text(section == .main ? L10n.tr("主页", "Home") : section.title)
                                        .font(.callout.bold()).foregroundStyle(.secondary).padding(.top, 4)
                                    ForEach(items) { item in
                                        Button { removed.remove(item); pinned.append(item) } label: {
                                            HStack {
                                                ToolGlyph(item: item, size: 24)
                                                Text(item.title)
                                                Spacer()
                                                Image(systemName: "plus.circle").foregroundStyle(Color.managerAccent)
                                            }
                                            .padding(.vertical, 5).padding(.horizontal, 7)
                                            .contentShape(Rectangle())
                                        }
                                        .buttonStyle(HomeShortcutStyle())
                                        .accessibilityLabel(L10n.tr("添加 \(item.title)", "Add \(item.title)"))
                                    }
                                }
                            }
                            if SidebarSection.allCases.allSatisfy({ candidates($0).isEmpty }) {
                                Text(query.isEmpty ? L10n.tr("已添加全部工具", "All tools are pinned")
                                     : L10n.tr("没有匹配的可用工具", "No matching tools available"))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            Divider()
            HStack {
                Button(L10n.tr("恢复默认", "Restore defaults", "По умолчанию")) { pinned = HomeTools.items(HomeTools.defaults) }
                    .buttonStyle(ToolActionStyle(.secondary, compact: true))
                    .disabled(pinned == HomeTools.items(HomeTools.defaults))
                Spacer()
                Button(L10n.tr("取消", "Cancel")) { dismiss() }
                    .buttonStyle(ToolActionStyle(.secondary, compact: true)).keyboardShortcut(.cancelAction)
                Button(L10n.tr("完成", "Done")) { save(pinned, removed, automatic); dismiss() }
                    .buttonStyle(ToolActionStyle(.primary, compact: true)).keyboardShortcut(.defaultAction)
            }
        }
        .padding(18).frame(width: 628, height: 472)
    }

    private func suggestionRow(_ item: SidebarItem) -> some View {
        HStack(spacing: 5) {
            Image(systemName: "sparkles").foregroundStyle(Color.managerAccent)
            ToolGlyph(item: item, size: 24)
            Text(item.title).lineLimit(1)
            Spacer(minLength: 2)
            Button { pinned.append(item) } label: { Image(systemName: "pin") }
                .help(L10n.tr("固定到首页", "Pin to Home"))
                .accessibilityLabel(L10n.tr("固定 ", "Pin ") + item.title)
            Button { removed.insert(item) } label: { Image(systemName: "minus.circle") }
                .buttonStyle(ToolIconStyle(destructive: true, compact: true))
                .help(L10n.tr("移除并不再推荐", "Remove and stop suggesting"))
                .accessibilityLabel(L10n.tr("移除 ", "Remove ") + item.title)
        }
        .buttonStyle(ToolIconStyle(compact: true))
    }

    private func pinnedRow(_ item: SidebarItem) -> some View {
        let index = pinned.firstIndex(of: item) ?? 0
        return HStack(spacing: 5) {
            Image(systemName: "line.3.horizontal").foregroundStyle(.tertiary)
            ToolGlyph(item: item, size: 24)
            Text(item.title).lineLimit(2)
            Spacer(minLength: 2)
            Button { shift(item, by: -1) } label: { Image(systemName: "chevron.up") }
                .disabled(index == 0)
                .accessibilityLabel(L10n.tr("上移 \(item.title)", "Move \(item.title) up"))
            Button { shift(item, by: 1) } label: { Image(systemName: "chevron.down") }
                .disabled(index + 1 >= pinned.count)
                .accessibilityLabel(L10n.tr("下移 \(item.title)", "Move \(item.title) down"))
            Button { pinned.removeAll { $0 == item }; removed.insert(item) } label: { Image(systemName: "minus.circle") }
                .buttonStyle(ToolIconStyle(destructive: true, compact: true))
                .accessibilityLabel(L10n.tr("移除 \(item.title)", "Remove \(item.title)"))
        }
        .buttonStyle(ToolIconStyle(compact: true))
        .padding(.vertical, 3)
        .contentShape(Rectangle())
    }

    private func shift(_ item: SidebarItem, by delta: Int) {
        guard let index = pinned.firstIndex(of: item), pinned.indices.contains(index + delta) else { return }
        pinned.swapAt(index, index + delta)
    }
}
