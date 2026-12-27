import AppKit
import MacCleanKit
import ServiceManagement
import SwiftUI

struct AwakePopover: View {
    let maxHeight: CGFloat
    @Bindable private var awake = KeepAwake.shared
    private let login = LaunchAtLoginManager.shared
    private let shortcuts = ShortcutCenter.shared
    @AppStorage("awake.showDuration") private var showDuration = true
    @AppStorage("awake.showSettings") private var showSettings = true
    @State private var custom = false
    @State private var durationText = ""
    @State private var editingKey = false
    @FocusState private var editingMinutes: Bool

    var body: some View {
        let available = max(80, maxHeight - 106)
        VStack(alignment: .leading, spacing: 8) {
            header
            Divider()
            ViewThatFits(in: .vertical) {
                controls.fixedSize(horizontal: false, vertical: true)
                ScrollView { controls.padding(.trailing, 5) }.frame(height: available)
            }
            .frame(maxHeight: available)
            .fixedSize(horizontal: false, vertical: true)
            Divider()
            HStack {
                Button {
                    awake.closePopover()
                    ManagerStatus.shared.open(.awake)
                } label: {
                    Label(L10n.tr("保持唤醒设置", "Keep Awake settings"), systemImage: "gearshape")
                }
                Spacer()
                Button(L10n.tr("关闭", "Close")) { awake.closePopover() }
            }
            .buttonStyle(.plain).foregroundStyle(.secondary).font(.callout)
        }
        .padding(.horizontal, 15).padding(.vertical, 12)
        .frame(width: 346)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { login.refreshStatus() }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: awake.active ? "cup.and.saucer.fill" : "cup.and.saucer")
                .font(.system(size: 21, weight: .medium))
                .foregroundStyle(awake.active ? Color.orange : Color.secondary)
                .frame(width: 27)
            VStack(alignment: .leading, spacing: 3) {
                Text(L10n.tr("保持唤醒", "Keep Awake")).font(.headline)
                Text(awake.statusLabel).font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
            if awake.active, awake.end != nil {
                Button("+15") { awake.extend() }
                    .controlSize(.small).help(L10n.tr("延长 15 分钟", "Add 15 minutes"))
                    .accessibilityLabel(L10n.tr("延长 15 分钟", "Add 15 minutes"))
            }
            Toggle(awake.toggleLabel, isOn: Binding(get: { awake.active }, set: { value in
                if value != awake.active { awake.toggle() }
            })).toggleStyle(.switch).labelsHidden()
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 7) {
            if !awake.reason.isEmpty {
                Text(awake.reason).font(.callout).fixedSize(horizontal: false, vertical: true)
            }
            disclosure(L10n.tr("持续时间", "Duration"), expanded: $showDuration)
            if showDuration {
                durations
                if custom { customDuration }
                if awake.active {
                    TimelineView(.periodic(from: .now, by: 1)) { clock in
                        HStack {
                            Text(awake.end == nil ? L10n.tr("已唤醒", "Elapsed") : L10n.tr("剩余", "Remaining"))
                            Text(awake.timeLabel(clock.date)).monospacedDigit()
                            Spacer()
                            Text(L10n.tr("切换时长会重新计时", "Choosing a duration restarts the timer"))
                                .lineLimit(1).minimumScaleFactor(0.8)
                        }.font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            Divider()
            disclosure(L10n.tr("设置", "Settings"), expanded: $showSettings)
            if showSettings {
                settings
            }
        }
    }

    private func disclosure(_ title: String, expanded: Binding<Bool>) -> some View {
        Button { expanded.wrappedValue.toggle() } label: {
            HStack {
                Text(title).fontWeight(.semibold)
                Spacer()
                Image(systemName: expanded.wrappedValue ? "chevron.down" : "chevron.right")
                    .font(.caption.bold()).foregroundStyle(.secondary)
            }.frame(height: 23).contentShape(Rectangle())
        }.buttonStyle(.plain)
            .accessibilityValue(expanded.wrappedValue ? L10n.tr("展开", "Expanded") : L10n.tr("收起", "Collapsed"))
    }

    private var durations: some View {
        HStack(spacing: 3) {
            ForEach(KeepAwake.presets, id: \.self) { value in
                let label = KeepAwake.label(value)
                let selected = awake.selectedMinutes == value
                Button {
                    custom = false
                    awake.chooseDuration(value)
                } label: {
                    Group {
                        if value == 0 { Image(systemName: "infinity") }
                        else { Text(verbatim: value < 60 ? "\(value)" : "\(value/60)h") }
                    }
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .frame(width: 32, height: 32)
                    .foregroundStyle(selected ? Color.white : Color.primary)
                    .background(selected ? Color.blue : .primary.opacity(0.075), in: Circle())
                    .contentShape(Rectangle())
                }.buttonStyle(.plain).modifier(ToolFeedback(radius: 16, tint: .blue)).help(label).accessibilityLabel(label)
                    .accessibilityAddTraits(selected ? .isSelected : [])
            }
            let selected = !KeepAwake.presets.contains(awake.selectedMinutes)
            Button {
                durationText = String(awake.selectedMinutes == 0 ? 60 : awake.selectedMinutes)
                custom.toggle()
            } label: {
                Image(systemName: "timer").font(.system(size: 15, weight: .medium))
                    .frame(width: 32, height: 32)
                    .foregroundStyle(selected ? Color.white : Color.primary)
                    .background(selected ? Color.blue : .primary.opacity(0.075), in: Circle())
                    .contentShape(Rectangle())
            }.buttonStyle(.plain).help(L10n.tr("自定义分钟数", "Custom duration in minutes"))
                .accessibilityLabel(L10n.tr("自定义分钟数", "Custom duration in minutes"))
                .accessibilityAddTraits(selected ? .isSelected : [])
        }
    }

    private var customDuration: some View {
        HStack {
            TextField("1–1440", text: $durationText)
                .textFieldStyle(.roundedBorder).frame(width: 78).focused($editingMinutes)
                .onSubmit(applyDuration).onAppear { editingMinutes = true }
                .onExitCommand { custom = false }
            Text(L10n.tr("分钟", "minutes"))
            Spacer()
            Button(L10n.tr("取消", "Cancel")) { custom = false }
            Button(L10n.tr("应用", "Apply"), action: applyDuration)
                .buttonStyle(.borderedProminent).disabled(!(1...1440).contains(Int(durationText) ?? 0))
        }
    }

    private func applyDuration() {
        guard let value = Int(durationText), (1...1440).contains(value) else { return }
        awake.chooseDuration(value)
        custom = false
    }

    @ViewBuilder private var settings: some View {
        VStack(alignment: .leading, spacing: 1) {
            option("power", L10n.tr("登录时启动 Mac Manager", "Launch Mac Manager at login"),
                   Binding(get: { login.isEnabled }, set: { enabled in
                guard !login.isBusy else { return }
                Task {
                    let result = await login.setEnabled(enabled)
                    UserDefaults.standard.set(result, forKey: "launchAtLogin")
                }
            })).disabled(login.isBusy)
            if login.status == .requiresApproval || login.lastError != nil {
                Button(L10n.tr("到设置中检查登录项", "Review login item in Settings")) {
                    awake.closePopover()
                    ManagerStatus.shared.open(.settings)
                }.buttonStyle(.link).padding(.leading, 36)
            }
            option("play.fill", L10n.tr("启动时激活", "Activate on launch") + " · " + KeepAwake.label(awake.launchMinutes), $awake.activateAtLaunch)
            option("sunrise", L10n.tr("唤醒后激活", "Activate after wake"), $awake.activateOnWake)
            option("cursorarrow.click", L10n.tr("左键单击切换，右键设置", "Left-click to toggle, right-click for options"), $awake.leftClickToggle)
            shortcut
            option("moon", L10n.tr("允许屏幕休眠", "Allow display sleep"),
                   Binding(get: { !awake.display }, set: { awake.display = !$0 }))
            option("bell", L10n.tr("允许通知", "Allow notifications"),
                   Binding(get: { awake.notifications }, set: awake.setNotifications)).disabled(awake.notificationBusy)
            if !awake.notificationMessage.isEmpty {
                Text(awake.notificationMessage).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true).padding(.leading, 36)
            }
            option("menubar.rectangle", L10n.tr("始终显示咖啡杯", "Always show the cup"), $awake.showInMenuBar)
            option("paintpalette", L10n.tr("显示彩色图标", "Color icon"), $awake.colorIcon)
            option("powerplug", L10n.tr("接入电源时激活", "Activate on AC power"), $awake.activateOnPower)
            option("bolt.slash", L10n.tr("断开电源时停止", "Stop when unplugged"),
                   Binding(get: { awake.plugOnly || awake.stopOnUnplug }, set: { awake.stopOnUnplug = $0 }))
                .disabled(awake.plugOnly)
                .help(awake.plugOnly ? L10n.tr("仅在接电时唤醒已启用", "AC-only mode is on") : "")
            option("battery.25percent", L10n.tr("电量降至 \(awake.preferredCutoff)% 时停止",
                "Stop at \(awake.preferredCutoff)% battery"),
                   Binding(get: { awake.cutoff > 0 }, set: { awake.cutoff = $0 ? awake.preferredCutoff : 0 }))
                .disabled(awake.plugOnly)
            Text(L10n.tr("合盖和手动睡眠遵循系统设置。", "Lid close and manual sleep follow macOS settings."))
                .font(.caption).foregroundStyle(.secondary).padding(.top, 4)
        }
    }

    private var shortcut: some View {
        let key = shortcuts.active(.awake)?.display
        return VStack(alignment: .leading, spacing: 4) {
            Button { editingKey.toggle() } label: {
                HStack(spacing: 10) {
                    circle("keyboard", on: key != nil)
                    Text(L10n.tr("键盘快捷键", "Keyboard shortcut"))
                    Spacer()
                    Text(key ?? L10n.tr("设置", "Set")).foregroundStyle(.secondary)
                    Image(systemName: editingKey ? "chevron.down" : "chevron.right").font(.caption)
                }.frame(minHeight: 32).contentShape(Rectangle())
            }.buttonStyle(.plain)
            if editingKey {
                ShortcutRecorder(value: shortcuts.preference(.awake).binding, onChange: { shortcuts.assign($0, to: .awake) },
                                 onRecording: { shortcuts.record(.awake, active: $0) }).padding(.leading, 36)
                if let issue = shortcuts.problems[.awake] {
                    Text(issue).font(.caption).foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true).padding(.leading, 36)
                }
            }
        }
    }

    private func option(_ icon: String, _ title: String, _ value: Binding<Bool>) -> some View {
        Button { value.wrappedValue.toggle() } label: {
            HStack(spacing: 10) {
                circle(icon, on: value.wrappedValue)
                Text(title).lineLimit(2).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if value.wrappedValue {
                    Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.blue)
                }
            }.frame(minHeight: 32).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .modifier(ToolFeedback(radius: 7, tint: .blue))
        .accessibilityRepresentation { Toggle(title, isOn: value).toggleStyle(.switch).labelsHidden().accessibilityLabel(title) }
    }

    private func circle(_ symbol: String, on: Bool) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 13, weight: .medium))
            .frame(width: 26, height: 26)
            .foregroundStyle(on ? Color.white : Color.primary)
            .background(on ? Color.blue : .primary.opacity(0.075), in: Circle())
            .accessibilityHidden(true)
    }
}
