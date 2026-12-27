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
    @AppStorage("homeTools") private var tools = HomeTools.defaults
    @State private var scope = UUID()
    @State private var target: SidebarItem?
    @State private var editing = false

    var body: some View {
        let pinned = HomeTools.items(tools)
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Text(L10n.tr("常用工具", "Pinned tools", "Избранное")).font(.title3.bold())
                if pinned.count > 1 {
                    Text(L10n.tr("拖动卡片排序", "Drag to reorder")).font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Button { editing = true } label: {
                    Label(L10n.tr("编辑", "Edit", "Изменить"), systemImage: "slider.horizontal.3")
                }
                .buttonStyle(ToolActionStyle(.secondary, compact: true))
            }
            if pinned.isEmpty {
                Button { editing = true } label: {
                    Label(L10n.tr("添加常用工具", "Pin tools"), systemImage: "plus.circle")
                        .foregroundStyle(.indigo).frame(maxWidth: .infinity, minHeight: 62)
                        .background(.indigo.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 237), spacing: 12)], spacing: 12) {
                    ForEach(pinned) { item in
                        card(item, pinned)
                    }
                }
            }
        }
        .sheet(isPresented: $editing) {
            HomeToolEditor(pinned: pinned, save: save)
        }
    }

    private func card(_ item: SidebarItem, _ pinned: [SidebarItem]) -> some View {
        Button { ManagerStatus.shared.open(item) } label: {
            HStack(spacing: 10) {
                ToolGlyph(item: item, size: 34)
                Text(item.title).fontWeight(.medium).lineLimit(2)
                Spacer(minLength: 0)
                Image(systemName: item == .fileBrowser ? "arrow.up.right.square" : "chevron.forward")
                    .foregroundStyle(.secondary)
            }
            .padding(13)
            .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.indigo, lineWidth: target == item ? 2 : 0))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
    }

    @discardableResult private func move(_ item: SidebarItem, to destination: SidebarItem) -> Bool {
        var list = HomeTools.items(tools)
        guard item != destination, let from = list.firstIndex(of: item),
              let to = list.firstIndex(of: destination) else { return false }
        list.remove(at: from)
        list.insert(item, at: to)
        save(list)
        return true
    }

    private func save(_ list: [SidebarItem]) {
        tools = list.map(\.deepLinkID).joined(separator: ",")
    }
}

private struct HomeToolEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var pinned: [SidebarItem]
    let save: ([SidebarItem]) -> Void
    @State private var query = ""

    private func candidates(_ section: SidebarSection) -> [SidebarItem] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return section.shortcutItems.filter { item in
            guard item != .smartScan, !pinned.contains(item) else { return false }
            return term.isEmpty || [item.title, item.searchAliases, item.deepLinkID, section.title]
                .contains(where: { $0.localizedCaseInsensitiveContains(term) })
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L10n.tr("编辑首页常用工具", "Edit pinned tools")).font(.title2.bold())
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading) {
                    Text(L10n.tr("已固定 \(pinned.count) 项", "\(pinned.count) pinned")).font(.headline)
                    Text(L10n.tr("拖动或使用箭头排序", "Drag or use arrows to reorder")).foregroundStyle(.secondary)
                    List {
                        ForEach(pinned) { item in
                            pinnedRow(item)
                        }
                        .onMove { offsets, index in pinned.move(fromOffsets: offsets, toOffset: index) }
                    }
                    .listStyle(.plain)
                    .overlay {
                        if pinned.isEmpty {
                            Text(L10n.tr("从右侧添加工具", "Add tools from the right")).foregroundStyle(.secondary)
                        }
                    }
                }
                Divider()
                VStack(alignment: .leading, spacing: 10) {
                    TextField(L10n.tr("搜索可添加的工具", "Search available tools"), text: $query)
                        .textFieldStyle(.roundedBorder)
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 7) {
                            ForEach(SidebarSection.allCases) { section in
                                let items = candidates(section)
                                if !items.isEmpty {
                                    Text(section == .main ? L10n.tr("主页", "Home") : section.title)
                                        .font(.callout.bold()).foregroundStyle(.secondary).padding(.top, 4)
                                    ForEach(items) { item in
                                        Button { pinned.append(item) } label: {
                                            HStack {
                                                ToolGlyph(item: item, size: 24)
                                                Text(item.title)
                                                Spacer()
                                                Image(systemName: "plus.circle").foregroundStyle(.indigo)
                                            }
                                            .padding(.vertical, 3).padding(.horizontal, 5)
                                            .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)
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
                Spacer()
                Button(L10n.tr("取消", "Cancel")) { dismiss() }
                    .buttonStyle(ToolActionStyle(.secondary, compact: true)).keyboardShortcut(.cancelAction)
                Button(L10n.tr("完成", "Done")) { save(pinned); dismiss() }
                    .buttonStyle(ToolActionStyle(.primary, compact: true)).keyboardShortcut(.defaultAction)
            }
        }
        .padding(20).frame(width: 650, height: 458)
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
            Button { pinned.removeAll { $0 == item } } label: { Image(systemName: "minus.circle").foregroundStyle(.red) }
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
