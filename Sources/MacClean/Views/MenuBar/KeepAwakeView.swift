import SwiftUI
import MacCleanKit

struct KeepAwakeView: View {
    @Bindable private var awake = KeepAwake.shared
    @State private var custom = false
    @State private var minutes = 45
    @State private var automatic = true
    @State private var appearance = true

    var body: some View {
        VStack(spacing: 15) {
            HStack(spacing: 10) {
                ToolHeader(item: .awake, subtitle: L10n.tr("下载、演示或长时间任务期间保持运行", "Keep downloads, presentations and long tasks running"))
                ShortcutSettingsLink()
                Button { awake.showPopover() } label: {
                    Label(L10n.tr("快捷面板", "Quick panel"), systemImage: "menubar.rectangle")
                }.buttonStyle(ToolActionStyle(.secondary, compact: true)).fixedSize()
            }
            ScrollView {
                VStack(spacing: 13) {
                    session
                    duration
                    power
                    automation
                    appearanceSettings
                }.padding(1)
            }
        }
        .padding(24)
        .onAppear {
            awake.refreshPower()
            if !KeepAwake.presets.contains(awake.selectedMinutes) { minutes = awake.selectedMinutes }
        }
    }

    private var session: some View {
        HStack(spacing: 15) {
            let tint = awake.active ? Color.orange : .secondary
            Image(systemName: awake.active ? "cup.and.saucer.fill" : "cup.and.saucer")
                .font(.system(size: 29, weight: .medium)).foregroundStyle(tint)
                .frame(width: 58, height: 58).background(tint.opacity(0.13), in: Circle())
            VStack(alignment: .leading, spacing: 4) {
                if awake.active {
                    TimelineView(.periodic(from: .now, by: 1)) { clock in
                        Text(awake.timeLabel(clock.date)).font(.system(size: 26, weight: .bold, design: .rounded).monospacedDigit())
                    }
                    Text(awake.statusLabel)
                        .foregroundStyle(.secondary).font(.callout)
                } else {
                    Text(L10n.tr("按系统设置睡眠", "Normal sleep")).font(.headline)
                    Text(awake.reason.isEmpty ? KeepAwake.label(awake.selectedMinutes) : awake.reason)
                        .foregroundStyle(.secondary).font(.callout).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            if awake.active && awake.end != nil {
                Button(L10n.tr("+15 分钟", "+15 min")) { awake.extend() }
                    .buttonStyle(ToolActionStyle(.secondary, compact: true))
            }
            Button { awake.toggle() } label: {
                Label(awake.active ? L10n.tr("停止", "Stop") : L10n.tr("开始唤醒", "Keep awake"),
                      systemImage: awake.active ? "stop.fill" : "power")
            }.fixedSize().buttonStyle(ToolActionStyle(awake.active ? .destructive : .primary))
        }.padding(17).toolSurface()
    }

    private var duration: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(L10n.tr("持续时间", "Duration")).font(.headline)
                if awake.active {
                    Text(L10n.tr("切换时从现在重新计时", "Changes restart the timer")).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    if !custom { minutes = awake.selectedMinutes == 0 ? 45 : awake.selectedMinutes }
                    custom.toggle()
                } label: {
                    Label(KeepAwake.presets.contains(awake.selectedMinutes) ? L10n.tr("自定义", "Custom") : KeepAwake.label(awake.selectedMinutes), systemImage: "timer")
                }.buttonStyle(ToolActionStyle(custom || !KeepAwake.presets.contains(awake.selectedMinutes) ? .primary : .secondary, compact: true))
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4), spacing: 8) {
                ForEach(KeepAwake.presets, id: \.self) { n in
                    let selected = awake.selectedMinutes == n
                    Button {
                        custom = false
                        awake.chooseDuration(n)
                    } label: {
                        Group {
                            if n == 0 { Label(L10n.tr("不限时", "Unlimited"), systemImage: "infinity") }
                            else { Text(KeepAwake.label(n)) }
                        }
                        .font(.body.weight(.medium))
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .foregroundStyle(selected ? Color.white : .primary)
                        .background(selected ? Color.indigo : .secondary.opacity(0.09), in: RoundedRectangle(cornerRadius: 8))
                        .contentShape(Rectangle())
                    }.buttonStyle(.plain).modifier(ToolFeedback(radius: 8))
                        .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            if custom {
                HStack {
                    TextField(L10n.tr("分钟", "Minutes"), value: $minutes, format: .number)
                        .frame(width: 72).textFieldStyle(.roundedBorder).onSubmit { applyMinutes() }
                    Stepper(L10n.tr("分钟", "Minutes"), value: $minutes, in: 1...1440)
                    Text(L10n.tr("1 至 1440 分钟", "1 to 1440 minutes")).font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    Button(L10n.tr("应用", "Apply"), action: applyMinutes)
                        .buttonStyle(ToolActionStyle(.primary, compact: true)).disabled(!(1...1440).contains(minutes))
                }
            }
        }.padding(16).toolSurface()
    }

