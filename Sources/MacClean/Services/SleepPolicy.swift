import AppKit
import LidBridge
import MacCleanKit
import Observation

/// Protect only the machine-wide SleepDisabled flag. The app never attempts
/// to revoke other apps' power assertions or change the user's lock policy.
@MainActor @Observable
final class SleepPolicy {
    static let shared = SleepPolicy()
    static let key = "awake.protectSleep"
    private(set) var enabled = UserDefaults.standard.bool(forKey: key)
    private(set) var supported = false
    private(set) var checking = false
    private(set) var failed = false
    private(set) var lastEvent = ""
    private(set) var correcting = false
    @ObservationIgnored private var monitor: Task<Void, Never>?
    @ObservationIgnored private var nextCheck = ContinuousClock.now
    @ObservationIgnored private var nextAlert = ContinuousClock.now
    @ObservationIgnored private var previousFailure: Bool?

    private init() {}

    func start() {
        guard LidSession.hasLid else { return }
        Task { await probe() }
        schedule()
    }

    func probe() async {
        guard !checking else { return }
        checking = true
        defer { checking = false }
        guard LidHelperInstaller.installed, let connection = LidConnection() else {
            supported = false
            return
        }
        defer { connection.close() }
        supported = await connection.request(.protectionSupport) == .supported
    }

    func setEnabled(_ value: Bool) {
        guard !LidSession.shared.busy, !correcting, !checking, !value || supported else { return }
        enabled = value
        UserDefaults.standard.set(value, forKey: Self.key)
        lastEvent = ""
        failed = false
        nextCheck = .now
        nextAlert = .now
        schedule()
    }

    private func schedule() {
        monitor?.cancel()
        monitor = nil
        guard enabled else { return }
        monitor = Task {
            while !Task.isCancelled {
                await checkForChange()
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
            }
        }
    }

    private func checkForChange() async {
        let session = LidSession.shared
        guard enabled, !checking, !correcting, !session.busy, !session.needsRecovery else { return }
        session.refreshSystemState()
        guard session.externalSleepBlock, ContinuousClock.now >= nextCheck else { return }
        correcting = true
        defer { correcting = false }
        let result: LidAnswer
        if supported, let connection = LidConnection() {
            result = await connection.request(.allowSleep)
            connection.close()
        } else {
            result = .failed
        }
        guard !Task.isCancelled else { return }
        session.refreshSystemState()
        let restored = (result == .corrected || result == .ready) && !session.externalSleepBlock
        if result == .disconnected { supported = false }
        if !supported { await probe() }
        nextCheck = .now.advanced(by: .seconds(restored ? 3 : 15))
        if restored {
            report(L10n.tr("检测到系统睡眠被禁用，已恢复允许睡眠。", "System sleep was disabled. Normal sleep has been restored."), failed: false)
        } else {
            report(L10n.tr("检测到系统睡眠被禁用，未能恢复。请检查电源助手及其他防休眠工具。",
                           "Sleep is disabled. Could not restore it. Check the power helper and other wake tools."), failed: true)
        }
    }

    func report(_ detail: String, failed: Bool) {
        let time = Date.now.displayString(date: .omitted, time: .standard)
        self.failed = failed
        lastEvent = time + " · " + detail
        // Corrections do not wait for a response. Avoid interrupting a locked
        // desktop and combine repeated writes into one dismissible alert.
        guard ContinuousClock.now >= nextAlert || failed != previousFailure else { return }
        previousFailure = failed
        nextAlert = .now.advanced(by: .seconds(60))
        dismiss()
        let alert = NSAlert()
        alert.messageText = failed ? L10n.tr("睡眠设置冲突", "Sleep settings conflict")
                                   : L10n.tr("已恢复 Mac Manager 的睡眠设置", "Sleep settings restored")
        alert.informativeText = detail + "\n\n" + L10n.tr("修改来源未确认。可在「保持唤醒」查看保护状态。", "Source unknown. Review protection in Keep Awake.")
        alert.alertStyle = failed ? .warning : .informational
        let close = alert.addButton(withTitle: L10n.tr("知道了", "OK"))
        let show = alert.addButton(withTitle: L10n.tr("查看设置", "View settings"))
        close.target = self
        close.action = #selector(dismiss)
        show.target = self
        show.action = #selector(open)
        alert.layout()
        let window = alert.window
        window.isReleasedWhenClosed = false
        window.level = .floating
        window.center()
        window.orderFrontRegardless()
        currentAlert = alert
    }

    @ObservationIgnored private var currentAlert: NSAlert?
    @objc private func dismiss() {
        currentAlert?.window.orderOut(nil)
        currentAlert = nil
    }

    @objc private func open() {
        dismiss()
        ManagerStatus.shared.open(.awake)
    }
}
