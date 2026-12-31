import MacCleanKit
import SwiftUI

struct MenuBarManagementView: View {
    @Bindable private var tools = DesktopTools.shared
    private enum Section { case layout, visibility, metrics, hotkeys }
    @State private var section = Section.layout
    @State private var showDock = false
    @State private var expandedShortcuts: Set<ShortcutCategory> = [.menu]
    @State private var layoutNote = ""
    @Environment(\.moduleIsSelected) private var visible
    @State private var windowVisible = false
    @State private var observerID = UUID()
    @State private var editingQuickTools = false
    private let launcher = MenuBarLauncher.shared
    @AppStorage(MenuQuickTools.key, store: SharedAppState.defaults) private var shortcutsValue = MenuQuickTools.defaults
    @AppStorage("showMenuBarWidget") private var widget = false
    @AppStorage(MenuReadout.hoverKey, store: SharedAppState.defaults) private var hoverStatus = true

    var body: some View {
        VStack(spacing: 12) {
            ToolHeadingLayout(spacing: 9) {
                ToolHeader(item: .menuBar, subtitle: L10n.tr("整理图标，自定义 M 面板和快捷键", "Arrange icons, customize M and set shortcuts"))
                ShortcutSettingsLink()
                Button { showDock = true } label: {
                    Label(L10n.tr("管理程序坞", "Manage Dock"), managerSymbol: "dock.rectangle")
                }.buttonStyle(ToolActionStyle(.secondary))
            }
            ToolFilter(title: L10n.tr("菜单栏设置", "Menu bar settings"), selection: $section, options: [
                .init(.layout, L10n.tr("图标布局", "Layout"), "menubar.rectangle"),
                .init(.visibility, MenuVisibility.native ? L10n.tr("显示开关", "Visibility") : L10n.tr("折叠设置", "Collapse"),
                      MenuVisibility.native ? "eye" : "rectangle.compress.vertical"),
                .init(.metrics, L10n.tr("M 面板与指标", "M & metrics"), "waveform.path.ecg"),
                .init(.hotkeys, L10n.tr("快捷键", "Shortcuts"), "command")
            ], allowsTwoRows: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            DirectionalScrollView {
                VStack(spacing: 14) {
                    switch section {
                    case .layout: MenuShelfView().toolSurface()
                    case .visibility:
                        if MenuVisibility.native { MenuVisibilityView() }
                        else { dividerSettings }
                    case .metrics: widgetSettings
                    case .hotkeys: shortcuts
                    }
                }.padding(1)
            }
            .id(section)
        }
        .background(PerformanceVisibility(visible: $windowVisible).allowsHitTesting(false))
        .onChange(of: needsShelf, initial: true) { _, selected in
            MenuShelfPages.set(observerID, active: selected)
            if selected { tools.checkLayout() } else { layoutNote = "" }
        }
        .onAppear { MenuShelfPages.set(observerID, active: needsShelf) }
        .onDisappear { MenuShelfPages.set(observerID, active: false) }
        .onChange(of: tools.enabled) { _, _ in layoutNote = "" }
        .onChange(of: tools.collapsed) { _, _ in
            layoutNote = ""
            if needsShelf { MenuShelf.shared.refresh() }
        }
        .sheet(isPresented: $showDock) { RunningAppsView() }
        .sheet(isPresented: $editingQuickTools) {
            MenuToolEditor { editingQuickTools = false }
                .padding(16).frame(width: 388, height: 440)
                .background(MenuDashboardGlass()).tint(.managerAccent)
        }
        .toggleStyle(.switch)
        .tint(.managerAccent)
        .padding(.horizontal, 22).padding(.vertical, 17)
    }

    private var needsShelf: Bool {
        visible && windowVisible && (section == .layout || section == .visibility)
    }

    private var dividerSettings: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                title("rectangle.compress.vertical", L10n.tr("折叠菜单栏图标", "Collapse menu bar icons"))
                Spacer()
                Toggle(L10n.tr("启用分隔线", "Enable separator"),
                       isOn: Binding(get: { tools.enabled }, set: { tools.setEnabled($0) })).labelsHidden()
            }
            Picker(L10n.tr("单击菜单栏控制图标", "Click the control to"), selection: $tools.shelfMode) {
                Text(L10n.tr("展开或收起", "Show or hide")).tag(false)
                Text(L10n.tr("打开聚合浮窗", "Open shelf")).tag(true)
            }.pickerStyle(.menu).fixedSize().disabled(!tools.enabled)
            if tools.misplacedDivider {
                HStack {
                    Label(L10n.tr("箭头位于竖线左侧。请按住 ⌘ 拖动竖线至箭头左边，调整后重试。",
                                  "Command-drag the divider to the left of the arrow before hiding icons."),
                          managerSymbol: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                }
            } else {
                Text(L10n.tr("在屏幕顶部按住 ⌘ 拖移图标到竖线左侧。箭头和 M 留在右侧，右键点箭头可切换模式。",
                             "Command-drag icons left of the divider at the top of the screen. Keep the arrow and M to its right. Right-click the arrow for modes."))
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if tools.enabled {
                ToolButtonFlow(spacing: 9) {
                    Button { tools.peek() } label: {
                        Label(L10n.tr("展开 10 秒", "Show for 10s"), managerSymbol: "timer")
                    }
                    .buttonStyle(ToolActionStyle(isPeeking ? .primary : .secondary, compact: true))
                    .help(L10n.tr("也可按住 ⌥ 点菜单栏箭头。", "Or Option-click the menu bar arrow."))
                    Button { tools.pin() } label: {
                        Label(L10n.tr("保持展开", "Keep open"), managerSymbol: tools.iconMode == .pinned ? "pin.fill" : "pin")
                    }
                    .buttonStyle(ToolActionStyle(tools.iconMode == .pinned ? .primary : .secondary, compact: true))
                    .help(L10n.tr("临时停用自动收起，方便拖移图标。", "Suspend automatic hiding while arranging icons."))
                    Button { tools.focus() } label: {
                        Label(L10n.tr("专注收起", "Focus"), managerSymbol: tools.iconMode == .focus ? "moon.fill" : "moon")
                    }
                    .buttonStyle(ToolActionStyle(tools.iconMode == .focus ? .primary : .secondary, compact: true))
                    .help(L10n.tr("收起并暂停悬停展开。", "Hide icons and suspend hover reveal."))
                    Button(tools.toggleLabel) { tools.toggle() }.buttonStyle(ToolActionStyle(.primary, compact: true))
                }
                modeStatus
            }
            Divider()
            ToolButtonFlow(spacing: 14) {
                Toggle(L10n.tr("启动时收起", "Hide on launch"), isOn: $tools.collapseAtStart)
                Toggle(L10n.tr("悬停箭头展开", "Show on hover"), isOn: $tools.revealOnHover)
                if tools.revealOnHover {
                    Picker(L10n.tr("悬停时间", "Hover delay"), selection: $tools.hoverDelay) {
                        ForEach([150, 350, 600, 1_000], id: \.self) { wait in
                            Text(L10n.format("\(wait) 毫秒", "\(wait) ms")).tag(wait)
                        }
                    }.labelsHidden().frame(width: 100)
                }
            }.disabled(!tools.enabled)
            HStack {
                Picker(L10n.tr("展开后自动收起", "Hide again after"), selection: Binding(
                    get: { tools.hideOnLeave ? -1 : tools.delay },
                    set: { seconds in
                        tools.hideOnLeave = seconds == -1
                        if seconds >= 0 { tools.delay = seconds }
                    })) {
                    Text(L10n.tr("从不", "Never")).tag(0)
                    Text(L10n.tr("指针移开后", "Pointer leaves")).tag(-1)
                    ForEach([5, 10, 30, 60], id: \.self) { t in Text(L10n.format("\(t) 秒", "\(t) seconds")).tag(t) }
                }.fixedSize()
                Spacer()
                if tools.enabled {
                    Button { checkPositions() } label: {
                        Label(L10n.tr("检查分隔线", "Check divider"), managerSymbol: "menubar.rectangle")
                    }
                    .buttonStyle(ToolActionStyle(.secondary, compact: true))
                    .disabled(tools.collapsed)
                }
            }.disabled(!tools.enabled)
            if !layoutNote.isEmpty, !tools.misplacedDivider {
                Text(layoutNote).foregroundStyle(.secondary).font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }.padding(18).toolSurface()
    }

    private func checkPositions() {
        switch tools.checkLayout() {
        case true: layoutNote = L10n.tr("分隔线在箭头左侧，可以收起图标。", "The divider is left of the arrow. Icons can be hidden.")
        case false: layoutNote = ""
        case nil: layoutNote = L10n.tr("暂时读不到图标位置。请展开 macOS 隐藏的菜单栏项目再试。", "Position unavailable. Reveal hidden menu bar items and retry.")
        }
    }

    private var isPeeking: Bool {
        if case .peek = tools.iconMode { return true }
        return false
    }

    @ViewBuilder private var modeStatus: some View {
        Group {
            switch tools.iconMode {
            case .automatic:
                EmptyView()
            case .focus:
                Text(L10n.tr("已暂停悬停展开。点月亮或使用快捷键即可退出专注。", "Hover reveal is paused. Click the moon or use the shortcut to leave Focus."))
            case .pinned:
                Text(L10n.tr("图标保持展开，可拖移整理。再次点“保持展开”恢复自动收起。", "Arrange your icons. Click Keep open again to restore automatic hiding."))
            case .peek(let until):
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let seconds = max(0, Int(ceil(until.timeIntervalSince(context.date))))
                    Text(seconds == 0
                         ? L10n.tr("松开鼠标和 ⌘ 后收起。", "Release the mouse and ⌘ to hide icons.")
                         : L10n.format("\(seconds) 秒后收起", "Hiding in \(seconds)s")).monospacedDigit()
                }
            }
        }.font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private var widgetSettings: some View {
        VStack(spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) {
                    LiveMenuOverview(showing: visible && windowVisible).frame(width: 342)
                    Divider().frame(height: 188)
                    panelSettings.frame(minWidth: 210, idealWidth: 222, maxWidth: .infinity)
                }
                VStack(spacing: 13) {
                    LiveMenuOverview(showing: visible && windowVisible).frame(maxWidth: 390)
                    Divider()
                    panelSettings
                }
            }
            .padding(16).frame(maxWidth: .infinity)
            .background(MenuDashboardGlass())
            MenuReadoutControls().padding(.horizontal, 17).padding(.vertical, 12).toolSurface()
        }
    }

    private var panelSettings: some View {
        VStack(alignment: .leading, spacing: 11) {
            title("menubar.rectangle", L10n.tr("M 面板", "M panel"))
            Text(L10n.tr("单击查看状态，双击打开主窗口，右键打开功能列表。",
                         "Click for status, double-click for the main window, right-click for tools."))
                .font(.callout).foregroundStyle(Color.managerMuted).fixedSize(horizontal: false, vertical: true)
            Toggle(isOn: $hoverStatus) {
                Text(L10n.tr("悬停预览", "Hover preview")).frame(maxWidth: .infinity, alignment: .leading)
            }
            .help(L10n.tr("悬停查看状态与废纸篓占用，移入面板可清理。", "Hover for stats and Trash size. Move into the panel to empty Trash."))
            HStack {
                if launcher.isBusy {
                    TaskSpinner(size: 15).accessibilityLabel(L10n.tr("独立监控小组件", "Standalone monitor"))
                }
                Toggle(isOn: launcher.toggle($widget)) {
                    Text(L10n.tr("独立监控小组件", "Standalone monitor"))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .disabled(launcher.isBusy)
                .help(L10n.tr("随登录启动，单击 M 查看详细面板。", "Starts at login. Click M for a detailed dashboard."))
            }
            if let error = launcher.lastError { Text(error.localizedDescription).foregroundStyle(.red) }
            Button { editingQuickTools = true } label: {
                HStack {
                    Label(L10n.tr("编辑快捷功能", "Edit quick tools"), managerSymbol: "square.grid.2x2")
                    Spacer(minLength: 5)
                    Text("\(MenuQuickTools.items(shortcutsValue).count)").monospacedDigit()
                    ManagerSymbol("chevron.forward").font(.caption).accessibilityHidden(true)
                }
            }.buttonStyle(ToolActionStyle(.secondary, compact: true))
        }
        .controlSize(.small)
    }

    private var shortcuts: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                title("keyboard", L10n.tr("全局快捷键", "Global shortcuts"))
                Spacer()
                ShortcutSettingsLink(showTitle: true)
            }
            Text(L10n.tr("点击键位修改，关闭主窗口后仍可使用。", "Click a shortcut to edit. Global shortcuts work with the window closed."))
                .font(.callout).foregroundStyle(.secondary)
            ForEach(ShortcutCategory.globalGroups) { group in
                Divider()
                ShortcutGroupView(group: group, compact: true, expanded: Binding(
                    get: { expandedShortcuts.contains(group.category) },
                    set: { expanded in
                        if expanded { expandedShortcuts.insert(group.category) }
                        else { expandedShortcuts.remove(group.category) }
                    }))

            }
        }.padding(18).toolSurface()
    }

    private func title(_ symbol: String, _ label: String) -> some View {
        HStack(spacing: 9) {
            ManagerSymbol(symbol).foregroundStyle(Color.managerAccent).frame(width: 19)
            Text(label).font(.system(size: 15, weight: .semibold))
        }
    }
}

// MenuShelf observes one flag, even when the page is open in more than one
// window. Only start or stop polling at the first/last visible page boundary.
@MainActor private enum MenuShelfPages {
    private static var activePages = Set<UUID>()

    static func set(_ id: UUID, active: Bool) {
        let wasEmpty = activePages.isEmpty
        if active { activePages.insert(id) } else { activePages.remove(id) }
        if wasEmpty != activePages.isEmpty {
            MenuShelf.shared.observe(page: !activePages.isEmpty)
        }
    }
}

private struct LiveMenuOverview: View {
    let showing: Bool
    @Environment(\.controlActiveState) private var window
    @Environment(\.scenePhase) private var phase
    @State private var sample: LiveSystemStats.Reading?
    private var monitoring: Bool { showing && window != .inactive && phase != .background }

    var body: some View {
        MenuOverview(stats: sample?.stats, speed: sample?.network)
            .task(id: monitoring) {
                guard monitoring else { return }
                while !Task.isCancelled {
                    let value = await LiveSystemStats.shared.read()
                    guard !Task.isCancelled else { return }
                    sample = value
                    do { try await Task.sleep(for: .seconds(3)) } catch { return }
                }
            }
    }
}
