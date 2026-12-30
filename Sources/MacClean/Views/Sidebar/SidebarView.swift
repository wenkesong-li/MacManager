import SwiftUI
import UniformTypeIdentifiers
import MacCleanKit

// Keep the app's public navigation types available to existing callers.
public typealias SidebarItem = MacCleanKit.SidebarItem
public typealias SidebarSection = MacCleanKit.SidebarSection

extension SidebarItem {
    public var theme: ModuleTheme {
        switch self {
        case .smartScan: .smartScan
        case .systemJunk, .mailAttachments, .trashBins, .projectJunk, .cleanHistory: .cleanup
        case .malwareRemoval, .privacy, .wifiNetworks, .appPermissions: .protection
        case .optimization, .maintenance: .performance
        case .uninstaller, .unusedApps, .extensions, .browserExtensions, .updater, .diskHogs, .skills, .aiBuilds, .devControl: .applications
        case .spaceLens, .largeOldFiles, .duplicates, .shredder: .files
        case .menuBar, .awake: .performance
        case .captures: .applications
        case .clips, .fileBrowser, .imageViewer, .finderActions: .files
        case .archives: .cleanup
        case .settings: .settings
        }
    }
}

private struct SidebarDrag: Codable, Transferable {
    let scope: UUID
    var page: String?
    var group: String?
    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .json).visibility(.ownProcess)
    }
}

public struct SidebarView: View {
    @Environment(AppState.self) private var state
    @AppStorage(AppearanceManager.defaultsKey) private var appearanceRaw = AppearanceMode.dark.rawValue
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(MenuQuickTools.key, store: SharedAppState.defaults) private var menuTools = MenuQuickTools.defaults
    @AppStorage("homeTools") private var homeTools = HomeTools.defaults

    @AppStorage("sidebar.layout.v1") private var layout = SidebarLayout()
    @Binding var selection: SidebarItem?
    @State private var editing = false
    @State private var scope = UUID()
    @State private var hovered: SidebarItem?
    @State private var dropPage: SidebarItem?
    @State private var dropGroup: SidebarLayout.Group?
    @FocusState private var focusedRow: SidebarItem?

    private typealias GroupID = SidebarLayout.Group
    private var current: SidebarItem? {
        guard let selection else { return nil }
        if !layout.hidden.contains(selection) { return selection }
        return selection.sidebarPages.first { !layout.hidden.contains($0) }
    }

    public init(selection: Binding<SidebarItem?>) {
        self._selection = selection
    }

