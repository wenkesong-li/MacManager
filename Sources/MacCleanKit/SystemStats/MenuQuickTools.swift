import SwiftUI
import UniformTypeIdentifiers

/// Use the same stable IDs as navigation, independently of Home's pinned tools.
package enum MenuQuickTools {
    package static let key = "menuQuickTools"
    package static let defaults = encode([.captures, .clips, .fileBrowser, .awake])

    package static func items(_ value: String) -> [SidebarItem] {
        var seen = Set<SidebarItem>()
        return value.split(separator: ",").compactMap { slug in
            guard let page = SidebarItem(deepLinkID: String(slug)), seen.insert(page).inserted else { return nil }
            return page
        }
    }

    static func encode(_ items: [SidebarItem]) -> String {
        items.map(\.deepLinkID).joined(separator: ",")
    }

    package static func toggling(_ item: SidebarItem, in value: String) -> String {
        var pages = items(value)
        if let index = pages.firstIndex(of: item) { pages.remove(at: index) }
        else { pages.append(item) }
        return encode(pages)
    }
}

private struct ToolDrag: Codable, Transferable {
    let scope: UUID
    let slug: String

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .json).visibility(.ownProcess)
    }
}

private extension SidebarItem {
    var shortLabel: String {
        switch self {
        case .captures: L10n.tr("截图录屏", "Capture")
        case .clips: L10n.tr("剪贴板", "Clipboard")
        case .archives: L10n.tr("压缩解压", "Archives")
        case .menuBar: L10n.tr("菜单栏", "Menu bar")
        case .fileBrowser: L10n.tr("访达增强", "Files")
        case .finderActions: L10n.tr("右键管理", "Actions")
        case .diskHogs: L10n.tr("开发者管理", "Dev tools")
        case .aiBuilds: L10n.tr("AI 构建", "AI builds")
        case .devControl: L10n.tr("环境控制", "Controls")
        case .largeOldFiles: L10n.tr("大文件", "Large files")
        case .malwareRemoval: L10n.tr("恶意软件", "Malware")
        case .wifiNetworks: L10n.tr("Wi-Fi", "Wi-Fi")
        case .browserExtensions: L10n.tr("浏览扩展", "Browsers")
        case .unusedApps: L10n.tr("闲置应用", "Unused")
        default: title
        }
    }

    var tint: Color {
        switch self {
        case .captures: .indigo
        case .clips: .blue
        case .fileBrowser: .teal
        case .awake: .orange
        case .archives: .pink
        case .finderActions: .purple
        case .settings: .secondary
        default:
            switch section {
            case .main, .utilities: .indigo
            case .cleanup: .green
            case .protection: .red
            case .applications: .purple
            case .performance: .orange
            case .files: .teal
            }
        }
    }
}

package struct MenuShortcutShelf: View {
    @AppStorage(MenuQuickTools.key, store: SharedAppState.defaults) private var saved = MenuQuickTools.defaults
    private let edit: () -> Void
    private let open: (String) -> Void

    package init(edit: @escaping () -> Void, open: @escaping (String) -> Void) {
        self.edit = edit
        self.open = open
    }

    package var body: some View {
        VStack(spacing: 7) {
            HStack {
                Text(L10n.tr("快捷功能", "Quick tools")).font(.system(size: 12, weight: .semibold))
                Spacer()
                Button(action: edit) {
                    Label(L10n.tr("编辑", "Edit"), systemImage: "slider.horizontal.3")
                        .font(.system(size: 11, weight: .medium)).padding(.horizontal, 6)
                        .frame(height: 22).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(L10n.tr("添加、移除或拖动排列快捷功能", "Add, remove or reorder tools"))
            }
            if MenuQuickTools.items(saved).isEmpty {
                Button(action: edit) {
                    Label(L10n.tr("添加快捷功能", "Add tools"), systemImage: "plus.circle")
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 10))
                }.buttonStyle(.plain)
            } else {
                QuickToolGrid(saved: $saved, open: open)
            }
        }
    }
}

private struct QuickToolGrid: View {
    @Binding var saved: String
    var open: ((String) -> Void)?
    @State private var scope = UUID()
    @State private var target: SidebarItem?
    @Environment(\.colorScheme) private var scheme
    private var tools: [SidebarItem] { MenuQuickTools.items(saved) }

