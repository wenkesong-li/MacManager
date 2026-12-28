import AppKit
import MacCleanKit
import Observation

/// An optional, independent menu. Only explicit menu actions can launch
/// applications or request a service change. The control center owns approval.
@MainActor
@Observable
final class DeveloperStatusItem: NSObject, NSMenuDelegate {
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
    private enum Command {
        case show, chooseApps, refresh, hide
        case app(DeveloperLaunchers.App)
        case console(String)
        case service(String, DeveloperControl.Action)
    }

    private override init() { super.init() }

    func start() {
        guard enabled else {
            if let menu = item?.menu { ShortcutCenter.shared.endTracking(menu) }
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
        entry.button?.image = NSImage(systemSymbolName: SidebarItem.diskHogs.icon, accessibilityDescription: title)
        entry.button?.toolTip = title
        entry.button?.setAccessibilityLabel(title)
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        entry.menu = menu
        DeveloperControl.shared.refresh()
    }

    func menuWillOpen(_ menu: NSMenu) { ShortcutCenter.shared.beginTracking(menu) }
    func menuDidClose(_ menu: NSMenu) { ShortcutCenter.shared.endTracking(menu) }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let control = DeveloperControl.shared
        let launchers = DeveloperLaunchers.shared
        let scanning = control.scanning || launchers.scanning
        add(menu, L10n.tr("打开环境控制", "Open Environment Control"), "macwindow", .show)
        add(menu, scanning ? L10n.tr("正在刷新…", "Refreshing…") : L10n.tr("刷新应用和服务", "Refresh apps and services"),
            "arrow.clockwise", .refresh, enabled: !scanning && !control.busy)
        if let message = launchers.message ?? control.message, !message.isEmpty {
            note(menu, message)
        }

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

        menu.addItem(.sectionHeader(title: L10n.tr("开发服务", "Services")))
        for runtime in control.runtimes {
            let state = control.control(for: runtime)
            let name = [runtime.name, runtime.version].compactMap { $0 }.joined(separator: " ")
            let submenu = group(menu, name + "  ·  " + state.status, state.running ? "play.circle.fill" : "stop.circle")
            note(submenu, (runtime.root.path as NSString).abbreviatingWithTildeInPath, path: runtime.root.path)
            if let reason = state.reason { note(submenu, reason) }
            let unlocked = !scanning && !control.busy
            func action(_ action: DeveloperControl.Action, icon: String) {
                add(submenu, action.title, icon, .service(runtime.id, action), enabled: unlocked && state.allows(action))
            }
            if LocalDeveloperServices.shared.consoleURL(for: runtime) != nil {
                add(submenu, L10n.tr("打开控制台", "Open console"), "globe", .console(runtime.id), enabled: unlocked)
            }
            action(.start, icon: "play")
            action(.stop, icon: "stop")
            action(.restart, icon: "arrow.clockwise")
            submenu.addItem(.separator())
            action(state.autoStart ? .disableLogin : .enableLogin, icon: "power")
            add(submenu, L10n.tr("打开环境控制", "Open Environment Control"), "macwindow", .show)
        }
        if control.runtimes.isEmpty {
            note(menu, scanning ? L10n.tr("正在扫描服务…", "Scanning services…") : L10n.tr("未发现开发服务", "No services found"))
        }
        menu.addItem(.separator())
        add(menu, L10n.tr("隐藏环境控制图标", "Hide Environment Control icon"), "eye.slash", .hide)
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

    private func note(_ menu: NSMenu, _ text: String, path: String? = nil) {
        let line = text.components(separatedBy: .newlines).joined(separator: " ")
        let label = line.count > 44 ? String(line.prefix(44)) + "…" : line
        let row = NSMenuItem(title: label, action: nil, keyEquivalent: "")
        row.isEnabled = false
        row.toolTip = path ?? text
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
        // Let menu tracking end before opening a confirmation or another app.
        DispatchQueue.main.async {
            let control = DeveloperControl.shared
            switch command {
            case .show: ManagerStatus.shared.open(.devControl)
            case .chooseApps:
                self.showApps = true
                ManagerStatus.shared.open(.devControl)
            case .refresh: control.refresh()
            case .hide: self.enabled = false
            case .app(let app): DeveloperLaunchers.shared.open(app)
            case .console(let id):
                guard let runtime = control.runtimes.first(where: { $0.id == id }),
                      let console = LocalDeveloperServices.shared.consoleURL(for: runtime) else { return }
                NSWorkspace.shared.open(console)
            case .service(let id, let action):
                guard !control.busy, !control.scanning,
                      let current = control.runtimes.first(where: { $0.id == id }) else { return }
                control.request(action, for: current)
            }
        }
    }
}
