import MacCleanKit
import SwiftUI

struct ShortcutSettingsLink: View {
    @Environment(AppState.self) private var state
    var showTitle = false

    var body: some View {
        let title = L10n.tr("快捷键设置", "Shortcut settings")
        Button {
            state.shortcutSource = state.selectedSidebarItem
            state.selectedSidebarItem = .settings
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "keyboard").font(.system(size: 15))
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

    private var groups: [(title: String, actions: [DesktopShortcut])] {
        var result: [(String, [DesktopShortcut])] = []
        if let source {
            let actions: [DesktopShortcut] = switch source {
            case .fileBrowser: []
            case .awake: [.awake]
            case .captures: [.recordRegion, .recordWindow, .recordScreen, .pauseRecord, .stopRecord, .capture, .screen, .window, .annotate, .direct, .ocr, .pin, .pinBoard, .editBoard, .pickColor, .palette]
            case .clips: [.clips, .skip]
            case .archives: [.compress, .extract]
            case .menuBar: DesktopShortcut.actions.filter { !$0.localOnly }
            default: []
            }
            result.append((source.title, actions + [.page(source)]))
        } else {
            result.append((L10n.tr("快捷操作", "Quick actions"), DesktopShortcut.actions))
            for section in SidebarSection.allCases {
                let pages = section.items + (section == .main ? [.settings] : [])
                let group = section == .main ? L10n.tr("主页面", "Main pages") : section.title
                result.append((L10n.tr("打开页面 · ", "Open page · ") + group, pages.map { .page($0) }))
            }
        }
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return result.compactMap { title, items in
            let matches = items.filter { action in
                let preference = center.preference(action)
                if configuredOnly && !preference.enabled { return false }
                if term.isEmpty || title.localizedCaseInsensitiveContains(term) { return true }
                if case .page(let page) = action, page.searchAliases.localizedCaseInsensitiveContains(term) { return true }
                return action.title.localizedCaseInsensitiveContains(term)
                    || action.id.localizedCaseInsensitiveContains(term)
                    || preference.binding?.display.localizedCaseInsensitiveContains(term) == true
            }
            return matches.isEmpty ? nil : (title, matches)
        }
    }

    var body: some View {
        let list = groups
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 9) {
                if source != nil {
                    Button { source = nil; query = ""; configuredOnly = false } label: {
                        Label(L10n.tr("全部快捷键", "All shortcuts"), systemImage: "chevron.left")
                    }.buttonStyle(ToolActionStyle(.secondary, compact: true))
                }
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(L10n.tr("搜索功能或快捷键", "Search actions or shortcuts"), text: $query)
                    .textFieldStyle(.plain)
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).accessibilityLabel(L10n.tr("清除搜索", "Clear search"))
                }
                Toggle(L10n.tr("仅看已启用", "Enabled only"), isOn: $configuredOnly)
                    .toggleStyle(.switch).controlSize(.small).fixedSize()
            }
            Text(L10n.tr("点击键位后按组合键，Esc 取消，删除键清空。全局快捷键在后台也有效。", "Click a key field and press a combination. Esc cancels, Delete clears. Global shortcuts also work in the background."))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(16).toolSurface()
        .onChange(of: state.shortcutSource, initial: true) { _, value in
            if let value {
                query = ""
                configuredOnly = false
                source = value
                state.shortcutSource = nil
            }
        }
        if visible {
            if list.isEmpty {
                Text(L10n.tr("未找到匹配的快捷键", "No matching shortcuts"))
                    .frame(maxWidth: .infinity).padding(32).foregroundStyle(.secondary)
            }
            ForEach(list, id: \.title) { group in
                VStack(alignment: .leading, spacing: 10) {
                    Text(group.title).font(.headline).accessibilityAddTraits(.isHeader)
                    ForEach(group.actions) { action in
                        Divider()
                        ShortcutRow(action: action)
                    }
                }
                .padding(16).toolSurface()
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
            HStack(spacing: 9) {
                Image(systemName: action.icon).font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.indigo).frame(width: 20).accessibilityHidden(true)
                Text(action.title).font(.body.weight(.medium)).lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if action.canChangeScope {
                    Picker(L10n.tr("生效范围", "Scope"), selection: Binding(get: { value.global }, set: { global in
                        var next = value
                        next.global = global
                        center.update(action, next)
                    })) {
                        Text(L10n.tr("应用内", "In app")).tag(false)
                        Text(L10n.tr("全局", "Global")).tag(true)
                    }.labelsHidden().controlSize(.small).frame(width: 86)
                } else if !compact {
                    Text(scope).font(.callout).foregroundStyle(.secondary).padding(.trailing, 6)
                }
                if visible {
                    ShortcutRecorder(value: value.binding, onChange: { center.assign($0, to: action) },
                                     onRecording: { center.record(action, active: $0) })
                }
                Button { center.update(action, action.standard) } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .frame(width: 24, height: 28).contentShape(Rectangle())
                }
                .buttonStyle(.plain).foregroundStyle(.secondary)
                .help(L10n.tr("恢复默认", "Restore default"))
                .accessibilityLabel(L10n.tr("恢复默认", "Restore default") + " · " + action.title)
                .disabled(value == action.standard && center.problems[action] == nil)
                // Keep the saved preference editable even if macOS refused registration.
                Toggle(action.title, isOn: Binding(get: { value.enabled }, set: { enabled in
                    var next = value
                    next.enabled = enabled
                    center.update(action, next)
                }))
                .toggleStyle(.switch).controlSize(.small).labelsHidden().disabled(value.binding == nil)
            }
            if let issue = center.problems[action] {
                HStack(spacing: 8) {
                    Label(issue, systemImage: "exclamationmark.circle").foregroundStyle(.orange)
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
