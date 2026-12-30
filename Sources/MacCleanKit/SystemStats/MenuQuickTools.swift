import AppKit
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
        // Only shorten labels with a dedicated compact vocabulary. All
        // other locales should use the same name as the tool directory.
        if self == .wifiNetworks { return "Wi-Fi" }
        guard [.zhHans, .en].contains(AppLanguage.current.resolved) else { return title }
        return switch self {
        case .captures: L10n.tr("截图录屏", "Capture")
        case .clips: L10n.tr("剪贴板", "Clipboard")
        case .archives: L10n.tr("压缩解压", "Archives")
        case .menuBar: L10n.tr("菜单栏", "Menu bar")
        case .fileBrowser: L10n.tr("访达增强", "Files")
        case .imageViewer: L10n.tr("图片预览", "Images")
        case .finderActions: L10n.tr("右键管理", "Actions")
        case .diskHogs: L10n.tr("开发者管理", "Dev tools")
        case .aiBuilds: L10n.tr("AI 构建", "AI builds")
        case .devControl: L10n.tr("环境控制", "Controls")
        case .largeOldFiles: L10n.tr("大文件", "Large files")
        case .malwareRemoval: L10n.tr("恶意软件", "Malware")
        case .browserExtensions: L10n.tr("浏览扩展", "Browsers")
        case .unusedApps: L10n.tr("闲置应用", "Unused")
        default: title
        }
    }
}

// Shared by the app and the independently launched monitor.
package enum MenuInk {
    package static var accent: Color { ManagerTheme.current.accent }
    package static var surface: Color { ManagerTheme.current.panel }
    package static let title = adaptive(light: (0.055, 0.11, 0.21), dark: (0.94, 0.96, 1))

    private static func adaptive(light: (CGFloat, CGFloat, CGFloat), dark: (CGFloat, CGFloat, CGFloat)) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let rgb = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: rgb.0, green: rgb.1, blue: rgb.2, alpha: 1)
        })
    }
}

package struct MenuActionStyle: ButtonStyle {
    let primary: Bool
    let quiet: Bool
    @State private var hover = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.isFocused) private var focused
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    package init(primary: Bool = false, quiet: Bool = false) {
        self.primary = primary
        self.quiet = quiet
    }

    package func makeBody(configuration: Configuration) -> some View {
        let pressed = enabled && configuration.isPressed
        let intensity = pressed ? 0.20 : (hover && enabled ? 0.12 : (quiet ? 0 : 0.068))
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        let ring = enabled && focused
        return configuration.label
            .foregroundStyle(primary ? Color.white : MenuInk.accent)
            .background {
                if primary {
                    shape.fill(ManagerTheme.current.actionGradient)
                    shape.strokeBorder(.white.opacity(0.2))
                } else {
                    shape.fill(MenuInk.accent.opacity(intensity))
                }
            }
            .overlay {
                if ring || (enabled && contrast == .increased && (!quiet || hover)) {
                    shape.strokeBorder(primary ? Color.white : MenuInk.accent, lineWidth: ring ? 2 : 1)
                        .allowsHitTesting(false)
                }
            }
            .brightness(primary ? (pressed ? -0.10 : (hover && enabled ? 0.06 : 0)) : 0)
            .opacity(enabled ? 1 : 0.48)
            .contentShape(Rectangle())
            .scaleEffect(pressed && !reduceMotion ? 0.98 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: hover)
            .onHover { hover = $0 }
            .onDisappear { hover = false }
    }
}

/// Tool families share a tint while retaining the same symbols as navigation.
private struct QuickToolIcon: View {
    let item: SidebarItem
    var compact = false

