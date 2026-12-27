import Foundation
import IOKit
import LidBridge
import MacCleanKit

@MainActor @Observable
final class LidSession {
    static let shared = LidSession()
    private(set) var running = false
    private(set) var pending = false
    private(set) var stopping = false
    private(set) var checking = false
    private(set) var ready = false
    private(set) var installed = LidHelperInstaller.installed
    private(set) var message = ""
    private(set) var until: Date?
    private var legacyID: UUID?
    var needsRecovery: Bool { legacyID != nil }
    private var busy: Bool { pending || checking || running || stopping }
    @ObservationIgnored private var monitor: Task<Void, Never>?

    private static func property(_ key: String) -> Bool? {
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard root != 0 else { return nil }
        defer { IOObjectRelease(root) }
        return IORegistryEntryCreateCFProperty(root, key as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? Bool
    }
    static var hasLid: Bool { property("AppleClamshellState") != nil }
    private static var disabled: Bool? { property("SleepDisabled") }

    private init() { checkLegacy() }

    func check() {
        guard !busy else { return }
        checkLegacy()
        installed = LidHelperInstaller.installed
        guard !needsRecovery else { return }
        ready = false
        message = ""
        guard installed else { return }
        checking = true
        Task {
            defer { checking = false }
            guard let connection = LidConnection() else { return }
            let result = await connection.request(.status)
            connection.close()
            ready = result == .ready
            if result == .restoring || result == .busy { message = explanation(result) }
        }
    }

    func install() { configure(remove: false) }
    func uninstall() { configure(remove: true) }

    private func configure(remove: Bool) {
        guard !busy, !needsRecovery, !remove || installed else { return }
        guard let command = try? LidHelperInstaller.command(remove: remove) else {
            message = L10n.tr("请从「应用程序」打开已签名的 Mac Manager 正式版。", "Open the signed Mac Manager build in Applications.")
            return
        }
        pending = true
        message = L10n.tr("等待管理员批准…", "Waiting for administrator approval…")
        Task {
            let result = await AppleScriptPrivilegedRunner().run(commandLine: command)
            pending = false
            installed = LidHelperInstaller.installed
            if result.success {
                check()
            } else if MaintenanceShell.isAuthorizationCancelled(result.error ?? "", errorNumber: result.errorNumber) {
                message = L10n.tr("已取消授权。", "Authorization cancelled.")
            } else {
                ready = false
                let code = result.errorNumber.map { " (\($0))" } ?? ""
                message = L10n.tr("操作未完成，请检查后台运行权限及助手状态。", "Check background permissions and the power helper.") + code
            }
        }
    }

    private func explanation(_ result: LidAnswer) -> String {
        switch result {
        case .unsafe: L10n.tr("请检查外接电源和设备温度。", "Check AC power and device temperature.")
        case .busy: L10n.tr("已有其他任务禁用睡眠，未接管设置。", "Another session controls sleep. Settings left unchanged.")
        case .restoring: L10n.tr("睡眠尚未恢复，助手正在重试，请重新检查。", "The helper is retrying sleep restoration. Check again.")
        case .disconnected: L10n.tr("电源助手连接中断，请重新检查。", "Connection lost. Check the power helper again.")
        case .ready: L10n.tr("本次合盖唤醒已结束。", "Lid session ended.")
        default: L10n.tr("合盖唤醒未启动，请检查电源和睡眠设置。", "Check your power and sleep settings.")
        }
    }

    func start() {
        guard !busy, !needsRecovery, ready else { return }
        let awake = KeepAwake.shared
        awake.refreshPower()
        guard Self.hasLid, awake.connected, awake.active else {
            message = L10n.tr("请接入电源并先开启保持唤醒。", "Connect AC power and start Keep Awake first.")
            return
        }
        guard let connection = LidConnection() else { ready = false; return }
        pending = true
        message = L10n.tr("正在开启合盖唤醒…", "Starting lid mode…")
        until = .now.addingTimeInterval(Double(LidBridge.limit))
        monitor = Task {
            defer {
                connection.close()
                running = false
                pending = false
                stopping = false
                until = nil
                monitor = nil
            }
            guard !Task.isCancelled else { message = ""; return }
            var state = await connection.request(.start)
            if state == .running {
                pending = false
                running = true
                message = ""
                while !Task.isCancelled, awake.active, awake.connected,
                      (until ?? .distantPast) > .now, Self.disabled == true,
                      ProcessInfo.processInfo.thermalState != .critical {
                    do { try await Task.sleep(for: .seconds(6)) } catch { break }
                    guard !Task.isCancelled else { break }
                    state = await connection.request(.renew)
                    if state != .running { break }
                }
                stopping = true
                if state == .running { state = await connection.request(.stop) }
            }
            ready = state != .disconnected && state != .restoring
            if running && Self.disabled != false {
                ready = false
                message = L10n.tr("未确认睡眠已恢复，请重新检查助手状态。", "Sleep restoration unconfirmed. Check the helper again.")
            } else {
                message = explanation(state)
            }
        }
    }

    func stop() {
        guard let monitor, !stopping else { return }
        stopping = true
        message = L10n.tr("正在恢复睡眠设置…", "Restoring sleep settings…")
        monitor.cancel()
    }

    // Only 1.38.7 wrote this UUID. Never recover unmarked or third-party changes.
    private static let recoveryKey = "awake.lidSession"
    private static let lock = "/private/var/db/com.wenkesongli.MacManager.lid"

    private func checkLegacy() {
        let defaults = UserDefaults.standard
        guard let saved = defaults.string(forKey: Self.recoveryKey), let id = UUID(uuidString: saved) else { return }
        if FileManager.default.fileExists(atPath: Self.lock + "/" + id.uuidString) {
            legacyID = id
            message = L10n.tr("旧版合盖任务未正常结束，请检查并恢复睡眠。", "Check and restore sleep from the previous version.")
        } else {
            legacyID = nil
            defaults.removeObject(forKey: Self.recoveryKey)
        }
    }

    func restoreSleep() {
        guard !busy, let id = legacyID else { return }
        let script = #"""
        set -eu
        lock=\#(Self.lock)
        marker="$lock/\#(id.uuidString)"
        [ -d "$marker" ] && [ ! -L "$lock" ] && [ ! -L "$marker" ] || exit 1
        [ ! -e "/private/tmp/mm-lid-\#(id.uuidString)" ] || exit 1
        /usr/bin/pmset -a disablesleep 0
        /usr/bin/pmset -g | /usr/bin/grep -Eq '^[[:space:]]*SleepDisabled[[:space:]]+0$'
        /bin/rmdir "$marker" "$lock"
        """#
        let command = MaintenanceShell.commandLine("/usr/bin/env", ["-i", "PATH=/usr/bin:/bin", "LC_ALL=C",
                                                                      "/bin/bash", "--noprofile", "--norc", "-p", "-c", script])
        pending = true
        Task {
            _ = await AppleScriptPrivilegedRunner().run(commandLine: command)
            pending = false
            check()
        }
    }
}