    var body: some View {
        let pages = tools
        ScrollView {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 7), count: 4), spacing: 7) {
                ForEach(pages) { item in
                    tile(item)
                }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(height: pages.count > 4 ? 117 : 55)
        .animation(.easeInOut(duration: 0.17), value: saved)
    }

    private func tile(_ item: SidebarItem) -> some View {
        let highlight = target == item
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return Button {
            if let open { open(item.deepLinkID) }
            else { saved = MenuQuickTools.toggling(item, in: saved) }
        } label: {
            VStack(spacing: 5) {
                Image(systemName: item.icon).font(.system(size: 16, weight: .medium))
                    .foregroundStyle(item.tint).frame(height: 18)
                Text(item.shortLabel).font(.system(size: 11, weight: .medium))
                    .lineLimit(1).minimumScaleFactor(0.78)
            }
            .padding(.horizontal, 3)
            .frame(maxWidth: .infinity, minHeight: 55, maxHeight: 55)
            .background(shape.fill(highlight ? Color.accentColor.opacity(0.18) :
                Color.primary.opacity(scheme == .dark ? 0.10 : 0.055)))
            .overlay(shape.strokeBorder(highlight ? Color.accentColor : .clear, lineWidth: 2))
            .overlay(alignment: .topTrailing) {
                if open == nil {
                    Image(systemName: "minus.circle.fill").symbolRenderingMode(.palette)
                        .foregroundStyle(.white, .red).font(.system(size: 12)).padding(3)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(open == nil ? L10n.tr("移除", "Remove") + " " + item.title : item.title)
        .help(item.title + " · " + L10n.tr("拖动排序", "Drag to reorder"))
        .draggable(ToolDrag(scope: scope, slug: item.deepLinkID)) {
            Label(item.shortLabel, systemImage: item.icon).padding(9)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 9))
        }
        .dropDestination(for: ToolDrag.self) { values, _ in
            target = nil
            guard values.count == 1, let drag = values.first, drag.scope == scope,
                  let source = SidebarItem(deepLinkID: drag.slug), let index = tools.firstIndex(of: item)
            else { return false }
            return move(source, to: index)
        } isTargeted: { active in
            if active { target = item }
            else if target == item { target = nil }
        }
        .contextMenu { actions(item) }
        .accessibilityActions { actions(item) }
    }

    @ViewBuilder private func actions(_ item: SidebarItem) -> some View {
        if let index = tools.firstIndex(of: item) {
            if index > 0 {
                Button(L10n.tr("移至首位", "Move to first")) { move(item, to: 0) }
                Button(L10n.tr("前移一位", "Move earlier")) { move(item, to: index - 1) }
            }
            if index + 1 < tools.count {
                Button(L10n.tr("后移一位", "Move later")) { move(item, to: index + 1) }
            }
            Button(L10n.tr("从 M 面板移除", "Remove from M panel")) {
                saved = MenuQuickTools.toggling(item, in: saved)
            }
        }
    }

    @discardableResult private func move(_ item: SidebarItem, to index: Int) -> Bool {
        var pages = tools
        guard let from = pages.firstIndex(of: item), pages.indices.contains(index), from != index else { return false }
        pages.remove(at: from)
        pages.insert(item, at: index)
        saved = MenuQuickTools.encode(pages)
        return true
    }
}

package struct MenuToolEditor: View {
    @AppStorage(MenuQuickTools.key, store: SharedAppState.defaults) private var saved = MenuQuickTools.defaults
    @State private var query = ""
    private let done: () -> Void

    package init(done: @escaping () -> Void) { self.done = done }

    package var body: some View {
        let items = MenuQuickTools.items(saved)
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(L10n.tr("快捷功能", "Quick tools")).font(.headline)
                Spacer()
                Button(L10n.tr("恢复默认", "Reset")) { saved = MenuQuickTools.defaults }
                    .buttonStyle(.plain).foregroundStyle(.secondary).disabled(saved == MenuQuickTools.defaults)
                Button(L10n.tr("完成", "Done"), action: done).buttonStyle(.borderedProminent)
            }
            if !items.isEmpty {
                Text(L10n.tr("拖动排序，点按移除", "Drag to reorder, click to remove"))
                    .font(.caption).foregroundStyle(.secondary)
                QuickToolGrid(saved: $saved)
            }
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(L10n.tr("搜索可添加的功能", "Find tools to add"), text: $query)
                    .textFieldStyle(.plain)
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).accessibilityLabel(L10n.tr("清除搜索", "Clear search"))
                }
            }
            .padding(8).background(.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 9))
            catalog(excluding: items)
        }
        .font(.system(size: 12, weight: .medium))
    }

    private func catalog(excluding pinned: [SidebarItem]) -> some View {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let available = SidebarItem.allCases.filter { item in
            !pinned.contains(item) && (term.isEmpty ||
                [item.title, item.searchAliases, item.deepLinkID, item.section.title].contains {
                    $0.localizedCaseInsensitiveContains(term)
                })
        }
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 3) {
                if available.isEmpty {
                    Text(term.isEmpty ? L10n.tr("已添加全部功能", "All tools added") :
                        L10n.tr("未找到可添加的功能", "No matching tools"))
                        .foregroundStyle(.secondary).padding(.vertical, 12)
                }
                ForEach(SidebarSection.allCases) { section in
                    let pages = available.filter { $0.section == section }
                    if !pages.isEmpty {
                        Text(section == .main ? L10n.tr("常用", "General") : section.title)
                            .font(.caption.bold()).foregroundStyle(.secondary).padding(.top, 5)
                        ForEach(pages) { item in
                            Button {
                                saved = MenuQuickTools.toggling(item, in: saved)
                            } label: {
                                HStack(spacing: 9) {
                                    Image(systemName: item.icon).foregroundStyle(item.tint).frame(width: 18)
                                    Text(item.title).lineLimit(1)
                                    Spacer()
                                    Image(systemName: "plus.circle.fill").foregroundStyle(.secondary)
                                }
                                .frame(minHeight: 29)
                                .padding(.horizontal, 6).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(L10n.tr("添加", "Add") + " " + item.title)
                        }
                    }
                }
            }
            .padding(.trailing, 6)
        }.id(term)
    }
}
