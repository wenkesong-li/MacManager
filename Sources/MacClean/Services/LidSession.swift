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
    private(set) var externalSleepBlock = false
    private(set) var lidDown = false
    private var safetyStop = false
    private let watcher = LidSwitch()
    private var legacyID: UUID?
    var needsRecovery: Bool { legacyID != nil }
    var busy: Bool { pending || checking || running || stopping }
    @ObservationIgnored private var monitor: Task<Void, Never>?

    private static func property(_ key: String) -> Bool? {
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard root != 0 else { return nil }
        defer { IOObjectRelease(root) }
        return IORegistryEntryCreateCFProperty(root, key as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? Bool
    }
    static var closed: Bool? { property("AppleClamshellState") }
    static var hasLid: Bool { closed != nil }
    private static var disabled: Bool? { property("SleepDisabled") }

    private init() { checkLegacy() }

    func refreshSystemState() {
        guard !running, !pending, !stopping else { return }
        externalSleepBlock = Self.disabled == true
    }

    func check() {
        guard !busy else { return }
        checkLegacy()
        Task { await SleepPolicy.shared.probe() }
        refreshSystemState()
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
        guard !busy, !needsRecovery, !SleepPolicy.shared.correcting, !remove || installed else { return }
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
                if remove { SleepPolicy.shared.setEnabled(false) }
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
        case .conflict: L10n.tr("睡眠设置发生冲突，本次合盖后台运行已结束。", "A sleep conflict ended closed-lid mode.")
        case .ready: L10n.tr("本次合盖唤醒已结束。", "Lid session ended.")
        default: L10n.tr("合盖唤醒未启动，请检查电源和睡眠设置。", "Check your power and sleep settings.")
        }
    }

    func start() {
        let protection = SleepPolicy.shared
        guard !busy, !needsRecovery, ready, !LidScreen.shared.working, !protection.correcting else { return }
        let protected = protection.enabled
        if protected && !protection.supported {
            message = L10n.tr("请先更新电源助手。", "Update the power helper first.")
            return
        }
        let awake = KeepAwake.shared
        awake.refreshPower()
        guard Self.closed == false, awake.connected else {
            message = L10n.tr("请开盖并接入电源。", "Open the lid and connect AC power.")
            return
        }
        refreshSystemState()
        guard !externalSleepBlock else { return }
        pending = true
        safetyStop = false
        message = L10n.tr("正在检查锁屏和电源…", "Checking lock and power settings…")
        monitor = Task {
            var startedForLid: Date?
            defer {
                watcher.invalidate()
                LidScreen.shared.releaseLid()
                lidDown = false
                running = false
                pending = false
                stopping = false
                until = nil
                monitor = nil
                if let startedForLid, awake.started == startedForLid { awake.stop() }
                refreshSystemState()
            }
            guard await LidScreen.shared.checkPolicy() else {
                message = Task.isCancelled ? "" : LidScreen.shared.policyHint
                return
            }
            guard !Task.isCancelled, awake.connected, Self.closed == false, watcher.observe() else {
                message = L10n.tr("合盖监听未就绪，未禁用系统睡眠。", "Lid monitoring unavailable. Sleep settings unchanged.")
                return
            }
            guard let connection = LidConnection() else {
                ready = false
                message = explanation(.disconnected)
                return
            }
            defer { connection.close() }
            until = .now.addingTimeInterval(Double(LidBridge.limit))
            var state = await connection.request(protected ? .startProtected : .start)
            if state == .running {
                let activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep,
                                                                    reason: "Monitor closed-lid power and screen lock")
                defer { ProcessInfo.processInfo.endActivity(activity) }
                if !awake.active && !Task.isCancelled && awake.connected {
                    awake.begin(awake.minutes)
                    startedForLid = awake.started
                }
                running = true
                pending = false
                message = ""
                // Listen for the switch immediately, even when the user
                // closed the lid before the helper finished starting.
                var nextRenewal = ContinuousClock.now.advanced(by: .seconds(6))
                while !Task.isCancelled, awake.active, awake.connected,
                      (until ?? .distantPast) > .now,
                      ProcessInfo.processInfo.thermalState != .critical {
                    sampleLid()
                    if Task.isCancelled { break }
                    if ContinuousClock.now >= nextRenewal || Self.disabled != true {
                        state = await connection.request(.renew)
                        if state == .renewedAfterCorrection {
                            protection.report(L10n.tr("系统睡眠设置被改写，已恢复本次合盖后台运行。",
                                                      "The sleep setting changed. Closed-lid mode was restored."), failed: false)
                            state = .running
                        } else if state == .conflict && protected {
                            protection.report(L10n.tr("检测到持续冲突，已结束合盖后台运行并恢复系统睡眠。",
                                                      "A repeated conflict ended closed-lid mode. Normal sleep was restored."), failed: true)
                        }
                        if state != .running { break }
                        nextRenewal = .now.advanced(by: .seconds(6))
                    }
                    // A missed IOKit notification cannot leave the lid unchecked.
                    do { try await Task.sleep(for: .seconds(1)) } catch { break }
                }
                stopping = true
                if state == .running { state = await connection.request(.stop) }
            }
            ready = state != .disconnected && state != .restoring
            if running && Self.disabled != false {
                ready = false
                message = L10n.tr("未确认睡眠已恢复，请重新检查助手状态。", "Sleep restoration unconfirmed. Check the helper again.")
            } else if safetyStop {
                message = L10n.tr("安全检查未通过，已结束合盖后台运行。", "Safety check failed. Closed-lid mode ended.")
            } else {
                message = explanation(state)
            }
        }
    }

    func sampleLid() {
        guard running, !stopping else { return }
        guard let closed = Self.closed else { stopForSafety(); return }
        guard closed != lidDown else { return }
        lidDown = closed
        if closed {
            LidScreen.shared.sleepDisplays(lid: true)
        } else {
            LidScreen.shared.releaseLid()
        }
    }

    func stopForSafety() {
        safetyStop = true
        stop()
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
