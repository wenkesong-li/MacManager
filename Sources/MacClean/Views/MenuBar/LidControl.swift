import ServiceManagement
import SwiftUI
import MacCleanKit

struct LidControl: View {
    let compact: Bool
    private let session = LidSession.shared
    private let awake = KeepAwake.shared
    @State private var confirmRestore = false
    @State private var confirmUninstall = false

    private var busy: Bool { session.pending || session.stopping || session.checking }
    private var title: String { L10n.tr("合盖时保持唤醒", "Keep awake with lid closed") }

    private var detail: String {
        if session.checking { return L10n.tr("正在连接电源助手…", "Connecting to the power helper…") }
        if !session.message.isEmpty { return session.message }
        if session.running {
            let end = min(awake.end ?? .distantFuture, session.until ?? .distantFuture)
            let time = end.formatted(date: .omitted, time: .shortened)
            return L10n.tr("最晚 \(time) 恢复睡眠，拔电或退出即结束。", "Sleep resumes by \(time), on unplug or on quit.")
        }
        if !session.installed {
            return compact ? L10n.tr("首次使用需安装电源助手。", "Set up the power helper first.")
                : L10n.tr("首次安装需管理员批准，之后可直接开关合盖唤醒。普通唤醒无需安装。",
                          "Approve the helper once to toggle lid mode without repeated prompts. Basic Keep Awake works without it.")
        }
        if !session.ready {
            return compact ? L10n.tr("无法连接电源助手。", "Power helper unavailable.")
                : L10n.tr("请在「登录项与扩展」中允许 Mac Manager 在后台运行，然后重新检查。如果仍无法连接，请修复安装。",
                          "Allow Mac Manager to run in the background in Login Items & Extensions and check again. If needed, repair the installation.")
        }
        if !awake.connected { return L10n.tr("请先连接电源。", "Connect AC power first.") }
        if !awake.active { return L10n.tr("请先开启保持唤醒。", "Start Keep Awake first.") }
        return L10n.tr("暂时禁用系统睡眠，最长 8 小时，拔电或停止唤醒时恢复。",
                       "Disables system sleep for up to 8 hours. Unplug or stop Keep Awake to restore it.")
    }

    var body: some View {
        if LidSession.hasLid || session.needsRecovery {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 9) {
                    Image(systemName: "laptopcomputer")
                        .frame(width: compact ? 26 : 20).foregroundStyle(session.running ? Color.orange : .secondary)
                    Text(title).fontWeight(compact ? .regular : .medium)
                    Spacer(minLength: 2)
                    action
                }.frame(minHeight: 30)
                VStack(alignment: .leading, spacing: 5) {
                    Text(detail)
                        .foregroundStyle(session.needsRecovery ? Color.orange : .secondary)
                    if session.running || (session.ready && awake.connected && awake.active && !busy) {
                        Text(L10n.tr("合盖前请锁屏，保持通风，切勿放入包内。", "Lock first. Ensure ventilation and keep the Mac out of bags."))
                            .foregroundStyle(.secondary)
                    }
                    if !compact && session.installed && !session.needsRecovery {
                        helperActions
                    }
                }
                .font(compact ? .caption : .callout)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, compact ? 35 : 29)
            }
            .onAppear { checkHelper() }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                checkHelper()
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
    }

    private func checkHelper() {
        guard !busy, !session.running, !confirmRestore, !confirmUninstall else { return }
        session.check()
    }

    @ViewBuilder private var action: some View {
        if busy {
            ProgressView().controlSize(.small)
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
            .disabled(!session.running && (!awake.connected || !awake.active))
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
                Label(L10n.tr("电源助手已就绪", "Power helper ready"), systemImage: "checkmark.circle.fill")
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
