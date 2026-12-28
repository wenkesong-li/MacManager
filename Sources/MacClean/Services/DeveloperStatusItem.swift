import AppKit
import MacCleanKit
import Observation

/// An optional, independent menu. Only explicit menu actions can launch
/// applications or request a service change. The control center owns approval.
@MainActor
@Observable
final class DeveloperStatusItem: NSObject {
    static let shared = DeveloperStatusItem()
    private static let key = "developerStatusItemEnabled"

    var enabled = UserDefaults.standard.bool(forKey: DeveloperStatusItem.key) {
        didSet {
            guard enabled != oldValue else { return }
            UserDefaults.standard.set(enabled, forKey: Self.key)
            start()
        }
    }

    var showApps = false
    @ObservationIgnored private var item: NSStatusItem?
    @ObservationIgnored private var popover: StatusPopoverPanel?
    var visiblePopover: NSPanel? { popover?.isVisible == true ? popover : nil }

    enum Command {
        case show, chooseApps, refresh, hide, quit
        case app(DeveloperLaunchers.App)
        case console(String), reveal(String)
        case service(String, DeveloperControl.Action)
    }

    private override init() { super.init() }

    func start() {
        guard enabled else {
            popover?.orderOut(nil)
            if let item { NSStatusBar.system.removeStatusItem(item) }
            item = nil
            return
        }
        guard item == nil else { return }
        let entry = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item = entry
        entry.autosaveName = "MacManager.DeveloperControl"
        entry.isVisible = true
        let title = SidebarItem.devControl.title
        guard let button = entry.button else { return }
        let icon = NSImage(systemSymbolName: "square.stack.3d.up.fill", accessibilityDescription: title)
        button.image = icon?.withSymbolConfiguration(.init(pointSize: 15, weight: .medium))
        button.toolTip = title
        button.setAccessibilityLabel(title)
        button.target = self
        button.action = #selector(clicked)
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        DeveloperControl.shared.refresh()
    }

