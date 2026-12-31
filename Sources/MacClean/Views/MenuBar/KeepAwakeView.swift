import SwiftUI
import MacCleanKit

struct KeepAwakeView: View {
    @Bindable private var awake = KeepAwake.shared
    @Environment(\.reduceWorkspaceMotion) private var reduced
    private enum Rules { case power, automation, menu }
    @State private var rules: Rules = .power

    var body: some View {
        GeometryReader { proxy in
            let compact = proxy.size.width < 560
            let wide = proxy.size.width >= 940
            let columns = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 14))
                               : AnyLayout(VStackLayout(spacing: 12))
            VStack(spacing: 12) {
                heading(compact)
                ScrollView {
                    VStack(spacing: 12) {
                        session(stacked: proxy.size.width < 490)
                        columns {
                            LidControl(compact: false)
                                .padding(15).frame(maxWidth: .infinity, alignment: .leading).toolSurface()
                            VStack(spacing: 12) {
                                options
                                AwakeServicesView()
                            }.frame(maxWidth: .infinity)
                        }
                    }
                    .frame(maxWidth: 1150)
                    .padding(2)
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, compact ? 12 : 20).padding(.vertical, 14)
        }
        .onAppear { awake.refreshPower() }
    }

    private func heading(_ compact: Bool) -> some View {
        ToolHeadingLayout(spacing: 9) {
            ToolHeader(item: .awake, subtitle: "")
            let source = awake.connected ? L10n.tr("已接入电源", "On AC") : L10n.tr("使用电池", "On battery")
            HStack(spacing: 5) {
                ManagerSymbol(awake.connected ? "powerplug.fill" : "battery.50percent")
                    .accessibilityLabel(source)
                if !compact { Text(source).accessibilityHidden(true) }
                if let percent = awake.battery { Text("\(percent)%").monospacedDigit() }
            }
            .font(.callout.weight(.medium)).foregroundStyle(Color.managerMuted)
            .padding(.horizontal, compact ? 6 : 10).frame(minHeight: 28)
            .background(Color.managerMuted.opacity(0.08), in: Capsule())
            .accessibilityElement(children: .combine).help(source)
            ShortcutSettingsLink()
            Button { awake.showPopover() } label: {
                Label(L10n.tr("快捷面板", "Quick panel"), managerSymbol: "menubar.rectangle")
            }.buttonStyle(ToolActionStyle(.secondary, compact: true)).fixedSize()
        }
    }

    private func session(stacked: Bool) -> some View {
        let layout = stacked ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 22))
        return VStack(alignment: .leading, spacing: 10) {
            layout {
                AwakeDial(compact: stacked)
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 7) {
                        if !stacked {
                            Text(awake.active ? awake.statusLabel : L10n.tr("按系统设置睡眠", "Normal sleep"))
                                .font(.headline).fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                        if awake.active && awake.end != nil {
                            Button(L10n.tr("+15 分钟", "+15 min")) { awake.extend() }
                                .buttonStyle(ToolActionStyle(.secondary, compact: true))
                                .accessibilityLabel(L10n.tr("延长 15 分钟", "Add 15 minutes"))
                        }
                        Button { awake.toggle() } label: {
                            Label(awake.active ? L10n.tr("停止", "Stop") : L10n.tr("开始唤醒", "Keep awake"),
                                  managerSymbol: awake.active ? "stop.fill" : "power")
                        }
                        .buttonStyle(ToolActionStyle(awake.active ? .destructive : .primary))
                        .fixedSize().accessibilityLabel(awake.toggleLabel)
                    }
                    AwakeDuration()
                }.frame(maxWidth: .infinity)
            }
            if !awake.reason.isEmpty {
                Label(awake.reason, managerSymbol: "info.circle")
                    .font(.callout).foregroundStyle(Color.managerMuted).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .modifier(AwakeGlass())
        .animation(reduced ? nil : .easeOut(duration: 0.21), value: awake.active)
    }

    private var options: some View {
        VStack(alignment: .leading, spacing: 10) {
            ToolFilter(title: L10n.tr("唤醒设置", "Keep Awake options"), selection: $rules, options: [
                .init(.power, L10n.tr("屏幕与电源", "Display & power"), "display"),
                .init(.automation, L10n.tr("自动激活", "Automation"), "bolt"),
                .init(.menu, L10n.tr("菜单栏与通知", "Menu bar & alerts"), "menubar.rectangle")
            ], allowsTwoRows: true)
            Divider()
            Group {
                switch rules {
                case .power: power
                case .automation: automation
                case .menu: appearanceSettings
                }
            }
            .transition(.opacity)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .toolSurface()
        .animation(reduced ? nil : .easeOut(duration: 0.18), value: rules)
    }

    private var power: some View {
        VStack(spacing: 5) {
            AwakeSetting(icon: "display", title: L10n.tr("开盖时允许屏幕休眠，后台任务继续运行", "Allow display sleep while working with the lid open"),
                         value: Binding(get: { !awake.display }, set: { awake.display = !$0 }))
            AwakeSetting(icon: "powerplug", title: L10n.tr("仅连接电源时保持唤醒", "Only keep awake on AC power"), value: $awake.plugOnly)
            HStack(spacing: 9) {
                ManagerSymbol("battery.25percent").frame(width: 26).foregroundStyle(Color.managerMuted)
                Text(L10n.tr("低电量时停止", "Stop on low battery"))
                if let percent = awake.battery {
                    Text(L10n.format("当前 \(percent)%", "Now \(percent)%"))
                        .font(.caption).foregroundStyle(Color.managerMuted).monospacedDigit()
                }
                Spacer(minLength: 0)
                Picker(L10n.tr("电量下限", "Battery threshold"), selection: $awake.cutoff) {
                    Text(L10n.tr("关闭", "Off")).tag(0)
                    ForEach([10, 15, 20, 30, 40, 50], id: \.self) { Text("\($0)%").tag($0) }
                }.labelsHidden().frame(width: 88).disabled(awake.plugOnly)
            }.frame(minHeight: 31)
        }
    }

    private var automation: some View {
        VStack(spacing: 5) {
            AwakeSetting(icon: "power", title: L10n.tr("启动 Mac Manager 时激活", "Activate on app launch"), value: $awake.activateAtLaunch)
            if awake.activateAtLaunch {
                HStack {
                    Text(L10n.tr("启动时长", "Launch duration"))
                    Spacer()
                    Picker(L10n.tr("启动时长", "Launch duration"), selection: $awake.launchMinutes) {
                        ForEach(KeepAwake.presets, id: \.self) { value in
                            Text(KeepAwake.label(value)).tag(value)
                        }
                    }.labelsHidden().fixedSize()
                }.padding(.leading, 35)
                .help(L10n.tr("手动调整本次时长不会改变下次启动的计时。", "Manual changes do not affect the next launch."))
            }
            AwakeSetting(icon: "sunrise", title: L10n.tr("Mac 从睡眠唤醒后激活", "Activate when Mac wakes"), value: $awake.activateOnWake)
            AwakeSetting(icon: "bolt", title: L10n.tr("连接充电器时激活", "Activate on connection to power"), value: $awake.activateOnPower)
            AwakeSetting(icon: "bolt.slash", title: L10n.tr("断开充电器时停止", "Stop when disconnected"),
                         value: Binding(get: { awake.plugOnly || awake.stopOnUnplug }, set: { awake.stopOnUnplug = $0 }))
                .disabled(awake.plugOnly)
                .help(awake.plugOnly ? L10n.tr("仅在接电时唤醒已启用", "AC-only mode is on") : "")
        }
    }

    private var appearanceSettings: some View {
        VStack(alignment: .leading, spacing: 5) {
            AwakeSetting(icon: "cup.and.saucer", title: L10n.tr("在菜单栏常驻咖啡杯图标", "Always show cup in menu bar"), value: $awake.showInMenuBar)
            AwakeSetting(icon: "cursorarrow.click", title: L10n.tr("双击咖啡杯切换唤醒", "Double-click the cup to toggle Keep Awake"), value: $awake.doubleClickToggle)
            Text(awake.clickHint)
                .font(.callout).foregroundStyle(Color.managerMuted)
                .fixedSize(horizontal: false, vertical: true).padding(.leading, 35)
            AwakeSetting(icon: "paintpalette", title: L10n.tr("激活时使用彩色图标", "Color the active icon"), value: $awake.colorIcon)
            AwakeSetting(icon: "bell", title: L10n.tr("允许唤醒通知", "Session notifications"),
                         value: Binding(get: { awake.notifications }, set: awake.setNotifications))
                .disabled(awake.notificationBusy)
            if !awake.notificationMessage.isEmpty {
                Text(awake.notificationMessage).font(.callout).foregroundStyle(Color.managerMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
