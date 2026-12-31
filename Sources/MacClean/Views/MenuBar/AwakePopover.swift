import AppKit
import MacCleanKit
import ServiceManagement
import SwiftUI

struct AwakePopover: View {
    @ObservedObject private var language = InterfaceLanguage.shared
    let maxHeight: CGFloat
    @Bindable private var awake = KeepAwake.shared
    private let login = LaunchAtLoginManager.shared
    private let shortcuts = ShortcutCenter.shared
    @AppStorage("awake.showDuration") private var showDuration = true
    @AppStorage("awake.showSettings") private var showSettings = true
    @AppStorage("workspaceEffects") private var effects = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var editingKey = false
    @State private var contentHeight: CGFloat = 354
    @State private var headerHeight: CGFloat = 98
    @State private var footerHeight: CGFloat = 28

    var body: some View {
        let locale = language.resolved
        panelContent
            .environment(\.locale, Locale(identifier: locale.localeIdentifier))
            .environment(\.layoutDirection, locale.isRightToLeft ? .rightToLeft : .leftToRight)
    }

    @ViewBuilder private var panelContent: some View {
        // A single hierarchy keeps text-field focus and shortcut recording
        // intact when warnings or disclosures change the panel's height.
        let available = max(50, min(530, maxHeight - 2 * 11 - 2 * 9 - headerHeight - footerHeight))
        VStack(spacing: 9) {
            header
                .onGeometryChange(for: CGFloat.self) { ceil($0.size.height) } action: { headerHeight = $0 }
            ScrollView {
                controls
                    .padding(.horizontal, 3)
                    .padding(.vertical, 2)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = ceil($0) }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: min(available, contentHeight))
            HStack {
                Button {
                    awake.closePopover()
                    ManagerStatus.shared.open(.awake)
                } label: {
                    Label(L10n.tr("保持唤醒设置", "Keep Awake settings"), managerSymbol: "slider.horizontal.3")
                }
                .buttonStyle(ToolActionStyle(.secondary, compact: true))
                Spacer(minLength: 0)
                Button(L10n.tr("关闭", "Close")) { awake.closePopover() }
                    .buttonStyle(ToolActionStyle(.secondary, compact: true))
                    .fixedSize()
            }
            .padding(.horizontal, 3)
            .onGeometryChange(for: CGFloat.self) { ceil($0.size.height) } action: { footerHeight = $0 }
        }
        .padding(11)
        .frame(width: 346)
        .fixedSize(horizontal: false, vertical: true)
        .environment(\.workspaceEffects, effects)
        .onAppear { login.refreshStatus() }
    }

    private var header: some View {
        HStack(spacing: 7) {
            AwakeDial(compact: true)
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 5) {
                Toggle(awake.toggleLabel, isOn: Binding(get: { awake.active }, set: { value in
                    if value != awake.active { awake.toggle() }
                }))
                .toggleStyle(.switch).labelsHidden().tint(Color.managerFill)
                .accessibilityLabel(awake.toggleLabel).help(awake.toggleLabel)
                if awake.active, awake.end != nil {
                    Button(L10n.tr("+15 分钟", "+15 min")) { awake.extend() }
                        .buttonStyle(ToolActionStyle(.secondary, compact: true))
                        .help(L10n.tr("延长 15 分钟", "Add 15 minutes"))
                        .accessibilityLabel(L10n.tr("延长 15 分钟", "Add 15 minutes"))
                }
            }.fixedSize()
        }
        .padding(10).modifier(AwakeGlass())
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !awake.reason.isEmpty {
                Label(awake.reason, managerSymbol: "info.circle")
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
            }
            if showDuration {
                AwakeDuration()
                Button { showDuration = false } label: {
                    Label(L10n.tr("收起时长", "Hide duration"), managerSymbol: "chevron.up")
                        .font(.caption.weight(.medium)).foregroundStyle(Color.managerMuted)
                        .frame(maxWidth: .infinity, minHeight: 26).contentShape(Rectangle())
                }.buttonStyle(.plain).modifier(ToolFeedback(radius: 6))
            } else {
                disclosure(L10n.tr("持续时间", "Duration") + " · " + KeepAwake.label(awake.selectedMinutes),
                           icon: "timer", expanded: $showDuration)
            }
            LidControl(compact: true)
                .padding(11).toolSurface()
            disclosure(L10n.tr("设置", "Settings"), icon: "gearshape", expanded: $showSettings)
            if showSettings { settings.padding(8).toolSurface() }
        }
    }

    private func disclosure(_ title: String, icon: String, expanded: Binding<Bool>) -> some View {
        Button { expanded.wrappedValue.toggle() } label: {
            HStack {
                Label(title, managerSymbol: icon).font(.callout.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                ManagerSymbol(expanded.wrappedValue ? "chevron.down" : "chevron.forward")
                    .font(.caption.bold()).accessibilityHidden(true)
                    .animation(reduceMotion || !effects ? nil : .easeOut(duration: 0.19), value: expanded.wrappedValue)
            }
            .padding(.horizontal, 7).frame(minHeight: 28)
            .foregroundStyle(Color.managerMuted).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .modifier(ToolFeedback(radius: 7))
        .help(title).accessibilityLabel(title)
        .accessibilityValue(expanded.wrappedValue ? L10n.tr("展开", "Expanded") : L10n.tr("收起", "Collapsed"))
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
                }.buttonStyle(.link).padding(.leading, 29)
            }
            option("play.fill", L10n.tr("启动时激活", "Activate on launch") + " · " + KeepAwake.label(awake.launchMinutes), $awake.activateAtLaunch)
            option("sunrise", L10n.tr("唤醒后激活", "Activate after wake"), $awake.activateOnWake)
            option("cursorarrow.click", L10n.tr("双击咖啡杯切换唤醒", "Double-click the cup to toggle Keep Awake"), $awake.doubleClickToggle)
                .help(awake.clickHint)
            shortcut
            option("moon", L10n.tr("允许屏幕休眠", "Allow display sleep"),
                   Binding(get: { !awake.display }, set: { awake.display = !$0 }))
            option("bell", L10n.tr("允许通知", "Allow notifications"),
                   Binding(get: { awake.notifications }, set: awake.setNotifications)).disabled(awake.notificationBusy)
            if !awake.notificationMessage.isEmpty {
                Text(awake.notificationMessage).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true).padding(.leading, 29)
            }
            option("menubar.rectangle", L10n.tr("始终显示咖啡杯", "Always show the cup"), $awake.showInMenuBar)
            option("paintpalette", L10n.tr("显示彩色图标", "Color icon"), $awake.colorIcon)
            option("powerplug", L10n.tr("接入电源时激活", "Activate on AC power"), $awake.activateOnPower)
            option("bolt.slash", L10n.tr("断开电源时停止", "Stop when unplugged"),
                   Binding(get: { awake.plugOnly || awake.stopOnUnplug }, set: { awake.stopOnUnplug = $0 }))
                .disabled(awake.plugOnly)
                .help(awake.plugOnly ? L10n.tr("仅在接电时唤醒已启用", "AC-only mode is on") : "")
            option("battery.25percent", L10n.format("电量降至 \(awake.preferredCutoff)% 时停止",
                "Stop at \(awake.preferredCutoff)% battery"),
                   Binding(get: { awake.cutoff > 0 }, set: { awake.cutoff = $0 ? awake.preferredCutoff : 0 }))
                .disabled(awake.plugOnly)
        }
    }

    private var shortcut: some View {
        let key = shortcuts.active(.awake)?.display
        return VStack(alignment: .leading, spacing: 4) {
            Button { editingKey.toggle() } label: {
                HStack(spacing: 10) {
                    ManagerSymbol("keyboard").frame(width: 20).accessibilityHidden(true)
                        .foregroundStyle(key != nil ? Color.managerAccent : .managerMuted)
                    Text(L10n.tr("键盘快捷键", "Keyboard shortcut"))
                        .fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Text(key ?? L10n.tr("设置", "Set")).foregroundStyle(Color.managerMuted)
                        .font(.caption.weight(.semibold)).padding(.horizontal, 6).padding(.vertical, 3)
                        .background(Color.managerMuted.opacity(0.09), in: RoundedRectangle(cornerRadius: 6))
                        .fixedSize()
                    ManagerSymbol(editingKey ? "chevron.down" : "chevron.forward").font(.caption).accessibilityHidden(true)
                }.font(.callout).frame(minHeight: 28).contentShape(Rectangle())
            }.buttonStyle(.plain)
            .modifier(ToolFeedback(radius: 7, tint: .managerAccent))
            .help(L10n.tr("键盘快捷键", "Keyboard shortcut"))
            .accessibilityLabel(L10n.tr("键盘快捷键", "Keyboard shortcut"))
            .accessibilityValue(key ?? L10n.tr("设置", "Set"))
            .accessibilityAddTraits(editingKey ? .isSelected : [])
            if editingKey {
                ShortcutRecorder(value: shortcuts.preference(.awake).binding, onChange: { shortcuts.assign($0, to: .awake) },
                                 onRecording: { shortcuts.record(.awake, active: $0) }).padding(.leading, 29)
                if let issue = shortcuts.problem(for: .awake) {
                    Text(issue).font(.caption).foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true).padding(.leading, 29)
                }
            }
        }
    }

    private func option(_ icon: String, _ title: String, _ value: Binding<Bool>) -> some View {
        AwakeSetting(icon: icon, title: title, value: value, compact: true)
    }
}
