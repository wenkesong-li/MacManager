import AppKit
import MacCleanKit

extension ProcessStatsCollector {
    /// Never issue a raw signal by PID. Bind both the confirmation and the
    /// final request to this exact process lifetime and application.
    @MainActor static func requestQuit(_ row: ProcessStats, force: Bool) -> String {
        guard let app = validatedQuitTarget(for: row) else {
            return L10n.tr("该进程已不再运行。", "That process is no longer running.")
        }
        let accepted = force ? app.forceTerminate() : app.terminate()
        return accepted ? L10n.tr("已发送退出请求", "Quit requested")
                        : L10n.tr("退出请求未被接受。", "Quit request was not accepted.")
    }
}