    @objc private func clicked() {
        let event = NSApp.currentEvent
        guard event?.modifierFlags.contains(.command) != true else { return }
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            popover?.orderOut(nil)
            showOptions(includeApps: true)
        } else if visiblePopover != nil {
            popover?.orderOut(nil)
        } else {
            DeveloperControl.shared.refresh()
            present(at: NSEvent.mouseLocation)
        }
    }

    private func present(at point: CGPoint) {
        guard enabled, popover == nil else { return }
        popover = StatusPopoverPanel.present(width: DeveloperPopover.width, at: point) {
            DeveloperPopover(maxHeight: $0)
        }
        popover?.onDismiss = { [weak self] in self?.popover = nil }
    }

    private func present(_ menu: NSMenu) {
        menu.autoenablesItems = false
        ShortcutCenter.shared.beginTracking(menu)
        defer { ShortcutCenter.shared.endTracking(menu) }
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    func showOptions(includeApps: Bool = false) {
        let menu = NSMenu()
        let control = DeveloperControl.shared
        if includeApps {
            add(menu, L10n.tr("打开环境控制", "Open Environment Control"), "macwindow", .show)
            add(menu, L10n.tr("刷新应用和服务", "Refresh apps and services"), "arrow.clockwise", .refresh,
                enabled: !control.scanning && !control.busy)
            addApps(to: group(menu, L10n.tr("启动应用", "Launch app"), "square.grid.2x2"))
        }
        if !control.runtimes.isEmpty {
            menu.addItem(.sectionHeader(title: L10n.tr("服务控制", "Service controls")))
            for runtime in control.runtimes {
                let state = control.control(for: runtime)
                let submenu = group(menu, runtime.name + "  ·  " + state.status, state.running ? "play.circle.fill" : "stop.circle")
                addActions(for: runtime, state: state, to: submenu)
            }
            menu.addItem(.separator())
        }
        add(menu, L10n.tr("隐藏环境控制图标", "Hide Environment Control icon"), "eye.slash", .hide)
        add(menu, L10n.tr("退出 Mac Manager…", "Quit Mac Manager…"), "power", .quit)
        present(menu)
    }

    func showLaunchers() {
        let menu = NSMenu()
        addApps(to: menu)
        present(menu)
    }

    private func addApps(to menu: NSMenu) {
        let launchers = DeveloperLaunchers.shared
        let available = launchers.apps.filter(\.available)
        let saved = UserDefaults.standard.stringArray(forKey: "developerPinnedApps") ?? []
        var pinned = Set<String>()
        menu.addItem(.sectionHeader(title: L10n.tr("常用应用", "Pinned apps")))
        for id in saved {
            guard let app = available.first(where: { $0.id == id }), pinned.insert(id).inserted else { continue }
            addApp(app, to: menu)
        }
        add(menu, L10n.tr("设置常用应用…", "Choose pinned apps…"), "pin", .chooseApps)
        let more = available.filter { !pinned.contains($0.id) }
        if !more.isEmpty {
            let title = pinned.isEmpty ? L10n.tr("启动应用", "Launch app") : L10n.tr("其他应用", "Other apps")
            let submenu = group(menu, title, "square.grid.2x2")
            for app in more { addApp(app, to: submenu) }
        }
    }

    func showActions(for runtime: DeveloperRuntime) {
        let menu = NSMenu()
        addActions(for: runtime, state: DeveloperControl.shared.control(for: runtime), to: menu)
        present(menu)
    }

    private func addActions(for runtime: DeveloperRuntime, state: DeveloperControl.State, to menu: NSMenu) {
        let control = DeveloperControl.shared
        let unlocked = !control.scanning && !control.busy && !ManagedUpgradeCenter.shared.busy
        note(menu, [runtime.name, runtime.version, state.status].compactMap { $0 }.joined(separator: "  "))
        if let reason = state.reason { note(menu, reason) }
        add(menu, L10n.tr("显示安装目录", "Reveal installation"), "folder", .reveal(runtime.id)).toolTip = runtime.root.path
        if LocalDeveloperServices.shared.consoleURL(for: runtime) != nil {
            add(menu, L10n.tr("打开控制台", "Open console"), "globe", .console(runtime.id), enabled: unlocked)
        }
        menu.addItem(.separator())
        func action(_ action: DeveloperControl.Action, icon: String) {
            add(menu, action.title, icon, .service(runtime.id, action), enabled: unlocked && state.allows(action))
        }
        action(state.running ? .stop : .start, icon: state.running ? "stop" : "play")
        action(.restart, icon: "arrow.clockwise")
        action(state.autoStart ? .disableLogin : .enableLogin, icon: "power")
    }

    private func addApp(_ app: DeveloperLaunchers.App, to menu: NSMenu) {
        let title = app.name + (app.running ? L10n.tr("  ·  运行中", "  ·  Running") : "")
        let row = add(menu, title, nil, .app(app), enabled: !DeveloperLaunchers.shared.busy.contains(app.id))
        let image = NSWorkspace.shared.icon(forFile: app.id)
        image.size = NSSize(width: 16, height: 16)
        row.image = image
        row.toolTip = app.id
    }

    private func group(_ menu: NSMenu, _ title: String, _ symbol: String) -> NSMenu {
        let row = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        row.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        let sub = NSMenu(title: title)
        sub.autoenablesItems = false
        row.submenu = sub
        menu.addItem(row)
        return sub
    }

    private func note(_ menu: NSMenu, _ text: String) {
        let line = text.components(separatedBy: .newlines).joined(separator: " ")
        let label = line.count > 44 ? String(line.prefix(44)) + "…" : line
        let row = NSMenuItem(title: label, action: nil, keyEquivalent: "")
        row.isEnabled = false
        row.toolTip = text
        menu.addItem(row)
    }

    @discardableResult
    private func add(_ menu: NSMenu, _ title: String, _ symbol: String?, _ command: Command, enabled: Bool = true) -> NSMenuItem {
        let row = menu.addItem(withTitle: title, action: #selector(selectCommand(_:)), keyEquivalent: "")
        if let symbol { row.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
        row.target = self
        row.representedObject = command
        row.isEnabled = enabled
        return row
    }

    @objc private func selectCommand(_ sender: NSMenuItem) {
        guard sender.isEnabled, let command = sender.representedObject as? Command else { return }
        perform(command)
    }

    func perform(_ command: Command) {
        // Let menu tracking end before opening a confirmation or another app.
        DispatchQueue.main.async {
            let control = DeveloperControl.shared
            let anchor = self.visiblePopover.map { CGPoint(x: $0.frame.midX, y: $0.frame.maxY + 8) }
            self.popover?.orderOut(nil)
            switch command {
            case .show: ManagerStatus.shared.open(.devControl)
            case .chooseApps:
                self.showApps = true
                ManagerStatus.shared.open(.devControl)
            case .refresh: control.refresh()
            case .hide: self.enabled = false
            case .app(let app): DeveloperLaunchers.shared.open(app)
            case .quit:
                let alert = NSAlert()
                alert.messageText = L10n.tr("退出 Mac Manager？", "Quit Mac Manager?")
                alert.informativeText = L10n.tr("托管的本地服务将停止，临时剪贴板历史也会清空。",
                                                "Managed local services will stop and temporary clipboard history will be cleared.")
                alert.addButton(withTitle: L10n.tr("取消", "Cancel")).keyEquivalent = "\u{1b}"
                alert.addButton(withTitle: L10n.tr("退出", "Quit"))
                NSApp.activate(ignoringOtherApps: true)
                if alert.runModal() == .alertSecondButtonReturn { NSApp.terminate(nil) }
            case .reveal(let id):
                guard let runtime = control.runtimes.first(where: { $0.id == id }) else { return }
                NSWorkspace.shared.activateFileViewerSelecting([runtime.root])
            case .console(let id):
                guard let runtime = control.runtimes.first(where: { $0.id == id }),
                      let console = LocalDeveloperServices.shared.consoleURL(for: runtime) else { return }
                NSWorkspace.shared.open(console)
            case .service(let id, let action):
                guard !control.busy, !control.scanning,
                      let current = control.runtimes.first(where: { $0.id == id }) else { return }
                control.request(action, for: current)
                if let anchor { self.present(at: anchor) }
            }
        }
    }
}
