import ServiceManagement
import SwiftUI
import MacCleanKit

struct LidControl: View {
    let compact: Bool
    private let session = LidSession.shared
    private let awake = KeepAwake.shared
    @State private var confirmRestore = false
    @State private var confirmUninstall = false

    private let screen = LidScreen.shared
    @Environment(\.moduleIsSelected) private var selected
    private var busy: Bool { SleepPolicy.shared.correcting || session.pending || session.stopping || session.checking }
    private var title: String { L10n.tr("合盖后台运行", "Run with lid closed") }

    private var detail: String {
        if session.checking { return L10n.tr("正在连接电源助手…", "Connecting to the power helper…") }
        if session.needsRecovery || session.pending || session.stopping { return session.message }
        if session.externalSleepBlock && SleepPolicy.shared.correcting {
            return L10n.tr("正在恢复系统睡眠…", "Restoring normal sleep…")
        }
        if session.externalSleepBlock {
            return L10n.tr("其他任务已禁用系统睡眠。请先检查远程控制等应用的防休眠设置。",
                           "Another task has disabled sleep. Check other apps that may prevent sleep.")
        }
        if !session.message.isEmpty { return session.message }
        if session.running {
            let end = min(awake.end ?? .distantFuture, session.until ?? .distantFuture)
            let time = end.displayString(date: .omitted, time: .shortened)
            return L10n.format("合盖锁定并关闭所有显示器，后台运行至 \(time)。拔电即结束。",
                           "Closing the lid locks and turns off all displays. Runs until \(time) or unplugged.")
        }
        if !session.installed {
            return L10n.tr("首次使用需安装电源助手，普通唤醒无需安装。", "Install the power helper for closed-lid mode only.")
        }
        if !session.ready {
            return compact ? L10n.tr("无法连接电源助手。", "Power helper unavailable.")
                : L10n.tr("请在「登录项与扩展」中允许 Mac Manager 在后台运行，然后重新检查。",
                          "Allow Mac Manager in Login Items & Extensions and check again.")
        }
        if !awake.connected {
            return L10n.tr("使用电池时合盖睡眠。接电后可让屏幕锁定熄灭、后台继续运行。", "On battery. Plug in to lock the screen and keep tasks running with the lid closed.")
        }
        return L10n.tr("开启后合盖会锁屏、关闭所有显示器，后台任务继续运行。",
                       "Close the lid to lock and turn off all displays while tasks keep running.")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 8 : 12) {
            if LidSession.hasLid || session.needsRecovery {
                HStack(spacing: 8) {
                    AwakeBadge(symbol: "laptopcomputer", compact: compact,
                               warning: session.needsRecovery || session.externalSleepBlock)
                    Text(title).font(compact ? .callout.weight(.semibold) : .headline)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    if !compact && !session.running {
                        Text(L10n.tr("仅接电", "AC only")).font(.caption.weight(.medium))
                            .foregroundStyle(Color.managerMuted)
                            .padding(.horizontal, 7).padding(.vertical, 3)
                            .background(Color.managerMuted.opacity(0.09), in: Capsule())
                    }
                    action.fixedSize()
                }
                VStack(alignment: .leading, spacing: 7) {
                    Text(detail)
                        .foregroundStyle(session.needsRecovery || session.externalSleepBlock ? Color.orange : .managerMuted)
                    if session.running || (!compact && !session.needsRecovery && session.installed) {
                        Label(L10n.tr("仅本次生效，最长 8 小时。拔电、停止唤醒或退出时恢复系统睡眠。请保持通风，勿放入包内。",
                                      "This session only, up to 8 hours. Unplug, stop Keep Awake or quit to restore sleep. Ensure ventilation. Never put it in a bag."),
                              managerSymbol: "exclamationmark.triangle")
                            .font(.caption)
                            .padding(8).frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.orange.opacity(0.11), in: RoundedRectangle(cornerRadius: 9))
                    }
                    if !compact && session.installed && !session.needsRecovery && !session.externalSleepBlock { helperActions }
                }
                .font(compact ? .caption : .callout)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, compact ? 0 : 38)
                Divider()
            }
            lockControls
            if LidSession.hasLid {
                Divider()
                SleepPolicyControl(compact: compact)
            }
        }
        .tint(Color.managerFill)
        .onChange(of: compact || selected, initial: true) { _, visible in
            if visible { checkHelper() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if compact || selected { checkHelper() }
        }
        .alert(L10n.tr("恢复系统睡眠？", "Restore system sleep?"), isPresented: $confirmRestore) {
            Button(L10n.tr("取消", "Cancel"), role: .cancel) {}
            Button(L10n.tr("确认恢复", "Restore")) {
                if session.needsRecovery && !busy { session.restoreSleep() }
            }
        } message: {
            Text(L10n.tr("将恢复上次任务更改的系统睡眠设置，请先确认其他工具没有禁用睡眠。",
                         "Restore sleep from the previous session. Check that no other tool needs sleep disabled."))
        }
        .alert(L10n.tr("卸载电源助手？", "Uninstall the power helper?"), isPresented: $confirmUninstall) {
            Button(L10n.tr("取消", "Cancel"), role: .cancel) {}
            Button(L10n.tr("卸载", "Uninstall"), role: .destructive) {
                if session.installed && !busy && !session.running && !session.needsRecovery { session.uninstall() }
            }
        } message: {
            Text(L10n.tr("卸载需要管理员批准。普通唤醒不受影响，再次使用合盖唤醒时需重新安装。",
                         "Removal requires administrator approval. Basic Keep Awake will still work. Reinstall the helper to use lid mode again."))
        }
    }

    private var lockControls: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                AwakeBadge(symbol: "lock.display", compact: compact, warning: screen.policy != .immediate)
                if screen.policy == .immediate {
                    Text(screen.policyHint)
                        .font(compact ? .caption : .callout)
                        .foregroundStyle(Color.managerMuted)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Button(L10n.tr("检查锁屏设置", "Lock Screen settings")) { screen.openSettings() }
                        .font(compact ? .caption : .callout).buttonStyle(.link)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Button {
                    screen.sleepDisplays(lid: false)
                } label: {
                    Label(L10n.tr("立即锁屏并息屏", "Lock & sleep displays"), managerSymbol: "moon.fill")
                }
                .buttonStyle(ToolActionStyle(.secondary, compact: true))
                .fixedSize()
                .disabled(screen.working || session.pending || session.stopping || screen.policy != .immediate)
                .help(L10n.tr("立即关闭所有显示器。若要保持后台运行，请先开启保持唤醒。",
                              "Turn off all displays. Start Keep Awake first to keep tasks running."))
            }
            if !screen.error.isEmpty || screen.policy != .immediate {
                Text(screen.policy != .immediate ? screen.policyHint : screen.error)
                    .font(.caption).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, compact ? 0 : 38)
            }
        }
    }

    private func checkHelper() {
        guard !busy, !confirmRestore, !confirmUninstall, !screen.working else { return }
        if !session.running { session.check() }
        Task { await screen.checkPolicy() }
    }

    @ViewBuilder private var action: some View {
        if busy {
            TaskSpinner(size: 15).accessibilityLabel(title)
        } else if session.externalSleepBlock && !session.running && !session.needsRecovery {
            Button(L10n.tr("重新检查", "Check again")) { checkHelper() }
                .buttonStyle(ToolActionStyle(.secondary, compact: true))
        } else if compact && !session.running && (!session.ready || session.needsRecovery) {
            Button(L10n.tr("去设置", "Set up")) {
                awake.closePopover()
                ManagerStatus.shared.open(.awake)
            }.buttonStyle(ToolActionStyle(.secondary, compact: true))
        } else if session.needsRecovery {
            Button(L10n.tr("恢复睡眠", "Restore sleep")) { confirmRestore = true }
                .buttonStyle(ToolActionStyle(.secondary, compact: true))
        } else if session.ready || session.running {
            Toggle(title, isOn: Binding(get: { session.running }, set: { on in
                guard !busy, on != session.running else { return }
                if on { session.start() } else { session.stop() }
            }))
            .labelsHidden().toggleStyle(.switch).controlSize(.small)
            .accessibilityLabel(title)
            .disabled(!session.running && (!awake.connected || screen.working || screen.policy != .immediate || (SleepPolicy.shared.enabled && !SleepPolicy.shared.supported)))
        } else if session.installed {
            Button(L10n.tr("重新检查", "Check again")) { checkHelper() }
                .buttonStyle(ToolActionStyle(.secondary, compact: true))
        } else {
            Button(L10n.tr("安装电源助手", "Install power helper")) { session.install() }
                .buttonStyle(ToolActionStyle(.primary, compact: true))
        }
    }

    private var helperActions: some View {
        HStack(spacing: 12) {
            if session.ready {
                Label(L10n.tr("电源助手已就绪", "Power helper ready"), managerSymbol: "checkmark.circle.fill")
                    .foregroundStyle(.secondary).symbolRenderingMode(.multicolor)
            } else if !busy {
                Button(L10n.tr("登录项与扩展", "Login Items & Extensions")) { SMAppService.openSystemSettingsLoginItems() }
                Button(L10n.tr("修复安装", "Repair installation")) { session.install() }
            }
            Spacer(minLength: 0)
            Button(L10n.tr("卸载助手", "Uninstall helper")) { confirmUninstall = true }
        }
        .font(.caption).buttonStyle(.link)
        .disabled(busy || session.running)
        .padding(.top, 3)
    }
}