    private func applyMinutes() {
        guard (1...1440).contains(minutes) else { return }
        awake.chooseDuration(minutes)
        custom = false
    }

    private func option(_ symbol: String, _ text: String, _ value: Binding<Bool>) -> some View {
        Toggle(isOn: value) {
            HStack(spacing: 10) {
                Image(systemName: symbol).frame(width: 20).foregroundStyle(value.wrappedValue ? Color.indigo : .secondary)
                Text(text).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }.contentShape(Rectangle())
        }.toggleStyle(.switch).controlSize(.small)
    }

    private var power: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Text(L10n.tr("屏幕与电源", "Display & power")).font(.headline)
                Spacer()
                Label(awake.connected ? L10n.tr("已接入电源", "On AC") : L10n.tr("正在用电池", "On battery"),
                      systemImage: awake.connected ? "powerplug" : "battery.50")
                if let percent = awake.battery { Text("\(percent)%").monospacedDigit() }
            }
            Divider()
            option("display", L10n.tr("允许屏幕休眠，后台任务继续运行", "Allow display sleep while tasks continue"),
                   Binding(get: { !awake.display }, set: { awake.display = !$0 }))
            option("powerplug", L10n.tr("仅连接电源时保持唤醒", "Only keep awake on AC power"), $awake.plugOnly)
            HStack {
                Label(L10n.tr("低电量时停止", "Stop on low battery"), systemImage: "battery.25")
                Spacer()
                Picker(L10n.tr("电量下限", "Battery threshold"), selection: $awake.cutoff) {
                    Text(L10n.tr("关闭", "Off")).tag(0)
                    ForEach([10, 15, 20, 30, 40, 50], id: \.self) { Text("\($0)%").tag($0) }
                }.labelsHidden().frame(width: 96).disabled(awake.plugOnly)
            }
            Text(L10n.tr("仅阻止闲置睡眠。合盖和手动睡眠遵循系统设置，退出 Mac Manager 会结束唤醒。",
                         "Prevents idle sleep only. Lid and manual sleep settings still apply. Quitting ends the session."))
                .foregroundStyle(.secondary).font(.callout).fixedSize(horizontal: false, vertical: true)
        }.padding(16).toolSurface()
    }

    private var automation: some View {
        DisclosureGroup(isExpanded: $automatic) {
            VStack(spacing: 11) {
                option("power", L10n.tr("启动 Mac Manager 时激活", "Activate on app launch"), $awake.activateAtLaunch)
                if awake.activateAtLaunch {
                    Picker(L10n.tr("启动时长", "Launch duration"), selection: $awake.launchMinutes) {
                        ForEach(KeepAwake.presets, id: \.self) { value in
                            Text(KeepAwake.label(value)).tag(value)
                        }
                    }
                    .help(L10n.tr("手动调整本次时长不会改变下次启动的计时。", "Manual changes do not affect the next launch."))
                }
                option("sunrise", L10n.tr("Mac 从睡眠唤醒后激活", "Activate when Mac wakes"), $awake.activateOnWake)
                option("bolt", L10n.tr("连接充电器时激活", "Activate on connection to power"), $awake.activateOnPower)
                option("bolt.slash", L10n.tr("断开充电器时停止", "Stop when disconnected"),
                       Binding(get: { awake.plugOnly || awake.stopOnUnplug }, set: { awake.stopOnUnplug = $0 }))
                    .disabled(awake.plugOnly)
            }.padding(.top, 10)
        } label: { Text(L10n.tr("自动激活", "Automation")).font(.headline) }
            .padding(16).toolSurface()
    }

    private var appearanceSettings: some View {
        DisclosureGroup(isExpanded: $appearance) {
            VStack(alignment: .leading, spacing: 11) {
                option("cup.and.saucer", L10n.tr("在菜单栏常驻咖啡杯图标", "Always show cup in menu bar"), $awake.showInMenuBar)
                option("cursorarrow.click", L10n.tr("左键单击切换唤醒，右键打开面板", "Left click to toggle, right click for the panel"), $awake.leftClickToggle)
                option("paintpalette", L10n.tr("激活时使用彩色图标", "Color the active icon"), $awake.colorIcon)
                option("bell", L10n.tr("允许唤醒通知", "Session notifications"),
                       Binding(get: { awake.notifications }, set: { awake.setNotifications($0) }))
                    .disabled(awake.notificationBusy)
                if !awake.notificationMessage.isEmpty {
                    Text(awake.notificationMessage).font(.callout).foregroundStyle(.secondary)
                }
            }.padding(.top, 10)
        } label: { Text(L10n.tr("菜单栏与通知", "Menu bar & notifications")).font(.headline) }
            .padding(16).toolSurface()
    }
}
