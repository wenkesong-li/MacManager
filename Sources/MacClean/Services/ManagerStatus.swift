import AppKit
import Carbon.HIToolbox
import MacCleanKit

enum LoginPresentation: String, CaseIterable, Identifiable {
    case background, window

    static let key = "loginPresentation"
    var id: Self { self }
    var title: String {
        switch self {
        case .background: L10n.tr("后台运行", "Background")
        case .window: L10n.tr("打开主窗口", "Open window")
        }
    }

    @MainActor
    static var startHidden: Bool {
        // SMAppService launches the same executable as Finder. Inspect the
        // initial event synchronously, before the first trip through the run loop.
        guard UserDefaults.standard.string(forKey: key) != Self.window.rawValue,
              let event = NSAppleEventManager.shared().currentAppleEvent,
              event.eventID == AEEventID(kAEOpenApplication) else { return false }
        let login = AEKeyword(keyAELaunchedAsLogInItem)
        return event.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == login
            || event.paramDescriptor(forKeyword: login) != nil
    }
}

/// The app's compact entry point lives independently of its single SwiftUI window.
/// A running live monitor replaces this icon, so there is never a second M to manage.
@MainActor
final class ManagerStatus: NSObject, NSMenuDelegate {
    static let shared = ManagerStatus()
    static let windowID = "main"
    var chooseArchive: ((Bool) -> Void)?
    var presentWindow: ((SidebarItem?) -> Void)?
    private var item: NSStatusItem?
    private weak var mainWindow: NSWindow?
    private var started = false

