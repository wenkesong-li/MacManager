import AppKit
import SwiftUI
import MacCleanKit

@MainActor
private final class ClipPanel: NSPanel {
    nonisolated override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { orderOut(nil) }
    override func resignKey() {
        super.resignKey()
        orderOut(nil)
        // Drop quick previews after dismissal, but do not clear a panel
        // immediately reopened from a global shortcut.
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.isVisible else { return }
            self.contentView = nil
        }
    }
}

@MainActor
@Observable
final class DesktopTools: NSObject {
    enum IconMode: Equatable {
        case automatic
        case peek(until: Date)
        case pinned
        case focus
    }

    static let shared = DesktopTools()
    private(set) var iconMode: IconMode = .automatic
    private(set) var misplacedDivider = false
    var hoverDelay = UserDefaults.standard.object(forKey: "menuHoverDelay") as? Int ?? 350 {
        didSet { UserDefaults.standard.set(hoverDelay, forKey: "menuHoverDelay") }
    }
    private(set) var enabled = UserDefaults.standard.bool(forKey: "menuDividerEnabled")
    private(set) var collapsed = false
    var shelfMode = UserDefaults.standard.bool(forKey: "menuShelfMode") {
        didSet { UserDefaults.standard.set(shelfMode, forKey: "menuShelfMode"); updateIcons() }
    }
    var collapseAtStart = UserDefaults.standard.bool(forKey: "menuCollapseAtStart") {
        didSet { UserDefaults.standard.set(collapseAtStart, forKey: "menuCollapseAtStart") }
    }
    var revealOnHover = UserDefaults.standard.bool(forKey: "menuRevealOnHover") {
        didSet {
            UserDefaults.standard.set(revealOnHover, forKey: "menuRevealOnHover")
            if !revealOnHover { hover?.cancel() }
        }
    }
    var hideOnLeave = UserDefaults.standard.bool(forKey: "menuHideOnLeave") {
        didSet {
            UserDefaults.standard.set(hideOnLeave, forKey: "menuHideOnLeave")
            scheduleCollapse()
        }
    }
    var delay = UserDefaults.standard.integer(forKey: "menuDividerDelay") {
        didSet {
            UserDefaults.standard.set(delay, forKey: "menuDividerDelay")
            scheduleCollapse()
        }
    }
    @ObservationIgnored private var hover: Task<Void, Never>?
    @ObservationIgnored private var autoHide: Task<Void, Never>?
    @ObservationIgnored private var divider: NSStatusItem?
    @ObservationIgnored private var arrow: NSStatusItem?
    @ObservationIgnored private var panel: ClipPanel?

    func start() {
        if enabled {
            installDivider()
            if !MenuVisibility.native && collapseAtStart {
                // Wait for the user's persisted status-item positions to settle.
                autoHide = Task { [weak self] in
                    for _ in 0..<8 {
                        do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
                        guard let self, self.enabled, self.collapseAtStart, !self.collapsed,
                              self.iconMode == .automatic else { return }
                        if !Self.isDragging, let safe = self.checkLayout() {
                            if safe { self.display(.automatic, collapsed: true) }
                            return
                        }
                    }
                }
            }
        }
        ShortcutCenter.shared.start()
    }

    func setEnabled(_ value: Bool) {
        guard value != enabled else { return }
        enabled = value
        UserDefaults.standard.set(value, forKey: "menuDividerEnabled")
        if value {
            installDivider()
        } else {
            hover?.cancel()
            autoHide?.cancel()
            collapsed = false
            iconMode = .automatic
            misplacedDivider = false
            if let divider { NSStatusBar.system.removeStatusItem(divider) }
            if let arrow { NSStatusBar.system.removeStatusItem(arrow) }
            divider = nil
            arrow = nil
        }
    }

    // macOS adds new status items on the left. Keep the arrow separate so it
    // stays reachable even when the boundary occupies the remaining width.
    private func installDivider() {
        guard arrow == nil else { return }
        let control = NSStatusBar.system.statusItem(withLength: 24)
        control.autosaveName = "MacManager.Arrow"
        arrow = control
        if let button = control.button {
            let area = NSTrackingArea(rect: .zero, options: [.activeAlways, .inVisibleRect, .mouseEnteredAndExited],
                                      owner: self, userInfo: nil)
            button.addTrackingArea(area)
        }
        // A wide spacer is suppressed on macOS 27. Use a shelf control and
        // let the user change the real per-app switches in System Settings.
        if MenuVisibility.native {
            control.button?.target = self
            control.button?.action = #selector(clicked(_:))
            control.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
            updateIcons()
            return
        }
        let boundary = NSStatusBar.system.statusItem(withLength: 16)
        boundary.autosaveName = "MacManager.Divider"
        divider = boundary
        for item in [control, boundary] {
            item.button?.target = self
            item.button?.action = #selector(clicked(_:))
            item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        boundary.button?.toolTip = L10n.tr("按住 ⌘ 拖移图标到分隔线左侧", "Command-drag icons to the left of this divider")
        updateIcons()
    }

    @objc private func clicked(_ button: NSStatusBarButton) {
        hover?.cancel()
        let event = NSApp.currentEvent
        guard event?.modifierFlags.contains(.command) != true else { return }
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            showOptions(on: button)
        } else if MenuVisibility.native {
            if event?.modifierFlags.contains(.option) == true { manage() }
            else { MenuShelf.shared.toggle() }
        } else if event?.modifierFlags.contains(.option) == true {
            peek()
        } else if event?.modifierFlags.contains(.command) != true {
            if shelfMode { MenuShelf.shared.toggle() } else { toggle() }
        }
    }