    public var body: some View {
        VStack(spacing: 0) {
            toolbar
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(layout.groups) { group in section(group) }
                        if !editing && layout.groups.allSatisfy({ layout.visible(in: $0).isEmpty }) {
                            Button(L10n.tr("显示工具…", "Show tools…")) { editing = true }
                                .buttonStyle(.link).padding(.top, 30)
                        }
                    }
                    .padding(.horizontal, 9).padding(.bottom, 10)
                }
                .task {
                    await Task.yield()
                    guard !Task.isCancelled, !editing, focusedRow == nil else { return }
                    let rows = keyboardRows
                    focusedRow = current.flatMap { rows.contains($0) ? $0 : nil } ?? rows.first
                }
                .onChange(of: focusedRow) { _, page in
                    if let page { proxy.scrollTo(page) }
                }
                .onChange(of: selection) { _, selected in
                    guard !editing, selected != .settings, let page = current,
                          let group = layout.group(of: page), !layout.hidden.contains(page) else { return }
                    if layout.folded.contains(group) {
                        layout.toggleFold(group)
                        DispatchQueue.main.async {
                            if current == page { proxy.scrollTo(page) }
                        }
                    } else {
                        proxy.scrollTo(page)
                    }
                }
                .onChange(of: editing) { _, value in
                    if value, let first = layout.groups.first { proxy.scrollTo(first, anchor: .top) }
                    else if let page = current { proxy.scrollTo(page) }
                }
            }
            Divider().opacity(0.4)
            settingsFooter
        }
        .background {
            Color.managerPanel
                .ignoresSafeArea()
        }
        .frame(minWidth: AppLanguage.current.resolved == .de ? 250 : 216,
               idealWidth: AppLanguage.current.resolved == .de ? 260 : 226)
    }

    @ViewBuilder private var toolbar: some View {
        if editing {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Button(L10n.tr("恢复默认", "Reset layout")) { layout = SidebarLayout() }
                        .buttonStyle(.link).disabled(layout == SidebarLayout())
                    Spacer()
                    Button(L10n.tr("完成", "Done")) { editing = false }
                        .buttonStyle(ToolActionStyle(.primary, compact: true))
                }
                Text(L10n.tr("拖动工具或分组排序，点眼睛切换显示。隐藏后仍可搜索。", "Drag tools or groups to reorder. Hidden pages remain searchable."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 14).padding(.vertical, 9)
            Divider()
        } else {
            HStack(spacing: 6) {
                Button { state.findingTool = true } label: {
                    HStack(spacing: 7) {
                        ManagerSymbol("magnifyingglass").fontWeight(.medium)
                        Text(L10n.tr("搜索工具", "Find tools", "Найти")).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        if let shortcut = ShortcutCenter.shared.active(.toolFinder) {
                            Text(shortcut.display).font(.caption.monospaced())
                                .padding(.horizontal, 4).padding(.vertical, 2)
                                .background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 4))
                        }
                    }
                    .padding(.horizontal, 9).padding(.vertical, 4).frame(minHeight: 33)
                    .foregroundStyle(Color.managerMuted)
                    .background(Color.managerPanel.opacity(0.84), in: RoundedRectangle(cornerRadius: 9))
                    .contentShape(Rectangle())
                }
                .buttonStyle(NavigationButtonStyle(tint: .managerAccent, radius: 9))
                .accessibilityLabel(DesktopShortcut.toolFinder.title)
                .help(DesktopShortcut.toolFinder.title)
                Button { editing = true } label: {
                    ManagerSymbol("slider.horizontal.3").font(.system(size: 14, weight: .medium))
                        .frame(width: 30, height: 32).contentShape(Rectangle())
                }
                .buttonStyle(ToolIconStyle())
                .help(editTitle).accessibilityLabel(editTitle)
            }
            .padding(.leading, 12).padding(.trailing, 8).padding(.vertical, 8)
        }
    }

    private var editTitle: String { L10n.tr("编辑侧栏", "Edit Sidebar") }

    private func open(_ item: SidebarItem) {
        focusedRow = nil
        if item.opensInOwnWindow {
            state.toolDrawerPresented = false
            ManagerStatus.shared.open(item)
        } else {
            selection = item
        }
    }

    private var keyboardRows: [SidebarItem] {
        if editing { return layout.groups.flatMap { layout.all(in: $0) } }
        return layout.groups.filter { !layout.folded.contains($0) }.flatMap { layout.visible(in: $0) }
    }

    private func step(from page: SidebarItem, by step: Int) -> KeyPress.Result {
        let rows = keyboardRows
        guard let index = rows.firstIndex(of: page) else { return .ignored }
        // Browsing should neither dismiss the drawer nor launch a module.
        if rows.indices.contains(index + step) { focusedRow = rows[index + step] }
        return .handled
    }

    private func activate(_ page: SidebarItem) {
        if editing { layout.toggleVisibility(page) }
        else { open(page) }
    }

    @ViewBuilder private func section(_ group: GroupID) -> some View {
        let items = editing ? layout.all(in: group) : layout.visible(in: group)
        if !items.isEmpty || editing {
            if editing || group != .top || layout.groups.first != .top || layout.folded.contains(group) {
                header(group)
            }
            if editing || !layout.folded.contains(group) {
                ForEach(items) { page in
                    row(page)
                        .id(page)
                        .draggable(SidebarDrag(scope: scope, page: page.deepLinkID)) {
                            Label(page.sidebarTitle, managerSymbol: page.icon).padding(8).background(.regularMaterial)
                        }
                        .dropDestination(for: SidebarDrag.self) { values, point in
                            dropPage = nil
                            guard values.count == 1, let value = values.first, value.scope == scope else { return false }
                            if let id = value.group, let source = GroupID(rawValue: id), source != group {
                                layout.moveGroup(source, to: group)
                                return true
                            }
                            guard let id = value.page, let source = SidebarItem(deepLinkID: id), source != page,
                                  source != .settings else { return false }
                            // Dropping onto an adjacent row should always swap the two.
                            let after: Bool
                            if let start = items.firstIndex(of: source), let end = items.firstIndex(of: page) {
                                after = start < end
                            } else {
                                after = point.y >= (editing ? 16 : 14.5)
                            }
                            layout.move(source, to: group, relativeTo: page, after: after)
                            return true
                        } isTargeted: { active in
                            if active { dropPage = page }
                            else if dropPage == page { dropPage = nil }
                        }
                }
            }
        }
    }

    private func header(_ group: GroupID) -> some View {
        let folded = layout.folded.contains(group)
        return Button { if !editing { layout.toggleFold(group) } } label: {
            HStack(spacing: 6) {
                Text(group.title).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                ManagerSymbol(editing ? "line.3.horizontal" : (folded ? "chevron.forward" : "chevron.down"))
                    .font(.system(size: 10, weight: .semibold)).frame(width: 14)
                if editing || folded { Text(layout.visible(in: group).count, format: .number).monospacedDigit() }
            }
            .font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.managerMuted)
            .padding(.horizontal, 8).padding(.vertical, 4).frame(minHeight: 28)
            .background(Color.managerAccent.opacity(dropGroup == group ? 0.20 : 0), in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .modifier(ToolFeedback(radius: 7, tint: .managerAccent))
        .draggable(SidebarDrag(scope: scope, group: group.rawValue)) { Text(group.title).padding(8) }
        .dropDestination(for: SidebarDrag.self) { values, _ in
            dropGroup = nil
            guard values.count == 1, let drag = values.first, drag.scope == scope else { return false }
            if let id = drag.page, let page = SidebarItem(deepLinkID: id), page != .settings {
                layout.move(page, to: group)
            } else if let id = drag.group, let other = GroupID(rawValue: id), other != group {
                layout.moveGroup(other, to: group)
            } else { return false }
            return true
        } isTargeted: { active in
            if active { dropGroup = group }
            else if dropGroup == group { dropGroup = nil }
        }
        .padding(.top, editing ? 6 : 3)
    }

    private func setAppearance(_ mode: AppearanceMode) {
        appearanceRaw = mode.rawValue
        AppearanceManager.apply(mode)
    }

    private var settingsFooter: some View {
        let target: AppearanceMode = colorScheme == .dark ? .light : .dark
        let hint = L10n.format("切换至\(target.label)，右键选择跟随系统", "Switch to \(target.label). Right-click for System.")
        return HStack(spacing: 4) {
            Button { editing = false; open(.settings) } label: {
                HStack(spacing: 7) {
                    ManagerSymbol("gearshape")
                        .foregroundStyle(selection == .settings ? Color.managerAccent : Color.secondary)
                    Text(L10n.tr("设置", "Settings", "Настройки")).font(.system(size: 13, weight: .medium))
                    Spacer(minLength: 0)
                    Text("v\(SelfUpdateController.shared.installedVersion)")
                        .font(.system(size: 11)).monospacedDigit()
                        .foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                }
                .padding(.horizontal, 9).padding(.vertical, 4).frame(minHeight: 33)
                .background(selection == .settings ? Color.primary.opacity(0.09) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 8))
                .contentShape(Rectangle())
            }.buttonStyle(NavigationButtonStyle(tint: .managerAccent, radius: 8))
            Button { setAppearance(target) } label: {
                ManagerSymbol(target == .light ? "sun.max.fill" : "moon.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(target == .light ? Color.orange : Color.managerAccent)
                    .frame(width: 30, height: 30)
                    .background(.primary.opacity(0.065), in: Circle())
                    .contentShape(Rectangle())
            }
            .buttonStyle(NavigationButtonStyle(tint: .managerAccent, radius: 15))
            .help(hint).accessibilityLabel(hint)
            .contextMenu {
                ForEach(AppearanceMode.allCases) { mode in
                    Button { setAppearance(mode) } label: {
                        if appearanceRaw == mode.rawValue {
                            Label(mode.label, systemImage: "checkmark")
                        } else { Text(mode.label) }
                    }
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
    }

    private func row(_ page: SidebarItem) -> some View {
        let hidden = layout.hidden.contains(page)
        let selected = !editing && current == page
        let subpage = page != page.sidebarParent
        let title = page.sidebarTitle
        let visibility = hidden ? L10n.tr("在侧栏显示", "Show in Sidebar") : L10n.tr("从侧栏隐藏", "Hide from Sidebar")
        return HStack(spacing: 1) {
            Button { activate(page) } label: {
                HStack(spacing: 7) {
                    if editing {
                        ManagerSymbol("line.3.horizontal").font(.caption2).foregroundStyle(.secondary)
                    }
                    ToolGlyph(item: page, size: editing && subpage ? 20 : 23)
                    Text(title).font(.system(size: 13, weight: selected ? .semibold : .medium))
                        .foregroundStyle(selected ? Color.managerAccent : .primary)
                        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    if page.opensInOwnWindow {
                        ManagerSymbol("arrow.up.right.square").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    if editing {
                        ManagerSymbol(hidden ? "eye.slash" : "eye.fill")
                            .foregroundStyle(hidden ? Color.secondary : .managerAccent).frame(width: 19)
                    } else if HomeTools.items(homeTools).contains(page) {
                        ManagerSymbol("pin.fill")
                            .font(.caption)
                            .foregroundStyle(selected || hovered == page ? .managerAccent : Color.managerMuted)
                            .frame(width: 16)
                            .accessibilityHidden(true)
                    }
                }
                .opacity(editing && hidden ? 0.74 : 1)
                .padding(.leading, 8).padding(.vertical, 4)
                .frame(maxWidth: .infinity, minHeight: editing ? 34 : 38, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focusable()
            .focused($focusedRow, equals: page)
            .onKeyPress(keys: [.return, .space], phases: .down) { key in
                guard key.modifiers.isEmpty else { return .ignored }
                activate(page)
                return .handled
            }
            .onKeyPress(.upArrow) { step(from: page, by: -1) }
            .onKeyPress(.downArrow) { step(from: page, by: 1) }
            .accessibilityLabel(editing ? "\(visibility) \(title)" : title)
            .accessibilityAddTraits(selected ? .isSelected : [])
            .help(editing ? visibility + " · " + title : page.launchHelp)
            if !editing && !subpage && page.sidebarPages.count > 1 {
                Menu { pageLinks(page) } label: {
                    Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(selected ? Color.managerAccent : page.toolTint)
                        .frame(width: 26, height: 28).contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .modifier(ToolFeedback(radius: 7, tint: .managerAccent))
                .help(L10n.tr("切换子页", "Switch page") + " · " + page.sidebarTitle)
                .accessibilityLabel(L10n.tr("切换子页", "Switch page") + " · " + page.sidebarTitle)
            }
        }
        .padding(.trailing, 5)
        .background(RoundedRectangle(cornerRadius: 8)
            .fill(selected ? Color.managerAccent.opacity(0.13)
                  : Color.primary.opacity(hovered == page ? 0.055 : 0)))
        .overlay {
            if dropPage == page || focusedRow == page {
                RoundedRectangle(cornerRadius: 8).strokeBorder(Color.managerAccent, lineWidth: 1.5)
                    .allowsHitTesting(false)
            }
        }
        .contentShape(Rectangle())
        .onHover { inside in
            if inside { hovered = page }
            else if hovered == page { hovered = nil }
        }
        .contextMenu {
            if !editing {
                if page.sidebarPages.count > 1 { pageLinks(page); Divider() }
                Button(MenuQuickTools.items(menuTools).contains(page)
                       ? L10n.tr("从 M 面板移除", "Remove from M panel")
                       : L10n.tr("添加到 M 面板", "Add to M panel")) {
                    menuTools = MenuQuickTools.toggling(page, in: menuTools)
                }
                if page != .smartScan {
                    Button(HomeTools.toggleTitle(page, homeTools)) { HomeTools.toggle(page, in: &homeTools) }
                }
                Divider()
            }
            Button(visibility) { layout.toggleVisibility(page) }
            Menu(L10n.tr("移至分组", "Move to group")) {
                ForEach(layout.groups) { group in
                    Button(group.title) {
                        layout.move(page, to: group)
                    }
                }
            }
            if let group = layout.group(of: page) {
                let rows = editing ? layout.all(in: group) : layout.visible(in: group)
                if let index = rows.firstIndex(of: page) {
                    if index > 0 {
                        Button(L10n.tr("上移", "Move up")) { layout.move(page, to: group, relativeTo: rows[index - 1]) }
                    }
                    if index + 1 < rows.count {
                        Button(L10n.tr("下移", "Move down")) { layout.move(page, to: group, relativeTo: rows[index + 1], after: true) }
                    }
                }
            }
            if !editing { Button(editTitle) { editing = true } }
        }
    }

    private func pageLinks(_ page: SidebarItem) -> some View {
        ForEach(page.sidebarPages) { item in
            Button { open(item) } label: {
                Label(item.title, systemImage: item == selection ? "checkmark" : item.icon)
            }
        }
    }
}
