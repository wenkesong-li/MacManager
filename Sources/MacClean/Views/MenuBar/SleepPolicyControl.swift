import MacCleanKit
import SwiftUI

struct SleepPolicyControl: View {
    let compact: Bool
    private let policy = SleepPolicy.shared
    private let session = LidSession.shared
    private var title: String { L10n.tr("睡眠设置保护", "Sleep protection") }
    private var checking: Bool { policy.checking || session.checking }
    private var busy: Bool { session.running || session.pending || session.stopping || policy.correcting }
    private var canEnable: Bool {
        !checking && session.installed && session.ready && !session.needsRecovery && policy.supported
    }
    private var needsUpdate: Bool {
        !checking && !busy && session.installed && session.ready && !session.needsRecovery && !policy.supported
    }

    private var summary: String {
        L10n.tr("仅保护系统的「禁用睡眠」设置。合盖后台运行期间保持唤醒，其他时间允许系统睡眠。检测到外部更改会自动恢复并弹窗提醒。",
                "Protects only the system sleep override. Sleep is disabled during a closed-lid session and allowed otherwise. Mac Manager restores the setting and alerts you when it detects a change.")
    }

    private var notice: String? {
        if session.running { return L10n.tr("结束合盖后台运行后可调整保护。", "End closed-lid mode to change protection.") }
        if checking || busy { return nil }
        if session.needsRecovery { return L10n.tr("请先恢复上次的睡眠设置。", "Restore the previous sleep settings first.") }
        if !session.installed { return L10n.tr("请先在上方安装电源助手。", "Install the power helper above first.") }
        if !session.ready { return L10n.tr("请先检查电源助手连接。", "Check the power helper connection first.") }
        if needsUpdate { return L10n.tr("保护功能需要新版电源助手，更新需管理员批准。", "Update the helper to use protection. Administrator approval is required.") }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                AwakeBadge(symbol: policy.enabled && canEnable && !policy.failed ? "checkmark.shield.fill" : "shield",
                           compact: compact, warning: policy.failed)
                Text(title).font(compact ? .callout.weight(.semibold) : .headline)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 2)
                if checking || policy.correcting {
                    TaskSpinner(size: 15).accessibilityLabel(title)
                }
                Toggle(title, isOn: Binding(get: { policy.enabled }, set: { value in
                    guard !busy, value != policy.enabled, !value || canEnable else { return }
                    policy.setEnabled(value)
                }))
                .labelsHidden().toggleStyle(.switch).controlSize(.small)
                .disabled(busy || checking || (!policy.enabled && !canEnable))
                .accessibilityLabel(title)
                .help(notice ?? summary)
            }
            .frame(minHeight: 26)

            if !compact || notice != nil || (policy.failed && !policy.lastEvent.isEmpty) {
                VStack(alignment: .leading, spacing: 5) {
                    if !compact { Text(summary).foregroundStyle(Color.managerMuted) }
                    if let notice {
                        Text(notice).foregroundStyle(Color.managerMuted)
                    }
                    if needsUpdate {
                        Button(L10n.tr("更新电源助手", "Update power helper")) {
                            guard needsUpdate else { return }
                            if compact { KeepAwake.shared.closePopover() }
                            session.install()
                        }
                        .buttonStyle(ToolActionStyle(.secondary, compact: true))
                    }
                    if !policy.lastEvent.isEmpty && (!compact || policy.failed) {
                        Label(policy.lastEvent, managerSymbol: policy.failed ? "exclamationmark.triangle" : "clock")
                            .font(.caption).foregroundStyle(policy.failed ? Color.orange : .managerMuted)
                            .padding(7).frame(maxWidth: .infinity, alignment: .leading)
                            .background((policy.failed ? Color.orange : .managerMuted).opacity(0.10),
                                        in: RoundedRectangle(cornerRadius: 8))
                    }
                }
                .font(compact ? .caption : .callout)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, compact ? 0 : 38)
            }
        }
    }
}