    private func showOptions(on button: NSStatusBarButton) {
        let menu = NSMenu()
        func add(_ title: String, _ symbol: String, _ action: Selector, selected: Bool = false) {
            let entry = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            entry.target = self
            entry.state = selected ? .on : .off
            entry.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        }
        add(L10n.tr("聚合浮窗", "Menu bar shelf"), "menubar.rectangle", #selector(openShelf))
        if MenuVisibility.native {
            add(L10n.tr("我的收藏", "Favorites"), "star", #selector(openFavorites))
        } else {
            add(toggleLabel, collapsed ? "chevron.left" : "chevron.right", #selector(toggle))
            add(L10n.tr("展开 10 秒", "Show for 10 seconds"), "timer", #selector(peek))
            add(L10n.tr("保持展开", "Keep expanded"), "pin", #selector(pin), selected: iconMode == .pinned)
            add(L10n.tr("专注收起", "Focus mode"), "moon", #selector(focus), selected: iconMode == .focus)
        }
        menu.addItem(.separator())
        add(L10n.tr("菜单栏与程序坞…", "Menu Bar & Dock…"), "gearshape", #selector(manage))
        ShortcutCenter.shared.beginTracking(menu)
        defer { ShortcutCenter.shared.endTracking(menu) }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.maxY), in: button)
    }

    @objc private func openShelf() {
        DispatchQueue.main.async { MenuShelf.shared.toggle() }
    }
    @objc private func openFavorites() {
        DispatchQueue.main.async { MenuShelf.shared.showFavorites() }
    }

    func toggleFocus() {
        if MenuVisibility.native { openFavorites(); return }
        if enabled { focus() } else { manage() }
    }

    @objc private func manage() {
        DispatchQueue.main.async { ManagerStatus.shared.open(.menuBar) }
    }

    @objc(mouseEntered:) private func mouseEntered(with event: NSEvent) {
        guard enabled, (collapsed || MenuVisibility.native), iconMode != .focus, revealOnHover,
              !event.modifierFlags.contains(.command), NSEvent.pressedMouseButtons == 0 else { return }
        hover?.cancel()
        let wait = min(1_000, max(100, hoverDelay))
        hover = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(wait)) } catch { return }
            guard let self, self.revealOnHover, (self.collapsed || MenuVisibility.native), self.iconMode != .focus,
                  NSEvent.pressedMouseButtons == 0, !NSEvent.modifierFlags.contains(.command) else { return }
            if self.shelfMode || MenuVisibility.native { MenuShelf.shared.showIfHidden() }
            else { self.toggle() }
        }
    }

    @objc(mouseExited:) private func mouseExited(with event: NSEvent) { hover?.cancel() }

    var toggleLabel: String {
        collapsed ? L10n.tr("展开图标", "Show icons") : L10n.tr("收起图标", "Hide icons")
    }

    @objc func toggle() {
        if MenuVisibility.native { MenuShelf.shared.toggle() }
        else { display(.automatic, collapsed: !collapsed) }
    }
    @objc func peek() { display(.peek(until: Date().addingTimeInterval(10)), collapsed: false) }
    @objc func pin() { display(iconMode == .pinned ? .automatic : .pinned, collapsed: false) }
    @objc func focus() {
        if iconMode == .focus { display(.automatic, collapsed: false) }
        else { display(.focus, collapsed: true) }
    }

    // A user can ⌘-drag the control to the wrong side of the separator.
    // Never push the only reveal button offscreen when that is detectable.
    @discardableResult func checkLayout() -> Bool? {
        guard enabled, !collapsed, let control = arrow?.button?.window,
              let edge = divider?.button?.window, let screen = control.screen,
              screen == edge.screen, control.isVisible, edge.isVisible,
              screen.frame.contains(control.frame), screen.frame.contains(edge.frame),
              !control.frame.intersects(edge.frame) else {
            misplacedDivider = false
            return nil
        }
        misplacedDivider = edge.frame.minX > control.frame.minX
        return !misplacedDivider
    }

    private func display(_ mode: IconMode, collapsed hide: Bool) {
        guard enabled else { return }
        hover?.cancel()
        if hide, !collapsed, checkLayout() == false {
            autoHide?.cancel()
            iconMode = .automatic
            updateIcons()
            arrow?.button?.toolTip = L10n.tr("按住 ⌘ 将竖线拖到箭头左侧", "Command-drag the divider to the left of the arrow")
            return
        }
        iconMode = mode
        collapsed = hide
        updateIcons()
        scheduleCollapse()
    }

    var arrowSymbol: String {
        if MenuVisibility.native || (shelfMode && iconMode == .automatic) { return "menubar.rectangle" }
        return switch iconMode {
        case .pinned: "pin.fill"
        case .focus: "moon.fill"
        case .peek: "timer"
        case .automatic: collapsed ? "chevron.left" : "chevron.right"
        }
    }

    private func updateIcons() {
        let action = (MenuVisibility.native || shelfMode) ? L10n.tr("聚合浮窗", "Menu bar shelf") : toggleLabel
        arrow?.button?.image = NSImage(systemSymbolName: arrowSymbol, accessibilityDescription: action)
        arrow?.button?.setAccessibilityLabel(action)
        arrow?.button?.toolTip = action + (MenuVisibility.native
            ? L10n.tr(" · 右键打开选项 · ⌥ 点击管理菜单栏", " · Right-click for options · Option-click to manage")
            : L10n.tr(" · 右键打开选项 · ⌥ 点击展开 10 秒", " · Right-click for options · Option-click to show for 10 seconds"))
        divider?.length = collapsed ? 10_000 : 16
        divider?.button?.title = collapsed ? "" : "│"
        divider?.button?.isEnabled = !collapsed
    }

    private func scheduleCollapse() {
        autoHide?.cancel()
        guard !MenuVisibility.native, enabled, !collapsed, iconMode != .pinned else { return }
        let deadline: Date?
        if case .peek(let until) = iconMode {
            deadline = until
        } else if hideOnLeave {
            deadline = nil
        } else if [5, 10, 30, 60].contains(delay) {
            deadline = Date().addingTimeInterval(TimeInterval(delay))
        } else {
            return
        }
        autoHide = Task { [weak self] in
            // Never move the separator in the middle of a ⌘-drag.
            if let deadline {
                do { try await Task.sleep(for: .seconds(max(0, deadline.timeIntervalSinceNow))) } catch { return }
                while Self.isDragging {
                    do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
                }
            } else {
                var outside = 0
                while outside < 4 {
                    do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
                    let mouse = NSEvent.mouseLocation
                    let atTop = NSScreen.screens.contains { screen in
                        screen.frame.contains(mouse) && mouse.y >= screen.frame.maxY - max(26, screen.frame.maxY - screen.visibleFrame.maxY)
                    }
                    outside = Self.isDragging || atTop ? 0 : outside + 1
                }
            }
            // Keep a launched status popup usable until the user dismisses it.
            while Self.isDragging || MenuShelf.shared.popupIsOpen || Self.hasStatusPopup {
                do { try await Task.sleep(for: .milliseconds(400)) } catch { return }
            }
            guard !Task.isCancelled, let self, self.enabled, !self.collapsed, self.iconMode != .pinned else { return }
            self.toggle()
        }
    }

    private static var hasStatusPopup: Bool {
        guard let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] else { return false }
        let bars = NSScreen.screens.compactMap { screen -> CGRect? in
            guard let id = screen.deviceDescription[.init("NSScreenNumber")] as? NSNumber else { return nil }
            let frame = CGDisplayBounds(id.uint32Value)
            return CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: max(32, screen.safeAreaInsets.top) + 10)
        }
        return windows.contains { window in
            guard let layer = window[kCGWindowLayer as String] as? Int,
                  layer >= NSWindow.Level.statusBar.rawValue, layer <= NSWindow.Level.popUpMenu.rawValue,
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds), frame.height > 50 else { return false }
            return bars.contains { $0.contains(CGPoint(x: frame.midX, y: frame.minY)) }
        }
    }

    private static var isDragging: Bool {
        NSEvent.pressedMouseButtons != 0 || NSEvent.modifierFlags.contains(.command)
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
        panel.appearance = ManagerTheme.trayAppearance
        let content = ClipsQuickView(originalApp: NSWorkspace.shared.frontmostApplication) { [weak panel] in panel?.orderOut(nil) }
            .frame(width: 420, height: 460)
            .tint(Color.managerAccent)
            .background(TrayGlass())
            .ignoresSafeArea()
        panel.contentView = NSHostingView(rootView: content)
        panel.setContentSize(NSSize(width: 420, height: 460))
        if let bounds = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) })?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: bounds.midX - panel.frame.width / 2, y: bounds.midY - panel.frame.height / 2))
        }
        panel.makeKeyAndOrderFront(nil)
    }
}
