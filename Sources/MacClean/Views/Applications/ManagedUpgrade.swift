import SwiftUI
import MacCleanKit

/// Keep an upgrade alive across navigation and share the same lock and feedback
/// across the application and runtime inventories.
@MainActor @Observable
final class ManagedUpgradeCenter {
    static let shared = ManagedUpgradeCenter()
    private(set) var current: String?
    private(set) var revision = 0
    private(set) var failed = false
    var feedback: String?
    var busy: Bool { current != nil }

    func start(_ item: HomebrewUpgrade) {
        guard !busy else { return }
        let activity = AppOperationActivity.shared
        guard !activity.isBusy, !activity.isPreparingUpdate else {
            failed = true
            feedback = L10n.tr("请等待其他操作结束，再开始升级。", "Complete other tasks before upgrading.")
            return
        }
        current = item.token
        feedback = nil
        Task {
            defer { current = nil; revision &+= 1 }
            do {
                let ticket = try await activity.begin()
                defer { activity.end(ticket) }
                switch try await item.run() {
                case .updated(let version):
                    feedback = L10n.format("\(item.token) 已更新至 \(version)", "Updated \(item.token) to \(version)")
                case .unchanged(let version):
                    feedback = L10n.format("\(item.token) 版本未变，仍为 \(version)。", "\(item.token) is unchanged at \(version).")
                }
                failed = false
            } catch {
                failed = true
                feedback = "\(item.token) · \(error.localizedDescription)"
            }
        }
    }
}

struct ManagedUpgradeStatus: View {
    @State private var center = ManagedUpgradeCenter.shared

    var body: some View {
        if let token = center.current {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text(L10n.format("正在通过 Homebrew 升级 \(token)，请勿退出应用。", "Upgrading \(token) with Homebrew. Keep the app open."))
                Spacer()
            }.padding(10).toolSurface()
        } else if let message = center.feedback {
            HStack(spacing: 9) {
                ManagerSymbol(center.failed ? "exclamationmark.circle" : "checkmark.circle.fill")
                    .foregroundStyle(center.failed ? Color.orange : Color.green)
                Text(message).lineLimit(3).help(message).textSelection(.enabled)
                Spacer()
                Button { center.feedback = nil } label: { ManagerSymbol("xmark.circle.fill") }
                    .buttonStyle(ToolIconStyle(compact: true))
                    .help(L10n.tr("关闭提示", "Dismiss")).accessibilityLabel(L10n.tr("关闭提示", "Dismiss"))
            }.font(.callout).padding(10).toolSurface()
        }
    }
}

struct ManagedUpgradeButton: View {
    let item: HomebrewUpgrade
    let name: String
    let version: String
    var available: String?
    @State private var center = ManagedUpgradeCenter.shared
    @State private var confirming = false

    var body: some View {
        Button(L10n.tr("应用内升级…", "Upgrade…")) { confirming = true }
            .buttonStyle(ToolActionStyle(.primary, compact: true))
            .fixedSize().disabled(center.busy)
            .help(item.command)
            .alert(L10n.format("通过 Homebrew 升级 \(name)？", "Upgrade \(name) with Homebrew?"), isPresented: $confirming) {
                Button(L10n.tr("取消", "Cancel"), role: .cancel) {}
                Button(L10n.tr("确认升级", "Upgrade")) { center.start(item) }
            } message: {
                let target = available.map { " → " + $0 } ?? L10n.tr(" → 当前可用版本", " → latest available")
                Text(verbatim: version + target + "\n\n" + item.command + "\n\n" +
                     L10n.tr("请先结束相关进程和构建。Homebrew 也可能更新依赖项。完成后将重新读取本机版本。",
                             "Stop related processes and builds first. Homebrew may also update dependencies. The installed version will be checked afterwards."))
            }
    }
}