    func start() {
        guard !started else { return }
        started = true
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            center.addObserver(self, selector: #selector(helperChanged(_:)), name: name, object: nil)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(willClose(_:)), name: NSWindow.willCloseNotification, object: nil)
        refreshIcon()
    }

    @objc private func helperChanged(_ note: Notification) {
        guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              app.bundleIdentifier == MCConstants.menuBundleIdentifier else { return }
        Task { @MainActor in self.refreshIcon() }
    }

    func refreshIcon() {
        let monitor = NSRunningApplication.runningApplications(withBundleIdentifier: MCConstants.menuBundleIdentifier)
            .contains { !$0.isTerminated && $0.isFinishedLaunching }
        if monitor {
            if let item { NSStatusBar.system.removeStatusItem(item) }
            item = nil
        } else if item == nil {
            let entry = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            entry.autosaveName = "MacManager.Tools"
            let icon = Bundle.main.url(forResource: "mark", withExtension: "svg")
                .flatMap { NSImage(contentsOf: $0) }
                ?? NSImage(systemSymbolName: "macwindow", accessibilityDescription: MCConstants.appName)
            icon?.size = NSSize(width: 18, height: 18)
            icon?.isTemplate = true
            entry.button?.image = icon
            entry.button?.toolTip = MCConstants.appName
            entry.button?.setAccessibilityLabel(MCConstants.appName)
            let menu = NSMenu()
            menu.delegate = self
            entry.menu = menu
            item = entry
        }
    }

    func track(_ window: NSWindow) {
        mainWindow = window
        window.isRestorable = false
    }

    @objc private func willClose(_ note: Notification) {
        // A SwiftUI Window can be ordered back in without recreating its
        // hosting view. Keep the weak reference across successive reopens.
        guard let window = note.object as? NSWindow,
              window === mainWindow || window.identifier?.rawValue == Self.windowID else { return }
        DispatchQueue.main.async {
            guard !NSApp.windows.contains(where: {
                ($0 === self.mainWindow || $0.identifier?.rawValue == Self.windowID) && ($0.isVisible || $0.isMiniaturized)
            }) else { return }
            NSApp.setActivationPolicy(.accessory)
        }
    }

    func foreground() {
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        NSApp.activate(ignoringOtherApps: true)
    }

    func open(_ page: SidebarItem? = nil) {
        foreground()
        presentWindow?(page)
        if let mainWindow, mainWindow.isVisible || mainWindow.isMiniaturized {
            if mainWindow.isMiniaturized { mainWindow.deminiaturize(nil) }
            mainWindow.makeKeyAndOrderFront(nil)
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        add(menu, L10n.tr("打开 Mac Manager", "Open Mac Manager"), "macwindow", "open", shortcut: .main)
        menu.addItem(.separator())
        add(menu, L10n.tr("剪贴板历史", "Clipboard history"), "doc.on.clipboard", "history", shortcut: .clips)
        if ClipHistory.shared.enabled {
            let skip = ClipHistory.shared.skippingNext
            add(menu, skip ? L10n.tr("取消跳过下次复制", "Cancel skipping next copy") : L10n.tr("跳过下次复制", "Skip next copy"),
                "eye.slash", "skip", shortcut: .skip)
        }
        add(menu, L10n.tr("区域截图", "Capture selection"), "viewfinder", "region", shortcut: .capture)
        add(menu, DesktopShortcut.screen.title, "display", "screen", shortcut: .screen)
        add(menu, DesktopShortcut.window.title, "macwindow", "window", shortcut: .window)
        let recorder = ScreenRecorder.shared
        let options: [DesktopShortcut] = recorder.active ? [.pauseRecord, .stopRecord] : [.recordRegion, .recordWindow, .recordScreen]
        for action in options { add(menu, action.title, action.icon, action.id, shortcut: action) }
        if let url = recorder.lastSaved, FileManager.default.fileExists(atPath: url.path) {
            add(menu, L10n.tr("显示上次录屏", "Reveal last recording"), "folder", "show-recording")
        }
        add(menu, L10n.tr("框选文字", "Recognize text"), "text.viewfinder", "ocr", shortcut: .ocr)
        add(menu, L10n.tr("截图贴到桌面", "Pin a screenshot"), "pin", "pin", shortcut: .pin)
        for action in [DesktopShortcut.pickColor, .palette, .editBoard, .pinBoard] {
            add(menu, action.title, action.icon, action.id, shortcut: action)
        }
        menu.addItem(.separator())
        add(menu, L10n.tr("唤醒快捷面板", "Keep Awake panel"), "cup.and.saucer.fill", "awake-popover")
        add(menu, KeepAwake.shared.toggleLabel, "cup.and.saucer", "keep-awake", shortcut: .awake)
        add(menu, DesktopShortcut.shelf.title, "menubar.rectangle", "menu-shelf", shortcut: .shelf)
        if MenuVisibility.native {
            add(menu, DesktopShortcut.focusMenu.title, "star", "focus-menu", shortcut: .focusMenu)
        } else if DesktopTools.shared.enabled {
            add(menu, DesktopTools.shared.collapsed ? L10n.tr("展开图标", "Show icons") : L10n.tr("收起图标", "Hide icons"),
                "menubar.rectangle", "divider", shortcut: .menu)
        }
        menu.addItem(.separator())
        for page in SidebarSection.utilities.items {
            add(menu, page.title, page.icon, DesktopShortcut.page(page).id, shortcut: .page(page))
        }
        menu.addItem(.separator())
        add(menu, SidebarItem.settings.title + "…", "gearshape", DesktopShortcut.page(.settings).id, shortcut: .page(.settings))
        add(menu, L10n.tr("退出 Mac Manager", "Quit Mac Manager"), "power", "quit")
    }

    private func add(_ menu: NSMenu, _ title: String, _ icon: String, _ action: String, shortcut: DesktopShortcut? = nil) {
        let key = shortcut.flatMap { ShortcutCenter.shared.active($0) }
        let command = NSMenuItem(title: title, action: #selector(performAction(_:)), keyEquivalent: key?.menuKey ?? "")
        command.keyEquivalentModifierMask = key?.menuModifiers ?? []
        command.target = self
        command.representedObject = action
        command.image = NSImage(systemSymbolName: icon, accessibilityDescription: nil)
        menu.addItem(command)
    }

    @objc private func performAction(_ sender: NSMenuItem) {
        guard let action = sender.representedObject as? String else { return }
        // Let the status menu dismiss before showing a nonactivating panel.
        DispatchQueue.main.async {
            switch action {
            case "open": self.open()
            case "history": DesktopTools.shared.toggleClipboard()
            case "skip": ClipHistory.shared.toggleSkipNext()
            case "record-region": CaptureManager.shared.record(.region)
            case "record-window": CaptureManager.shared.record(.window)
            case "record-screen": CaptureManager.shared.record(.screen)
            case "pause-record": ScreenRecorder.shared.pauseOrResume()
            case "stop-record": ScreenRecorder.shared.stop()
            case "show-recording":
                if let file = ScreenRecorder.shared.lastSaved { NSWorkspace.shared.activateFileViewerSelecting([file]) }
            case "menu-shelf": MenuShelf.shared.toggle()
            case "focus-menu": DesktopTools.shared.toggleFocus()
            case "awake-popover": KeepAwake.shared.showPopover()
            case "keep-awake": KeepAwake.shared.toggle()
            case "region": CaptureManager.shared.capture(.region)
            case "screen": CaptureManager.shared.capture(.screen)
            case "window": CaptureManager.shared.capture(.window)
            case "ocr": CaptureManager.shared.recognize()
            case "color": CaptureColors.shared.pick()
            case "palette": CaptureManager.shared.palette()
            case "edit-board": CaptureManager.shared.editClipboard()
            case "pin-board": CaptureManager.shared.pinClipboard()
            case "pin": CaptureManager.shared.pin()
            case "divider": DesktopTools.shared.toggle()
            case "quit": NSApp.terminate(nil)
            default:
                if action.hasPrefix("page."), let page = SidebarItem(deepLinkID: String(action.dropFirst(5))) {
                    self.open(page)
                }
            }
        }
    }
}