    var body: some View {
        ToolGlyph(item: item, size: compact ? 23 : 29).accessibilityHidden(true)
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
                Label(L10n.tr("快捷功能", "Quick tools"), managerSymbol: "square.grid.2x2.fill")
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(MenuInk.title)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 2)
                Button(action: edit) {
                    Label(L10n.tr("编辑", "Edit"), managerSymbol: "slider.horizontal.3")
                        .font(.system(size: 12, weight: .medium)).padding(.horizontal, 8)
                        .frame(minHeight: 26).contentShape(Rectangle())
                }
                .buttonStyle(MenuActionStyle())
                .help(L10n.tr("添加、移除或拖动排列快捷功能", "Add, remove or reorder tools"))
            }
            if MenuQuickTools.items(saved).isEmpty {
                Button(action: edit) {
                    Label(L10n.tr("添加快捷功能", "Add tools"), managerSymbol: "plus.circle")
                        .frame(maxWidth: .infinity, minHeight: 54)
                }.buttonStyle(MenuActionStyle())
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
    @State private var gridWidth: CGFloat = 356
    @State private var gridHeight: CGFloat = 58
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var tools: [SidebarItem] { MenuQuickTools.items(saved) }

    var body: some View {
        let pages = tools
        // Account for localized labels and the actual viewport, including
        // always-visible scroll bars. The editor can be wider than the panel.
        let font = NSFont.systemFont(ofSize: 11.5, weight: .medium)
        let longest = pages.map { ($0.shortLabel as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
        let preferred = min(162, max(68, ceil(longest) + 10))
        let columns = max(1, min(4, Int((gridWidth + 5) / (preferred + 5))))
        ScrollView {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5, alignment: .top),
                                     count: columns), spacing: 6) {
                ForEach(pages) { item in
                    tile(item)
                }
            }
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
                gridWidth = size.width
                gridHeight = ceil(size.height)
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(height: min(122, max(58, gridHeight)))
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.17), value: saved)
    }

    private func tile(_ item: SidebarItem) -> some View {
        let highlight = target == item
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return Button {
            if let open { open(item.deepLinkID) }
            else { saved = MenuQuickTools.toggling(item, in: saved) }
        } label: {
            VStack(spacing: 2) {
                QuickToolIcon(item: item)
                Text(item.shortLabel).font(.system(size: 11.5, weight: .medium)).foregroundStyle(MenuInk.title)
                    .multilineTextAlignment(.center).allowsTightening(true)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(minHeight: 26, alignment: .top)
            }
            .padding(.horizontal, 3)
            .frame(maxWidth: .infinity, minHeight: 58, alignment: .top)
            .background(shape.fill(highlight ? MenuInk.accent.opacity(0.15) : Color.clear))
            .overlay(shape.strokeBorder(highlight ? MenuInk.accent : .clear, lineWidth: 2))
            .overlay(alignment: .topTrailing) {
                if open == nil {
                    Image(systemName: "minus.circle.fill").symbolRenderingMode(.palette)
                        .foregroundStyle(.white, .red).font(.system(size: 14)).padding(3)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(MenuActionStyle(quiet: open != nil))
        .accessibilityLabel(open == nil ? L10n.tr("移除", "Remove") + " " + item.title : item.title)
        .help(item.title + " · " + L10n.tr("拖动排序", "Drag to reorder"))
        .draggable(ToolDrag(scope: scope, slug: item.deepLinkID)) {
            Label(item.shortLabel, managerSymbol: item.icon).padding(9)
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
    @FocusState private var searching: Bool
    private let done: () -> Void

    package init(done: @escaping () -> Void) { self.done = done }

    package var body: some View {
        let items = MenuQuickTools.items(saved)
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Text(L10n.tr("快捷功能", "Quick tools")).font(.system(size: 16, weight: .bold))
                    .foregroundStyle(MenuInk.title)
                    .fixedSize(horizontal: false, vertical: true)
                Text("\(items.count)").foregroundStyle(MenuInk.accent).monospacedDigit()
                    .padding(.horizontal, 7).frame(height: 21)
                    .background(MenuInk.accent.opacity(0.09), in: Capsule())
                Spacer()
                Button { saved = MenuQuickTools.defaults } label: {
                    ManagerSymbol("arrow.counterclockwise").frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(MenuActionStyle(quiet: true)).disabled(saved == MenuQuickTools.defaults)
                .accessibilityLabel(L10n.tr("恢复默认", "Reset")).help(L10n.tr("恢复默认", "Reset"))
                Button(action: done) {
                    Text(L10n.tr("完成", "Done")).fontWeight(.semibold)
                        .padding(.horizontal, 14).frame(minHeight: 28)
                }.buttonStyle(MenuActionStyle(primary: true))
            }
            if !items.isEmpty {
                Label(L10n.tr("拖动排序，点按移除", "Drag to reorder, click to remove"),
                      managerSymbol: "arrow.up.and.down.and.arrow.left.and.right")
                    .font(.system(size: 11)).foregroundStyle(ManagerTheme.current.muted)
                QuickToolGrid(saved: $saved)
            } else {
                Text(L10n.tr("从下方添加常用工具", "Choose tools below to get started"))
                    .foregroundStyle(.secondary).padding(.vertical, 6)
            }
            Divider()
            HStack(spacing: 7) {
                ManagerSymbol("magnifyingglass").foregroundStyle(.secondary)
                TextField(L10n.tr("搜索可添加的工具", "Find tools to add"), text: $query)
                    .textFieldStyle(.plain).focused($searching)
                    .accessibilityLabel(L10n.tr("搜索可添加的工具", "Find tools to add"))
                    .onExitCommand { if query.isEmpty { searching = false } else { query = "" } }
                if !query.isEmpty {
                    Button {
                        query = ""
                        searching = true
                    } label: {
                        ManagerSymbol("xmark.circle.fill").frame(width: 22, height: 22)
                    }.buttonStyle(.plain).accessibilityLabel(L10n.tr("清除搜索", "Clear search"))
                }
            }
            .padding(.horizontal, 10).frame(height: 34)
            .background(MenuInk.surface.opacity(0.72), in: RoundedRectangle(cornerRadius: 11))
            .overlay(RoundedRectangle(cornerRadius: 11)
                .strokeBorder(searching ? MenuInk.accent : MenuInk.accent.opacity(0.18), lineWidth: searching ? 1.5 : 1)
                .allowsHitTesting(false))
            .contentShape(Rectangle())
            .onTapGesture { searching = true }
            catalog(excluding: items)
        }
        .font(.system(size: 12, weight: .medium))
    }

    private func catalog(excluding pinned: [SidebarItem]) -> some View {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let selected = Set(pinned)
        let available = SidebarItem.allCases.filter { !selected.contains($0) && $0.matchesTool(term) }
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 3) {
                if available.isEmpty {
                    VStack(spacing: 10) {
                        Text(term.isEmpty ? L10n.tr("已添加全部功能", "All tools added") :
                            L10n.tr("未找到可添加的功能", "No matching tools")).foregroundStyle(.secondary)
                        if !term.isEmpty {
                            Button(L10n.tr("清除搜索", "Clear search")) { query = ""; searching = true }
                                .buttonStyle(.link)
                        }
                    }.frame(maxWidth: .infinity).padding(.vertical, 18)
                }
                ForEach(SidebarSection.allCases) { section in
                    let pages = available.filter { $0.section == section }
                    if !pages.isEmpty {
                        Text(section == .main ? L10n.tr("常用", "General") : section.title)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(ManagerTheme.current.muted).padding(.top, 7)
                            .accessibilityAddTraits(.isHeader)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 158), spacing: 6)], spacing: 2) {
                            ForEach(pages) { item in
                                addButton(item)
                            }
                        }
                    }
                }
            }
            .padding(.trailing, 6)
        }.id(term)
    }

    private func addButton(_ item: SidebarItem) -> some View {
        Button {
            saved = MenuQuickTools.toggling(item, in: saved)
        } label: {
            HStack(spacing: 6) {
                QuickToolIcon(item: item, compact: true)
                Text(item.title).foregroundStyle(MenuInk.title)
                    .multilineTextAlignment(.leading).allowsTightening(true)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 4)
                Spacer(minLength: 1)
                ManagerSymbol("plus").font(.system(size: 11, weight: .bold)).fixedSize()
            }
            .frame(minHeight: 35)
            .padding(.horizontal, 6).contentShape(Rectangle())
        }
        .buttonStyle(MenuActionStyle(quiet: true))
        .accessibilityLabel(L10n.tr("添加", "Add") + " " + item.title)
        .help(item.title)
    }
}
