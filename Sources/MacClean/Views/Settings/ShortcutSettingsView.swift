import MacCleanKit
import SwiftUI

struct ShortcutSettingsLink: View {
    @Environment(AppState.self) private var state
    var showTitle = false
    var source: SidebarItem?

    var body: some View {
        let title = L10n.tr("快捷键设置", "Shortcut settings")
        Button {
            state.shortcutSource = source ?? state.selectedSidebarItem
            if source != nil && state.launchRelatedTool == nil { ManagerStatus.shared.open(.settings) }
            else { state.selectedSidebarItem = .settings }
        } label: {
            HStack(spacing: 5) {
                ManagerSymbol("keyboard").font(.system(size: 15))
                if showTitle { Text(title) }
            }
            .frame(minWidth: 24, minHeight: 23).contentShape(Rectangle())
        }
        .buttonStyle(ToolActionStyle(.secondary, compact: true))
        .accessibilityLabel(title).help(title)
    }
}

struct ShortcutSettingsView: View {
    @Environment(AppState.self) private var state
    @Environment(\.moduleIsSelected) private var visible
    @State private var query = ""
    @State private var source: SidebarItem?
    @State private var configuredOnly = false
    private let center = ShortcutCenter.shared

    @State private var category: ShortcutCategory?
    @State private var collapsed: Set<ShortcutCategory> = []

    init(initialCategory: ShortcutCategory? = nil) {
        _category = State(initialValue: initialCategory)
    }

    private var categories: [ShortcutGroup] {
        guard let source else { return ShortcutCategory.groups(for: DesktopShortcut.all) }
        let actions = DesktopShortcut.actions.filter { ShortcutCategory($0).applies(to: source) }
        let pages = source.sidebarPages
        return ShortcutCategory.groups(for: actions + pages.map(DesktopShortcut.page))
    }

    private func filtered(_ groups: [ShortcutGroup]) -> [ShortcutGroup] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return groups.compactMap { group in
            if let category, category != group.category { return nil }
            let matches = group.actions.filter { action in
                let preference = center.preference(action)
                if configuredOnly && !preference.enabled { return false }
                if term.isEmpty || group.category.title.localizedCaseInsensitiveContains(term) { return true }
                if case .page(let page) = action, page.matchesTool(term) { return true }
                return action.title.localizedCaseInsensitiveContains(term)
                    || action.id.localizedCaseInsensitiveContains(term)
                    || preference.binding?.display.localizedCaseInsensitiveContains(term) == true
            }
            return matches.isEmpty ? nil : ShortcutGroup(category: group.category, actions: matches)
        }
    }

    private func resetFilters() {
        query = ""
        configuredOnly = false
        category = nil
        collapsed.removeAll()
    }

    var body: some View {
        let options = categories
        let list = filtered(options)
        let allCollapsed = list.allSatisfy { collapsed.contains($0.category) }
        VStack(alignment: .leading, spacing: 10) {
            if let source {
                HStack {
                    Button { self.source = nil; resetFilters() } label: {
                        Label(L10n.tr("全部快捷键", "All shortcuts"), managerSymbol: "chevron.backward")
                    }.buttonStyle(ToolActionStyle(.secondary, compact: true))
                    Text(source.title).font(.callout.weight(.semibold)).foregroundStyle(Color.managerAccent)
                }
            }
            SettingsPairLayout(minimumLabelWidth: 232, spacing: 10) {
                ToolSearchField(L10n.tr("搜索功能或快捷键", "Search actions or shortcuts"), text: $query)
                Toggle(L10n.tr("仅看已启用", "Enabled only"), isOn: $configuredOnly)
                    .toggleStyle(.switch).controlSize(.small).fixedSize()
            }
            SettingsPairLayout(minimumLabelWidth: 236, spacing: 8) {
                HStack(spacing: 8) {
                    Picker(L10n.tr("功能分类", "Category"), selection: $category) {
                        Text(L10n.tr("全部分类", "All categories")).tag(ShortcutCategory?.none)
                        ForEach(options) { group in
                            Label(group.category.title, managerSymbol: group.category.icon).tag(Optional(group.category))
                        }
                    }
                    .labelsHidden().help(category?.title ?? L10n.tr("功能分类", "Category"))
                    let count = list.reduce(0) { $0 + $1.actions.count }
                    Text(L10n.format("\(count) 项", "\(count) actions")).font(.caption).monospacedDigit()
                        .foregroundStyle(Color.managerMuted).fixedSize()
                    Spacer(minLength: 0)
                }
                HStack(spacing: 8) {
                    if !query.isEmpty || configuredOnly || category != nil {
                        Button { resetFilters() } label: { ManagerSymbol("line.3.horizontal.decrease.circle") }
                            .buttonStyle(ToolIconStyle(compact: true))
                            .help(L10n.tr("清除筛选", "Clear filters"))
                            .accessibilityLabel(L10n.tr("清除筛选", "Clear filters"))
                    }
                    if list.count > 1 {
                        Button(allCollapsed ? L10n.tr("全部展开", "Expand all") : L10n.tr("全部折叠", "Collapse all")) {
                            if allCollapsed { collapsed.subtract(list.map(\.id)) }
                            else { collapsed.formUnion(list.map(\.id)) }
                        }
                        .buttonStyle(ToolActionStyle(.secondary, compact: true))
                    }
                }
            }
            Text(L10n.tr("点按键位后输入组合键。Esc 取消，Delete 清空。全局快捷键在后台也有效。", "Click a key field and press a combination. Esc cancels, Delete clears. Global shortcuts also work in the background."))
                .font(.caption).foregroundStyle(Color.managerMuted).fixedSize(horizontal: false, vertical: true)
        }
        .padding(14).toolSurface()
        .onChange(of: query) { collapsed.removeAll() }
        .onChange(of: category) { collapsed.removeAll() }
        .onChange(of: configuredOnly) { collapsed.removeAll() }
        .onChange(of: state.shortcutSource, initial: true) { _, value in
            if let value {
                resetFilters()
                source = value
                state.shortcutSource = nil
            }
        }
        if visible {
            if list.isEmpty {
                CatalogNoMatches { resetFilters(); source = nil }.padding(24)
            }
            ForEach(list) { group in
                ShortcutGroupView(group: group, expanded: Binding(
                    get: { !collapsed.contains(group.category) },
                    set: { expanded in
                        if expanded { collapsed.remove(group.category) }
                        else { collapsed.insert(group.category) }
                    }))
                .padding(14).toolSurface()
            }
        }
    }
}

