import MacCleanKit
import SwiftUI

struct MenuBarManagementView: View {
    @Bindable private var tools = DesktopTools.shared
    @State private var showDock = false
    @State private var expandedShortcuts: Set<ShortcutCategory> = [.menu]
    @State private var layoutNote = ""
    @Environment(\.moduleIsSelected) private var visible
    private let launcher = MenuBarLauncher.shared
    @AppStorage("showMenuBarWidget") private var widget = false
    @AppStorage(MenuReadout.hoverKey, store: SharedAppState.defaults) private var hoverStatus = true

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                ToolHeader(item: .menuBar, subtitle: L10n.tr("整理顶部图标，设置常用工具的全局快捷键", "Organize status items and set up global shortcuts"))
                ShortcutSettingsLink()
                Button { showDock = true } label: {
                    Label(L10n.tr("管理程序坞", "Manage Dock"), systemImage: "dock.rectangle")
                }.buttonStyle(ToolActionStyle(.secondary))
            }
            ScrollView {
                VStack(spacing: 14) {
                    MenuShelfView().toolSurface()
                    if MenuVisibility.native { MenuVisibilityView() }
                    else { dividerSettings }
                    widgetSettings
                    shortcuts
                }
                .padding(1)
            }
        }
        .onChange(of: visible, initial: true) { _, selected in
            MenuShelf.shared.observe(page: selected)
            if selected { tools.checkLayout() } else { layoutNote = "" }
        }
        .onDisappear { MenuShelf.shared.observe(page: false) }
        .onChange(of: tools.enabled) { _, _ in layoutNote = "" }
        .onChange(of: tools.collapsed) { _, _ in
            layoutNote = ""
            if visible { MenuShelf.shared.refresh() }
        }
        .sheet(isPresented: $showDock) { RunningAppsView() }
        .toggleStyle(.switch)
        .padding(24)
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
            }.pickerStyle(.segmented).disabled(!tools.enabled)
            if tools.misplacedDivider {
                HStack {
                    Label(L10n.tr("箭头位于竖线左侧。请按住 ⌘ 拖动竖线至箭头左边，调整后重试。",
                                  "Command-drag the divider to the left of the arrow before hiding icons."),
                          systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                }
            } else {
                Text(L10n.tr("在屏幕顶部按住 ⌘ 拖移图标到竖线左侧。箭头和 M 留在右侧，右键点箭头可切换模式。",
                             "Command-drag icons left of the divider at the top of the screen. Keep the arrow and M to its right. Right-click the arrow for modes."))
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if tools.enabled {
                HStack(spacing: 9) {
                    Button { tools.peek() } label: {
                        Label(L10n.tr("展开 10 秒", "Show for 10s"), systemImage: "timer")
                    }
                    .buttonStyle(ToolActionStyle(isPeeking ? .primary : .secondary, compact: true))
                    .help(L10n.tr("也可按住 ⌥ 点菜单栏箭头。", "Or Option-click the menu bar arrow."))
                    Button { tools.pin() } label: {
                        Label(L10n.tr("保持展开", "Keep open"), systemImage: tools.iconMode == .pinned ? "pin.fill" : "pin")
                    }
                    .buttonStyle(ToolActionStyle(tools.iconMode == .pinned ? .primary : .secondary, compact: true))
                    .help(L10n.tr("临时停用自动收起，方便拖移图标。", "Suspend automatic hiding while arranging icons."))
                    Button { tools.focus() } label: {
                        Label(L10n.tr("专注收起", "Focus"), systemImage: tools.iconMode == .focus ? "moon.fill" : "moon")
                    }
                    .buttonStyle(ToolActionStyle(tools.iconMode == .focus ? .primary : .secondary, compact: true))
                    .help(L10n.tr("收起并暂停悬停展开。", "Hide icons and suspend hover reveal."))
                    Spacer(minLength: 0)
                    Button(tools.toggleLabel) { tools.toggle() }.buttonStyle(ToolActionStyle(.primary, compact: true))
                }
                modeStatus
            }
            Divider()
            HStack(spacing: 20) {
                Toggle(L10n.tr("启动时收起", "Hide on launch"), isOn: $tools.collapseAtStart)
                Toggle(L10n.tr("悬停箭头展开", "Show on hover"), isOn: $tools.revealOnHover)
                if tools.revealOnHover {
                    Picker(L10n.tr("悬停时间", "Hover delay"), selection: $tools.hoverDelay) {
                        ForEach([150, 350, 600, 1_000], id: \.self) { wait in
                            Text(L10n.tr("\(wait) 毫秒", "\(wait) ms")).tag(wait)
                        }
                    }.labelsHidden().frame(width: 100)
                }
                Spacer(minLength: 0)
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
                    ForEach([5, 10, 30, 60], id: \.self) { t in Text(L10n.tr("\(t) 秒", "\(t) seconds")).tag(t) }
                }.fixedSize()
                Spacer()
                if tools.enabled {
                    Button { checkPositions() } label: {
                        Label(L10n.tr("检查分隔线", "Check divider"), systemImage: "menubar.rectangle")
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
                         : L10n.tr("\(seconds) 秒后收起", "Hiding in \(seconds)s")).monospacedDigit()
                }
            }
        }.font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private var widgetSettings: some View {
        VStack(alignment: .leading, spacing: 12) {
            MenuReadoutControls()
            Divider()
            Toggle(isOn: $hoverStatus) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.tr("悬停预览", "Hover preview")).fontWeight(.medium)
                    Text(L10n.tr("悬停 M 查看 CPU、内存、磁盘、网速和废纸篓占用。移入面板可清理废纸篓。",
                                 "Hover over M to see CPU, memory, disk, network speed and Trash size. Move into the panel to empty Trash."))
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.tr("独立监控小组件", "Standalone monitor")).fontWeight(.medium)
                    Text(L10n.tr("单击 M 查看状态，双击打开主窗口，右键查看功能列表。开启小组件后随登录启动，单击显示详细面板。",
                                 "Click M for stats, double-click for the main window, right-click for tools. The standalone monitor starts at login and shows a detailed dashboard."))
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }.frame(maxWidth: .infinity, alignment: .leading)
                if launcher.isBusy { ProgressView().controlSize(.small) }
                Toggle(L10n.tr("独立监控小组件", "Standalone monitor"), isOn: $widget).labelsHidden().disabled(launcher.isBusy)
            }
            if let error = launcher.lastError { Text(error.localizedDescription).foregroundStyle(.red) }
        }.padding(18).toolSurface()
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
            Image(systemName: symbol).foregroundStyle(.indigo).frame(width: 19)
            Text(label).font(.system(size: 15, weight: .semibold))
        }
    }
}
