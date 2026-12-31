import AppKit
import IOKit.pwr_mgt
import IOKit.ps
import MacCleanKit
import Observation
import SwiftUI
import UserNotifications

/// Persist preferences, never a live power assertion. Each automatic trigger
/// is independent and opt-in. A manual stop lasts until the next chosen event.
@MainActor @Observable
final class KeepAwake: NSObject {
    static let shared = KeepAwake()
    static let presets = [0, 15, 30, 45, 60, 120, 240, 480]
    private(set) var started: Date?
    private(set) var end: Date?
    private(set) var reason = ""
    private(set) var battery: Int?
    private(set) var connected = true
    private(set) var minutes = min(1440, max(0, UserDefaults.standard.object(forKey: "awake.minutes") as? Int ?? 60))
    private(set) var sessionMinutes: Int?
    var selectedMinutes: Int { sessionMinutes ?? minutes }
    var launchMinutes = UserDefaults.standard.object(forKey: "awake.launchMinutes") as? Int ?? 60 {
        didSet { UserDefaults.standard.set(launchMinutes, forKey: "awake.launchMinutes") }
    }
    var preferredCutoff: Int {
        cutoff > 0 ? cutoff : UserDefaults.standard.object(forKey: "awake.lastCutoff") as? Int ?? 20
    }
    var display = UserDefaults.standard.bool(forKey: "awake.display") {
        didSet {
            UserDefaults.standard.set(display, forKey: "awake.display")
            if active { acquire() }
        }
    }
    var plugOnly = UserDefaults.standard.bool(forKey: "awake.plugOnly") {
        didSet {
            UserDefaults.standard.set(plugOnly, forKey: "awake.plugOnly")
            refreshPower()
        }
    }
    var cutoff = UserDefaults.standard.object(forKey: "awake.cutoff") as? Int ?? 20 {
        didSet {
            if cutoff > 0 { UserDefaults.standard.set(cutoff, forKey: "awake.lastCutoff") }
            else if oldValue > 0 { UserDefaults.standard.set(oldValue, forKey: "awake.lastCutoff") }
            UserDefaults.standard.set(cutoff, forKey: "awake.cutoff")
            refreshPower()
        }
    }
    var showInMenuBar = UserDefaults.standard.bool(forKey: "awake.showInMenuBar") {
        didSet {
            UserDefaults.standard.set(showInMenuBar, forKey: "awake.showInMenuBar")
            updateIndicator()
        }
    }
    var colorIcon = UserDefaults.standard.bool(forKey: "awake.colorIcon") {
        didSet {
            UserDefaults.standard.set(colorIcon, forKey: "awake.colorIcon")
            updateIndicator()
        }
    }
    // The old single-click preference must not re-enable accidental toggles.
    var doubleClickToggle = UserDefaults.standard.object(forKey: "awake.doubleClickToggle") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(doubleClickToggle, forKey: "awake.doubleClickToggle")
            clicks.cancel()
            updateIndicator()
        }
    }
    var clickHint: String {
        doubleClickToggle
            ? L10n.tr("单击打开面板，双击切换唤醒，右键打开快捷菜单。",
                      "Click for the panel, double-click to toggle Keep Awake, right-click for quick actions.")
            : L10n.tr("单击打开面板，右键打开快捷菜单。", "Click for the panel, right-click for quick actions.")
    }
    var activateAtLaunch = UserDefaults.standard.bool(forKey: "awake.activateAtLaunch") {
        didSet { UserDefaults.standard.set(activateAtLaunch, forKey: "awake.activateAtLaunch") }
    }
    var activateOnWake = UserDefaults.standard.bool(forKey: "awake.activateOnWake") {
        didSet { UserDefaults.standard.set(activateOnWake, forKey: "awake.activateOnWake") }
    }
    var activateOnPower = UserDefaults.standard.bool(forKey: "awake.activateOnPower") {
        didSet { UserDefaults.standard.set(activateOnPower, forKey: "awake.activateOnPower") }
    }
    var stopOnUnplug = UserDefaults.standard.bool(forKey: "awake.stopOnUnplug") {
        didSet { UserDefaults.standard.set(stopOnUnplug, forKey: "awake.stopOnUnplug") }
    }
    private(set) var notifications = UserDefaults.standard.bool(forKey: "awake.notifications") {
        didSet { UserDefaults.standard.set(notifications, forKey: "awake.notifications") }
    }
    private(set) var notificationMessage = ""
    private(set) var notificationBusy = false

    @ObservationIgnored private var lease: IOPMAssertionID?
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var indicator: NSStatusItem?
    @ObservationIgnored private let clicks = StatusItemClicks()
    @ObservationIgnored private var popover: StatusPopoverPanel?
    @ObservationIgnored private var powerSource: CFRunLoopSource?
    @ObservationIgnored private var lastPower: Bool?
    @ObservationIgnored private var listening = false
    @ObservationIgnored private var exiting = false
    var active: Bool { started != nil }
    var toggleLabel: String {
        active ? L10n.tr("停止保持唤醒", "End keep awake") : L10n.tr("保持唤醒 ", "Keep awake ") + Self.label(minutes)
    }
    var statusLabel: String {
        guard active else { return L10n.tr("未启用", "Off") + " · " + Self.label(minutes) }
        guard let end else { return Self.label(0) }
        let time = end.displayString(date: .omitted, time: .shortened)
        return Calendar.current.isDateInToday(end)
            ? L10n.format("活动至 \(time)", "Active until \(time)")
            : L10n.tr("活动至 ", "Active until ") + end.displayString(date: .abbreviated, time: .shortened)
    }

    static func label(_ minutes: Int) -> String {
        if minutes == 0 { return L10n.tr("直到手动关闭", "Until stopped") }
        if minutes % 60 == 0 { return L10n.format("\(minutes/60) 小时", "\(minutes/60) hr") }
        return L10n.format("\(minutes) 分钟", "\(minutes) min")
    }

    private override init() {
        super.init()
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(woke),
            name: NSWorkspace.didWakeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(shutdown), name: NSApplication.willTerminateNotification, object: nil)
        if let changes = IOPSNotificationCreateRunLoopSource({ _ in
            Task { @MainActor in KeepAwake.shared.powerChanged() }
        }, nil)?.takeRetainedValue() {
            powerSource = changes
            CFRunLoopAddSource(CFRunLoopGetMain(), changes, .commonModes)
        }
        refreshPower()
    }

    func start() {
        guard !listening else { return }
        refreshPower()
        lastPower = connected
        listening = true
        SleepPolicy.shared.start()
        updateIndicator()
        if activateAtLaunch { autoStart(duration: launchMinutes) }
        else if activateOnPower && connected { autoStart() }
    }

    func refreshPower() {
        if let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() {
            let source = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String?
            if let source { connected = source == kIOPSACPowerValue }
            battery = nil
            let devices = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [Any] ?? []
            for item in devices {
                guard let entry = IOPSGetPowerSourceDescription(info, item as CFTypeRef)?.takeUnretainedValue() as? [String: Any],
                      entry[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                      let level = entry[kIOPSCurrentCapacityKey] as? Int,
                      let maxLevel = entry[kIOPSMaxCapacityKey] as? Int, maxLevel > 0 else { continue }
                battery = min(100, max(0, level * 100 / maxLevel))
                break
            }
        }
        if !connected { LidSession.shared.stop() }
        if active, let blocked { stop(blocked) }
    }

    private func powerChanged() {
        let previous = lastPower
        refreshPower()
        lastPower = connected
        // IOKit also notifies on battery percentage changes. Only an actual
        // power-source transition can trigger activation or unplugged stop.
        guard listening, !exiting, let previous, previous != connected else { return }
        if connected && activateOnPower { autoStart() }
        else if !connected && stopOnUnplug && active {
            stop(L10n.tr("电源已断开，保持唤醒已停止。", "Stopped after unplugging."))
        }
    }

    private var blocked: String? {
        if !connected && plugOnly { return L10n.tr("仅接电时可用，接通电源后可重新开启。", "Connect power to start this session.") }
        if !connected, let battery, cutoff > 0, battery <= cutoff {
            return L10n.tr("电量已到保护阈值，保持唤醒已关闭。", "Stopped at the low battery threshold.")
        }
        return nil
    }

    @objc private func woke() {
        if let end, end <= .now { stop(L10n.tr("定时已结束", "Timer finished")) }
        let unplugged = lastPower == true
        powerChanged()
        if activateOnWake && !(unplugged && !connected && stopOnUnplug) { autoStart() }
    }
    @objc private func shutdown() {
        exiting = true
        closePopover()
        stop()
    }

    func setMinutes(_ value: Int) {
        minutes = min(1440, max(0, value))
        UserDefaults.standard.set(minutes, forKey: "awake.minutes")
        updateIndicator()
    }

    func chooseDuration(_ value: Int) {
        setMinutes(value)
        if active { begin(minutes) }
    }

    func toggle() {
        if active { stop() } else { begin(minutes) }
    }

    private func autoStart(duration: Int? = nil) {
        guard listening, !exiting, !active else { return }
        begin(duration ?? minutes, automatic: true)
    }

    func begin(_ limit: Int) { begin(limit, automatic: false) }

    private func begin(_ limit: Int, automatic: Bool) {
        guard !exiting else { return }
        refreshPower()
        if let blocked {
            reason = blocked
            if !automatic && popover == nil { ManagerStatus.shared.open(.awake) }
            return
        }
        let wasActive = active
        reason = ""
        sessionMinutes = limit
        started = Date()
        end = limit <= 0 ? nil : Date.now.addingTimeInterval(Double(min(1440, limit)) * 60)
        acquire()
        if active && !wasActive { notify(statusLabel) }
        if !active && !automatic && popover == nil { ManagerStatus.shared.open(.awake) }
    }

    func extend() {
        guard let end, active else { return }
        self.end = end.addingTimeInterval(15 * 60)
        acquire()
    }

    @ObservationIgnored private var screenOffRequested = false

    /// Suspend only the display assertion. Keep the original deadline and
    /// the user's open-lid display preference, including across a quick wake.
    func allowScreenOffTemporarily(_ enabled: Bool) {
        guard screenOffRequested != enabled else { return }
        screenOffRequested = enabled
        if active && display { acquire() }
    }

    private func acquire() {
        if let end, end <= .now { stop(); return }
        var next: IOPMAssertionID = 0
        let kind = display && !screenOffRequested ? kIOPMAssertionTypePreventUserIdleDisplaySleep : kIOPMAssertionTypePreventUserIdleSystemSleep
        let result = IOPMAssertionCreateWithName(kind as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                                 "Mac Manager - Keep Awake" as CFString, &next)
        guard result == kIOReturnSuccess else {
            stop(L10n.tr("系统未能开启保持唤醒。", "Failed to prevent idle sleep."))
            return
        }
        if let end {
            let seconds = max(1, ceil(end.timeIntervalSinceNow))
            guard IOPMAssertionSetProperty(next, kIOPMAssertionTimeoutActionKey as CFString,
                                           kIOPMAssertionTimeoutActionRelease as CFString) == kIOReturnSuccess,
                  IOPMAssertionSetProperty(next, kIOPMAssertionTimeoutKey as CFString,
                                           NSNumber(value: seconds)) == kIOReturnSuccess else {
                IOPMAssertionRelease(next)
                stop(L10n.tr("无法设置唤醒倒计时，已停止。", "Could not set the wake timer. Session stopped."))
                return
            }
        }
        if let lease { IOPMAssertionRelease(lease) }
        lease = next
        updateIndicator()
        timer?.cancel()
        timer = Task { [weak self] in
            while let self, self.active {
                if let end = self.end, end <= .now {
                    self.stop(L10n.tr("定时已结束", "Timer finished"))
                    return
                }
                let interval = min(30, max(0.1, self.end?.timeIntervalSinceNow ?? 30))
                do { try await Task.sleep(for: .seconds(interval)) } catch { return }
                self.powerChanged()
            }
        }
    }

    func stop(_ message: String = "") {
        LidSession.shared.stop()
        let wasActive = active
        timer?.cancel()
        timer = nil
        if let lease { IOPMAssertionRelease(lease) }
        lease = nil
        screenOffRequested = false
        sessionMinutes = nil
        started = nil
        end = nil
        reason = message
        updateIndicator()
        if wasActive { notify(message.isEmpty ? L10n.tr("保持唤醒已停止", "Keep awake stopped") : message) }
    }

    func timeLabel(_ now: Date) -> String {
        let seconds = max(0, Int(ceil(end?.timeIntervalSince(now) ?? now.timeIntervalSince(started ?? now))))
        return String(format: "%02d:%02d:%02d", seconds/3600, seconds/60%60, seconds%60)
    }

    func setNotifications(_ enabled: Bool) {
        guard !notificationBusy else { return }
        notificationMessage = ""
        guard enabled else { notifications = false; return }
        guard Bundle.main.bundleIdentifier != nil else {
            notificationMessage = L10n.tr("请在应用程序中设置通知。", "Set this up in the installed app.")
            return
        }
        notificationBusy = true
        Task {
            defer { notificationBusy = false }
            do {
                notifications = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert])
                if !notifications {
                    notificationMessage = L10n.tr("请在系统设置的通知中允许 Mac Manager。", "Allow Mac Manager under Notifications in System Settings.")
                }
            } catch { notificationMessage = error.localizedDescription }
        }
    }

    private func notify(_ message: String) {
        guard !exiting, notifications, Bundle.main.bundleIdentifier != nil else { return }
        let content = UNMutableNotificationContent()
        content.title = L10n.tr("保持唤醒", "Keep Awake")
        content.body = message
        let request = UNNotificationRequest(identifier: "MacManager.keepAwake", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request) { error in
            guard let error else { return }
            let detail = error.localizedDescription
            Task { @MainActor in KeepAwake.shared.notificationMessage = detail }
        }
    }

    // Use a native symbol for the remotely hosted status item. An SVG's
    // black source pixels can survive the transition while the button tint
    // is dropped, making the cup disappear on a black full-screen menu bar.
    static func statusIcon(active: Bool, color: Bool, label: String) -> NSImage? {
        let name = active ? "cup.and.saucer.fill" : "cup.and.saucer"
        guard let symbol = NSImage(systemSymbolName: name, accessibilityDescription: label) else {
            return NSImage.managerSymbol(name, accessibilityDescription: label)
        }
        let size = NSImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
        if color {
            let tint: NSColor = active ? .systemOrange : .systemBlue
            let configuration = size.applying(.init(paletteColors: [tint]))
            if let colored = symbol.withSymbolConfiguration(configuration) {
                colored.isTemplate = false
                return colored
            }
        }
        let template = symbol.withSymbolConfiguration(size) ?? symbol
        template.isTemplate = true
        return template
    }

    private func updateIndicator() {
        guard !exiting, showInMenuBar || active else {
            clicks.cancel()
            if let indicator { NSStatusBar.system.removeStatusItem(indicator) }
            indicator = nil
            return
        }
        let item = indicator ?? NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if indicator == nil {
            indicator = item
            item.autosaveName = "MacManager.KeepAwake"
            item.isVisible = true
            item.button?.target = self
            item.button?.action = #selector(clicked)
            item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        let label = L10n.tr("保持唤醒", "Keep Awake")
        item.button?.image = Self.statusIcon(active: active, color: colorIcon, label: label)
        item.button?.setAccessibilityLabel(label + " · " + statusLabel)
        item.button?.toolTip = label + " · " + statusLabel + "\n" + clickHint
        item.button?.setAccessibilityHelp(clickHint)
    }

    @objc private func clicked() {
        clicks.handle(NSApp.currentEvent, doubleClick: doubleClickToggle) { [weak self] action in
            guard let self, !self.exiting, self.indicator != nil else { return }
            switch action {
            case .single(let point):
                self.showPopover(at: point)
            case .double:
                self.closePopover()
                self.toggle()
            case .secondary:
                self.closePopover()
                self.quickMenu()
            }
        }
    }

    private func quickMenu() {
        let menu = NSMenu()
        func add(_ title: String, _ symbol: String, _ action: Selector) {
            let row = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            row.target = self
            row.image = NSImage.managerSymbol(symbol, accessibilityDescription: nil)
        }
        menu.addItem(.sectionHeader(title: statusLabel))
        add(toggleLabel, active ? "stop.fill" : "play.fill", active ? #selector(stopFromMenu) : #selector(startFromMenu))
        if active, end != nil {
            add(L10n.tr("延长 15 分钟", "Add 15 minutes"), "plus.circle", #selector(extendFromMenu))
        }
        menu.addItem(.separator())
        add(L10n.tr("保持唤醒设置", "Keep Awake settings"), "slider.horizontal.3", #selector(settingsFromMenu))
        ShortcutCenter.shared.beginTracking(menu)
        defer { ShortcutCenter.shared.endTracking(menu) }
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    // The timer may expire while the menu is tracking. Honor the displayed action.
    @objc private func startFromMenu() { if !active { begin(minutes) } }
    @objc private func stopFromMenu() { if active { stop() } }
    @objc private func extendFromMenu() { extend() }
    @objc private func settingsFromMenu() {
        DispatchQueue.main.async { ManagerStatus.shared.open(.awake) }
    }

    func showPopover(at point: CGPoint = NSEvent.mouseLocation) {
        clicks.cancel()
        if popover?.isVisible == true { closePopover(); return }
        refreshPower()
        popover = StatusPopoverPanel.present(width: 346, at: point) { AwakePopover(maxHeight: $0) }
        popover?.onDismiss = { [weak self] in self?.popover = nil }
    }

    var visiblePopover: NSPanel? { popover?.isVisible == true ? popover : nil }
    func closePopover() {
        clicks.cancel()
        popover?.orderOut(nil)
    }
}
