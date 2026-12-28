import AppKit
import IOKit
import IOKit.pwr_mgt
import MacCleanKit
import Observation

/// Active only for an explicitly requested lid session. General interest also
/// fires when sleep policy changes, so read the actual switch on every edge.
@MainActor
final class LidSwitch {
    private var port: IONotificationPortRef?
    private var token: io_object_t = 0

    func observe() -> Bool {
        invalidate()
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard root != 0 else { return false }
        defer { IOObjectRelease(root) }
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return false }
        self.port = port
        IONotificationPortSetDispatchQueue(port, .main)
        let result = IOServiceAddInterestNotification(port, root, kIOGeneralInterest, { _, _, _, _ in
            Task { @MainActor in LidSession.shared.sampleLid() }
        }, nil, &token)
        guard result == kIOReturnSuccess else {
            invalidate()
            return false
        }
        return true
    }

    func invalidate() {
        if token != 0 { IOObjectRelease(token); token = 0 }
        if let port { IONotificationPortDestroy(port); self.port = nil }
    }
}

/// Explicit display sleep uses the user's existing macOS password policy.
/// Never change that policy, synthesize a keystroke or ask for a password.
@MainActor @Observable
final class LidScreen: NSObject {
    static let shared = LidScreen()
    enum Policy { case unknown, delayed, immediate }
    private(set) var policy = Policy.unknown
    private(set) var working = false
    private(set) var error = ""
    @ObservationIgnored private var request: Task<Void, Never>?
    @ObservationIgnored private var fromLid = false
    @ObservationIgnored private var sleeping = false
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var lastWakeRetry: ContinuousClock.Instant?
    @ObservationIgnored private var sawSleep = false

    private override init() {
        super.init()
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(didSleep), name: NSWorkspace.screensDidSleepNotification, object: nil)
        center.addObserver(self, selector: #selector(didWake), name: NSWorkspace.screensDidWakeNotification, object: nil)
    }

    @objc private func didSleep() {
        sleeping = true
        sawSleep = true
    }

    @objc private func didWake() {
        sleeping = false
        guard fromLid else {
            KeepAwake.shared.allowScreenOffTemporarily(false)
            return
        }
        Task {
            try? await Task.sleep(for: .milliseconds(450))
            guard fromLid, !sleeping, canProceed(lid: true) else { return }
            if let lastWakeRetry, lastWakeRetry.duration(to: .now) < .seconds(8) {
                fail(L10n.tr("合盖后屏幕被反复唤醒。", "A display repeatedly woke while the lid was closed."), lid: true)
                return
            }
            lastWakeRetry = .now
            sleepDisplays(lid: true)
        }
    }

    func openSettings() {
        KeepAwake.shared.closePopover()
        if let url = URL(string: "x-apple.systempreferences:com.apple.Lock-Screen-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    @discardableResult
    func checkPolicy() async -> Bool {
        generation += 1
        let id = generation
        let result = await BoundedProcess.run("/usr/sbin/sysadminctl", ["-screenLock", "status"], timeout: .seconds(2))
        guard !Task.isCancelled else { return false }
        let current: Policy
        if case let .exited(0, out, err) = result {
            let text = String(decoding: out + err, as: UTF8.self).lowercased()
            if text.contains("screenlock delay is immediate") || text.contains("screenlock delay is 0 seconds") {
                current = .immediate
            } else {
                current = text.contains("screenlock delay") ? .delayed : .unknown
            }
        } else { current = .unknown }
        if id == generation { policy = current }
        return current == .immediate
    }

    var policyHint: String {
        switch policy {
        case .immediate: L10n.tr("息屏立即锁定", "Lock immediately on display sleep")
        case .delayed: L10n.tr("请把「显示器关闭后需要密码」设为「立即」。", "Set Require password after display sleep to Immediately.")
        case .unknown: L10n.tr("未确认锁屏延迟，请检查系统锁屏设置。", "Could not verify the password delay. Check Lock Screen settings.")
        }
    }

    private var locked: Bool {
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        return session?["CGSSessionScreenIsLocked"] as? Bool == true
    }

    private var displaysAsleep: Bool {
        var ids = [CGDirectDisplayID](repeating: 0, count: 32)
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(UInt32(ids.count), &ids, &count) == .success,
              count > 0, count < ids.count else { return false }
        return ids.prefix(Int(count)).allSatisfy { CGDisplayIsAsleep($0) != 0 }
    }

    private func canProceed(lid: Bool) -> Bool {
        guard !Task.isCancelled else { return false }
        return !lid || (LidSession.shared.running && !LidSession.shared.stopping &&
                        LidSession.closed == true && KeepAwake.shared.connected)
    }

    func sleepDisplays(lid: Bool) {
        if lid { request?.cancel() }
        else if working { return }
        sawSleep = false
        fromLid = lid
        working = true
        error = ""
        request = Task {
            defer {
                if !Task.isCancelled { working = false; request = nil }
            }
            let immediate = await checkPolicy()
            guard canProceed(lid: lid) else { return }
            guard immediate else { fail(policyHint, lid: lid); return }
            let awake = KeepAwake.shared
            awake.closePopover()
            awake.allowScreenOffTemporarily(true)
            guard canProceed(lid: lid) else { return }
            // This is a one-shot display request, not a system sleep or a
            // persistent change to either power profile.
            let result = await BoundedProcess.run("/usr/bin/pmset", ["displaysleepnow"], timeout: .seconds(3))
            guard canProceed(lid: lid) else { return }
            if result.succeeded {
                for _ in 0..<20 {
                    guard canProceed(lid: lid) else { return }
                    if locked && (sleeping || displaysAsleep) { return }
                    if !lid && sawSleep && !sleeping { return }
                    do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
                }
            }
            guard canProceed(lid: lid) else { return }
            fail(L10n.tr("未能确认锁屏和息屏，请检查系统锁屏设置。", "Could not confirm lock and display sleep. Check Lock Screen settings."), lid: lid)
        }
    }

    private func fail(_ reason: String, lid: Bool) {
        error = reason
        if lid {
            LidSession.shared.stopForSafety()
        } else {
            KeepAwake.shared.allowScreenOffTemporarily(false)
        }
    }

    func releaseLid() {
        guard fromLid else { return }
        request?.cancel()
        request = nil
        working = false
        fromLid = false
        lastWakeRetry = nil
        KeepAwake.shared.allowScreenOffTemporarily(false)
    }
}
