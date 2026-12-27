import MacCleanKit
import SwiftUI

struct MenuBarManagementView: View {
    @Bindable private var tools = DesktopTools.shared
    @State private var showDock = false
    private let launcher = MenuBarLauncher.shared
    @AppStorage("showMenuBarWidget") private var widget = false
    @AppStorage(MenuBarMetric.defaultsKey, store: SharedAppState.defaults) private var metric = MenuBarMetric.diskFree.rawValue

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                ToolHeader(item: .menuBar, subtitle: L10n.tr("整理顶部图标，设置常用工具的全局快捷键", "Organize status items and set up global shortcuts"))
                Button { showDock = true } label: {
                    Label(L10n.tr("管理程序坞", "Manage Dock"), systemImage: "dock.rectangle")
                }.buttonStyle(ToolActionStyle(.secondary))
            }
            ScrollView {
                VStack(spacing: 14) {
                    dividerSettings
                    widgetSettings
                    shortcuts
                }
                .padding(1)
            }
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
            HStack(spacing: 13) {
                Image(systemName: "apple.logo")
                Text("Mac Manager").fontWeight(.semibold)
                Spacer()
                if !tools.collapsed {
                    Image(systemName: "cloud")
                    Image(systemName: "headphones")
                    Image(systemName: "bubble.left.and.bubble.right")
                    Capsule().fill(.white.opacity(0.95)).frame(width: 2, height: 22)
                }
                Button { tools.toggle() } label: {
                    Image(systemName: tools.collapsed ? "chevron.left" : "chevron.right")
                        .font(.system(size: 13, weight: .bold))
                        .frame(width: 29, height: 27)
                        .background(.white.opacity(0.21), in: RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain).disabled(!tools.enabled)
                .accessibilityLabel(collapseTitle)
                Image(systemName: "battery.100")
                Image(systemName: "wifi")
                Image(systemName: "switch.2")
            }
            .accessibilityLabel(L10n.tr("菜单栏布局示意", "Menu bar example"))
            .padding(.horizontal, 17).frame(height: 52)
            .foregroundStyle(.white)
            .background(LinearGradient(colors: [Color.indigo, Color(red: 0.12, green: 0.43, blue: 0.63)],
                                       startPoint: .leading, endPoint: .trailing),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .animation(.easeInOut(duration: 0.18), value: tools.collapsed)
            Text(L10n.tr("开启后，在屏幕顶部按住 ⌘，将可移动的图标拖到竖线左侧。保持箭头在竖线右侧，点箭头即可切换显示。",
                         "Hold ⌘ and drag movable icons to the left of the divider in the actual menu bar. Keep the arrow to its right and click it to show or hide icons."))
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Picker(L10n.tr("展开后自动收起", "Hide again after"), selection: $tools.delay) {
                    Text(L10n.tr("从不", "Never")).tag(0)
                    ForEach([10, 30, 60], id: \.self) { t in Text(L10n.tr("\(t) 秒", "\(t) seconds")).tag(t) }
                }.fixedSize()
                Spacer()
                Button(collapseTitle) { tools.toggle() }.buttonStyle(ToolActionStyle(.primary))
            }.disabled(!tools.enabled)
        }.padding(18).toolSurface()
    }

    private var collapseTitle: String {
        tools.collapsed ? L10n.tr("展开图标", "Expand icons") : L10n.tr("收起图标", "Collapse icons")
    }

    private var widgetSettings: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                title("gauge.with.dots.needle.67percent", L10n.tr("系统状态小组件", "System monitor"))
                Spacer()
                if launcher.isBusy { ProgressView().controlSize(.small) }
                Picker(L10n.tr("显示指标", "Metric"), selection: $metric) {
                    ForEach(MenuBarMetric.allCases) { metric in
                        Text(metric.localizedName).tag(metric.rawValue)
                    }
                }.labelsHidden().frame(maxWidth: 154).disabled(!widget)
                Toggle(L10n.tr("启用小组件", "Enable widget"), isOn: $widget).labelsHidden().disabled(launcher.isBusy)
            }
            Text(L10n.tr("开启后随登录启动，可从菜单栏查看系统用量并快速打开效率工具。", "Starts at login. Check live usage and open your utilities from the menu bar."))
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let error = launcher.lastError { Text(error.localizedDescription).foregroundStyle(.red) }
        }.padding(18).toolSurface()
    }

    private var shortcuts: some View {
        VStack(alignment: .leading, spacing: 11) {
            title("keyboard", L10n.tr("全局快捷键", "Global shortcuts"))
            Text(L10n.tr("主应用运行时有效。关闭窗口后仍可使用，退出应用后停用。", "Available while Mac Manager is running, even with its window closed."))
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            ForEach(DesktopShortcut.allCases) { shortcut in
                Divider()
                HStack(spacing: 6) {
                    Text(shortcut.title)
                    Spacer()
                    if shortcut == .menu && !tools.enabled {
                        Text(L10n.tr("先启用折叠", "Enable collapsing first")).font(.caption).foregroundStyle(.secondary)
                    }
                    ForEach(["⌃", "⌥", shortcut.letter], id: \.self) { key in
                        Text(key).font(.system(size: 13, weight: .semibold, design: .rounded))
                            .frame(width: 25, height: 23).background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
                    }
                    Toggle(shortcut.title, isOn: Binding(get: { tools.registered.contains(shortcut) },
                        set: { tools.register(shortcut, enabled: $0) })).labelsHidden().padding(.leading, 8)
                }.disabled(shortcut == .menu && !tools.enabled)
                if tools.conflicts.contains(shortcut) {
                    Text(L10n.tr("无法启用，请检查快捷键是否已被占用。", "Could not register this shortcut. Check for conflicts."))
                        .font(.caption).foregroundStyle(.red)
                }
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
