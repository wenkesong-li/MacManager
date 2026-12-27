import AppKit
import Carbon.HIToolbox
import SwiftUI
import MacCleanKit

enum DesktopShortcut: UInt32, CaseIterable, Identifiable {
    case clips = 1, capture, menu
    var id: UInt32 { rawValue }
    var preference: String { "globalShortcut.\(rawValue)" }
    var keyCode: UInt32 {
        switch self {
        case .clips: UInt32(kVK_ANSI_V)
        case .capture: UInt32(kVK_ANSI_S)
        case .menu: UInt32(kVK_ANSI_M)
        }
    }
    var letter: String {
        switch self {
        case .clips: "V"
        case .capture: "S"
        case .menu: "M"
        }
    }
    var title: String {
        switch self {
        case .clips: L10n.tr("打开剪贴板历史", "Open clipboard history")
        case .capture: L10n.tr("截取选定区域", "Capture a selection")
        case .menu: L10n.tr("展开或收起菜单栏图标", "Expand or collapse menu bar icons")
        }
    }
}

@MainActor
private final class ClipPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { orderOut(nil) }
    override func resignKey() {
        super.resignKey()
        orderOut(nil)
    }
}

@MainActor
@Observable
final class DesktopTools: NSObject {
    static let shared = DesktopTools()
    private(set) var enabled = UserDefaults.standard.bool(forKey: "menuDividerEnabled")
    private(set) var collapsed = false
    var delay = UserDefaults.standard.integer(forKey: "menuDividerDelay") {
        didSet {
            UserDefaults.standard.set(delay, forKey: "menuDividerDelay")
            scheduleCollapse()
        }
    }
    private(set) var registered: Set<DesktopShortcut> = []
    private(set) var conflicts: Set<DesktopShortcut> = []
    @ObservationIgnored private var autoHide: Task<Void, Never>?
    @ObservationIgnored private var divider: NSStatusItem?
    @ObservationIgnored private var arrow: NSStatusItem?
    @ObservationIgnored private var panel: ClipPanel?
    @ObservationIgnored private var keys: [DesktopShortcut: EventHotKeyRef] = [:]
    @ObservationIgnored private var handler: EventHandlerRef?

    func start() {
        if enabled { installDivider() }
        for shortcut in DesktopShortcut.allCases where UserDefaults.standard.bool(forKey: shortcut.preference) {
            if shortcut != .menu || enabled { register(shortcut, enabled: true) }
        }
    }

    func setEnabled(_ value: Bool) {
        guard value != enabled else { return }
        enabled = value
        UserDefaults.standard.set(value, forKey: "menuDividerEnabled")
        if value {
            installDivider()
        } else {
            autoHide?.cancel()
            collapsed = false
            if let divider { NSStatusBar.system.removeStatusItem(divider) }
            if let arrow { NSStatusBar.system.removeStatusItem(arrow) }
            divider = nil
            arrow = nil
            register(.menu, enabled: false)
        }
    }

    // macOS adds new status items on the left. Keep the arrow separate so it
    // stays reachable even when the boundary occupies the remaining width.
    private func installDivider() {
        guard arrow == nil else { return }
        let control = NSStatusBar.system.statusItem(withLength: 24)
        control.autosaveName = "MacManager.Arrow"
        arrow = control
        let boundary = NSStatusBar.system.statusItem(withLength: 16)
        boundary.autosaveName = "MacManager.Divider"
        divider = boundary
        for item in [control, boundary] {
            item.button?.target = self
            item.button?.action = #selector(toggle)
        }
        boundary.button?.toolTip = L10n.tr("按住 ⌘ 拖移图标到分隔线左侧", "Command-drag icons to the left of this divider")
        updateIcons()
    }

    @objc func toggle() {
        guard enabled else { return }
        collapsed.toggle()
        updateIcons()
        scheduleCollapse()
    }

    private func updateIcons() {
        let title = collapsed ? L10n.tr("展开图标", "Show icons") : L10n.tr("收起图标", "Hide icons")
        arrow?.button?.image = NSImage(systemSymbolName: collapsed ? "chevron.left" : "chevron.right", accessibilityDescription: title)
        arrow?.button?.toolTip = title
        divider?.length = collapsed ? 10_000 : 16
        divider?.button?.title = collapsed ? "" : "│"
        divider?.button?.isEnabled = !collapsed
    }

    private func scheduleCollapse() {
        autoHide?.cancel()
        guard enabled, !collapsed, [10, 30, 60].contains(delay) else { return }
        autoHide = Task { [weak self, seconds = delay] in
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            guard let self, self.enabled, !self.collapsed else { return }
            self.toggle()
        }
    }

    func register(_ shortcut: DesktopShortcut, enabled: Bool) {
        conflicts.remove(shortcut)
        if let old = keys.removeValue(forKey: shortcut) { UnregisterEventHotKey(old) }
        registered.remove(shortcut)
        UserDefaults.standard.set(false, forKey: shortcut.preference)
        guard enabled, shortcut != .menu || self.enabled else { return }
        if handler == nil {
            var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
                var key = EventHotKeyID()
                guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                        nil, MemoryLayout<EventHotKeyID>.size, nil, &key) == noErr,
                      key.signature == 0x4D4D4752, let shortcut = DesktopShortcut(rawValue: key.id)
                else { return OSStatus(eventNotHandledErr) }
                Task { @MainActor in DesktopTools.shared.performShortcut(shortcut) }
                return noErr
            }, 1, &event, nil, &handler)
            guard status == noErr else { conflicts.insert(shortcut); return }
        }
        var key: EventHotKeyRef?
        let status = RegisterEventHotKey(shortcut.keyCode, UInt32(controlKey | optionKey),
                                         EventHotKeyID(signature: 0x4D4D4752, id: shortcut.id),
                                         GetApplicationEventTarget(), 0, &key)
        guard status == noErr, let key else { conflicts.insert(shortcut); return }
        keys[shortcut] = key
        registered.insert(shortcut)
        UserDefaults.standard.set(true, forKey: shortcut.preference)
    }

    private func performShortcut(_ shortcut: DesktopShortcut) {
        guard registered.contains(shortcut) else { return }
        switch shortcut {
        case .clips: toggleClipboard()
        case .capture: CaptureManager.shared.capture(.region)
        case .menu: toggle()
        }
    }

    func toggleClipboard() {
        if let panel, panel.isVisible {
            panel.orderOut(nil)
            return
        }
        let panel = panel ?? ClipPanel(contentRect: NSRect(x: 0, y: 0, width: 420, height: 460),
                                      styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel],
                                      backing: .buffered, defer: false)
        self.panel = panel
        panel.titlebarAppearsTransparent = true
        panel.titleVisibility = .hidden
        panel.isReleasedWhenClosed = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        let content = ClipsQuickView { [weak panel] in panel?.orderOut(nil) }
            .frame(width: 420, height: 460)
            .ignoresSafeArea()
        panel.contentView = NSHostingView(rootView: content)
        panel.setContentSize(NSSize(width: 420, height: 460))
        if let bounds = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) })?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: bounds.midX - panel.frame.width / 2, y: bounds.midY - panel.frame.height / 2))
        }
        panel.makeKeyAndOrderFront(nil)
    }
}