struct ShortcutRow: View {
    let action: DesktopShortcut
    var compact = false
    @Environment(\.moduleIsSelected) private var visible
    private let center = ShortcutCenter.shared

    var body: some View {
        let value = center.preference(action)
        let scope = value.global ? L10n.tr("全局", "Global") : L10n.tr("应用内", "In app")
        VStack(alignment: .leading, spacing: 5) {
            SettingsPairLayout(minimumLabelWidth: 180, spacing: 9) {
                HStack(spacing: 9) {
                    ManagerSymbol(action.icon).font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Color.managerAccent).frame(width: 20).accessibilityHidden(true)
                    Text(action.title).font(.body.weight(.medium))
                        .fixedSize(horizontal: false, vertical: true)
                }
                ToolButtonFlow(spacing: 9) {
                    if action.canChangeScope {
                        Picker(L10n.tr("生效范围", "Scope"), selection: Binding(get: { value.global }, set: { global in
                            var next = value
                            next.global = global
                            center.update(action, next)
                        })) {
                            Text(L10n.tr("应用内", "In app")).tag(false)
                            Text(L10n.tr("全局", "Global")).tag(true)
                        }.labelsHidden().controlSize(.small).fixedSize().help(scope)
                    } else if !compact {
                        Text(scope).font(.callout).foregroundStyle(.secondary).padding(.trailing, 6)
                    }
                    HStack(spacing: 9) {
                        if visible {
                            ShortcutRecorder(value: value.binding, onChange: { center.assign($0, to: action) },
                                             onRecording: { center.record(action, active: $0) })
                        }
                        Button { center.update(action, action.standard) } label: {
                            ManagerSymbol("arrow.counterclockwise")
                        }
                        .buttonStyle(ToolIconStyle(compact: true))
                        .help(L10n.tr("恢复默认", "Restore default"))
                        .accessibilityLabel(L10n.tr("恢复默认", "Restore default") + " · " + action.title)
                        .disabled(value == action.standard && center.problem(for: action) == nil)
                        // Keep the saved preference editable even if macOS refused registration.
                        Toggle(action.title, isOn: Binding(get: { value.enabled }, set: { enabled in
                            var next = value
                            next.enabled = enabled
                            center.update(action, next)
                        }))
                        .toggleStyle(.switch).controlSize(.small).labelsHidden().disabled(value.binding == nil)
                    }
                }
            }
            if let issue = center.problem(for: action) {
                ToolHeadingLayout(spacing: 8, minimumTitleWidth: 190) {
                    Label(issue, managerSymbol: "exclamationmark.circle").foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                    if value.enabled && value.global && !center.registered.contains(action) {
                        Button(L10n.tr("重试注册", "Retry registration")) { center.update(action, value) }
                            .buttonStyle(.link).fixedSize()
                    }
                }.font(.callout).padding(.leading, 28)
            } else if action == .menu && !MenuVisibility.native && !DesktopTools.shared.enabled || action == .skip && !ClipHistory.shared.enabled {
                Text(action == .menu ? L10n.tr("未启用折叠时打开菜单栏管理。", "Opens Menu Bar when collapsing is off.")
                     : L10n.tr("未启用记录时打开剪贴板管理。", "Opens Clipboard when history is off."))
                    .font(.caption).foregroundStyle(.secondary).padding(.leading, 28)
            }
        }
    }
}
