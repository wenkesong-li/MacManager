import AppKit
import MacCleanKit

/// Home and both status items share one confirmation in the main process.
@MainActor
final class QuickEmptyTrash {
    static let shared = QuickEmptyTrash()
    private let trash = LocalTrashStatus.shared

    func request(_ state: AppState) {
        guard !trash.busy, NSApp.modalWindow == nil else { return }
        let activity = AppOperationActivity.shared
        guard !activity.isBusy, !activity.isPreparingUpdate else {
            message(L10n.tr("请稍后再试", "Try again shortly"),
                    L10n.tr("请等待当前操作完成后再清空废纸篓。", "Wait for the current operation to finish before emptying Trash."))
            return
        }
        trash.busy = true
        Task {
            defer {
                trash.busy = false
                trash.refresh()
            }
            do {
                // Never use a possibly partial size estimate as a deletion list.
                let plan = try await Task.detached(priority: .userInitiated) {
                    try LocalTrashPlan.capture()
                }.value
                guard plan.count > 0 else {
                    message(L10n.tr("本机废纸篓已空", "Local Trash is empty"), "")
                    return
                }
                guard NSApp.modalWindow == nil, confirm(plan.count) else { return }
                guard !activity.isBusy, !activity.isPreparingUpdate else {
                    message(L10n.tr("未清空废纸篓", "Trash was not emptied"),
                            L10n.tr("有其他操作正在进行，请稍后再试。", "Another operation is in progress. Try again later."))
                    return
                }
                defer {
                    state.scanResultsStore.clear(.trashBins)
                    state.localTrashRevision &+= 1
                }
                let removed = try await CleanActions.emptyLocalTrash(plan, engine: state.cleaningEngine)
                if removed < plan.count {
                    message(L10n.tr("部分项目未清空", "Some items were not emptied"),
                            L10n.format("已清空 \(removed) 项，共 \(plan.count) 项。其余项目可能已变动、被锁定或没有访问权限，请在访达中查看。",
                                    "Emptied \(removed) of \(plan.count) items. Review changed, locked or inaccessible items in Finder."))
                }
            } catch {
                message(L10n.tr("无法完成清空", "Could not finish emptying Trash"), error.localizedDescription)
            }
        }
    }

    private func confirm(_ count: Int) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L10n.tr("清空本机废纸篓？", "Empty local Trash?")
        alert.informativeText = L10n.format(
            "将永久删除本机废纸篓中的 \(count) 项，无法恢复。外接磁盘的废纸篓不受影响。",
            "Permanently delete \(count) items from the Trash on this Mac? This cannot be undone. External drives are unaffected.")
        let cancel = alert.addButton(withTitle: L10n.tr("取消", "Cancel"))
        let empty = alert.addButton(withTitle: L10n.tr("清空废纸篓", "Empty Trash"))
        empty.hasDestructiveAction = true
        empty.keyEquivalent = ""
        cancel.keyEquivalent = "\r"
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertSecondButtonReturn
    }

    private func message(_ title: String, _ body: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = body
        alert.addButton(withTitle: L10n.tr("好", "OK"))
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}
