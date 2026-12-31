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

/// The in-process status item and the login helper use identical monitor destinations.
enum MonitorRoute {
    case panel
    case processes(MonitorMetric)

    init?(moduleID: String) {
        switch moduleID {
        case "performance-panel": self = .panel
        case "process-monitor": self = .processes(.cpu)
        case "memory-monitor": self = .processes(.memory)
        case "power-monitor": self = .processes(.power)
        default: return nil
        }
    }
}

/// The app's compact entry point lives independently of the open windows.
/// A running live monitor replaces this icon, so there is never a second M to manage.
@MainActor
final class ManagerStatus: NSObject, NSMenuDelegate {
    static let shared = ManagerStatus()
    static let windowID = "main"
    var chooseArchive: ((Bool) -> Void)?
    var presentWindow: ((SidebarItem?) -> Void)?
    var appState: AppState?
    private var browserWindow: FileBrowserWindow?
    private var tools: [SidebarItem: ToolWindow] = [:]

    var focusedState: AppState? {
        guard let key = NSApp.keyWindow, key.attachedSheet == nil else { return nil }
        if key === mainWindow { return appState }
        return (key as? ToolWindow)?.state
    }
    private var item: MenuStatusItem?
    private weak var mainWindow: NSWindow?
    private var mainPresentationPending = false
    private var updateOnOpen: Task<Void, Never>?
    private var started = false

    var mainWindowIsKey: Bool {
        mainWindow?.isKeyWindow == true && mainWindow?.attachedSheet == nil
    }

    func start() {
        guard !started else { return }
        started = true
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            center.addObserver(self, selector: #selector(helperChanged(_:)), name: name, object: nil)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(willClose(_:)), name: NSWindow.willCloseNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(restoredMainWindow(_:)), name: NSWindow.didDeminiaturizeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(restoredMainWindow(_:)), name: NSApplication.didUnhideNotification, object: NSApp)
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(trayThemeChanged(_:)),
            name: ManagerTheme.changed, object: nil, suspensionBehavior: .deliverImmediately)
        refreshIcon()
    }

    @objc private func trayThemeChanged(_ note: Notification) {
        AppearanceManager.importTraySelection()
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
            item?.remove()
            item = nil
            PerformancePanel.shared.connectToHelper()
        } else if item == nil {
            let entry = MenuStatusItem(autosaveName: "MacManager.Tools")
            entry.openModule = { [weak self] id in
                if let id, let route = MonitorRoute(moduleID: id) {
                    self?.openMonitor(route)
                    return
                }
                let page = id.flatMap { SidebarItem(deepLinkID: $0) }
                if page == .trashBins { self?.handleTrashAction(.review) }
                else { self?.open(page) }
            }
            entry.onRightClick = { [weak self] button in
                guard let self else { return }
                let menu = NSMenu()
                self.menuNeedsUpdate(menu)
                button.highlight(true)
                defer { button.highlight(false) }
                ShortcutCenter.shared.beginTracking(menu)
                defer { ShortcutCenter.shared.endTracking(menu) }
                menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.isFlipped ? button.bounds.maxY : 0), in: button)
            }
            entry.onTrashAction = { [weak self] action in
                self?.handleTrashAction(action)
            }
            entry.start()
            item = entry
        }
    }

    func openMonitor(_ route: MonitorRoute) {
        switch route {
        case .panel: PerformancePanel.shared.toggle()
        case .processes(let metric): openTool(.optimization) { $0.requestedResourceSort = metric }
        }
    }

    func handleTrashAction(_ action: MenuStatusItem.TrashAction) {
        guard let appState, NSApp.modalWindow == nil else { return }
        switch action {
        case .review:
            openTool(.trashBins) { $0.reviewTrashRequested = true }
        case .empty:
            QuickEmptyTrash.shared.request(appState)
        }
    }

    func track(_ window: NSWindow) {
        if mainWindow !== window { scheduleUpdateCheck() }
        mainWindow = window
        window.isRestorable = false
        if mainPresentationPending { scheduleMainFocus() }
    }

    @objc private func restoredMainWindow(_ notification: Notification) {
        if notification.name == NSWindow.didDeminiaturizeNotification {
            guard let window = notification.object as? NSWindow, window === mainWindow else { return }
        }
        scheduleUpdateCheck()
    }

    /// Opening a window can register, restore and navigate to Home together.
    /// Coalesce those events without checking on ordinary focus or redraws.
    func scheduleUpdateCheck() {
        updateOnOpen?.cancel()
        updateOnOpen = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(250))
                while AppOperationActivity.shared.isBusy {
                    try await Task.sleep(for: .seconds(1))
                }
            } catch { return }
            guard let self, let window = self.mainWindow, window.isVisible,
                  !window.isMiniaturized, !NSApp.isHidden, !Task.isCancelled else { return }
            self.updateOnOpen = nil
            let installer = SelfUpdateController.shared
            if installer.usesInAppUpdates {
                installer.checkOnOpen()
            } else {
                await UpdateCoordinator.shared.runCheckIfDue(onOpen: true)
            }
        }
    }

    /// Only ordinary product windows belong in a capture. Never include a
    /// recording controller, status popover, countdown or selection panel.
    var captureWindows: [NSWindow] {
        NSApp.orderedWindows.filter {
            managed($0) && $0.isVisible && !$0.isMiniaturized && $0.windowNumber > 0 &&
                $0.level == .normal && $0.isOnActiveSpace
        }
    }

    private func managed(_ window: NSWindow) -> Bool {
        window is ToolWindow || window === browserWindow || window === mainWindow || window.identifier?.rawValue == Self.windowID
            || window.identifier?.rawValue == "MacManager.imageViewer"
    }

    @objc private func willClose(_ note: Notification) {
        guard let window = note.object as? NSWindow, managed(window) else { return }
        if let tool = window as? ToolWindow {
            tools = tools.filter { $0.value !== tool }
        }
        if window === mainWindow {
            updateOnOpen?.cancel()
            updateOnOpen = nil
            mainWindow = nil
            mainPresentationPending = false
        }
        // AppKit posts willClose before the window actually leaves the screen.
        DispatchQueue.main.async {
            guard !self.mainPresentationPending, !NSApp.windows.contains(where: {
                $0 === self.mainWindow && ($0.isVisible || $0.isMiniaturized)
            }) else { return }
            NSApp.setActivationPolicy(.accessory)
        }
    }

    func foreground() {
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        if NSApp.isHidden { NSApp.unhide(nil) }
        NSApp.activate(ignoringOtherApps: true)
    }

    func openTool(_ page: SidebarItem, prepare: ((AppState) -> Void)? = nil) {
        mainPresentationPending = false
        if page == .imageViewer { ImageViewer.shared.present(); return }
        if page == .fileBrowser {
            guard let appState else { return }
            if browserWindow == nil { browserWindow = FileBrowserWindow(state: appState) }
            browserWindow?.present()
            HomeToolSuggestions.shared.record(page)
            return
        }
        guard page != .smartScan && page != .settings else {
            if let appState { prepare?(appState) }
            open(page)
            return
        }
        let tool = tools[page] ?? ToolWindow(page: page)
        tools[page] = tool
        let state = tool.state
        state.launchRelatedTool = { [weak self, weak state] target in
            self?.openTool(target) { next in
                if target == .uninstaller { next.pendingUninstallerAppPath = state?.pendingUninstallerAppPath }
                if target == .settings { next.shortcutSource = state?.shortcutSource }
            }
        }
        prepare?(state)
        tool.title = page.title
        ToolWindow.present(tool)
        HomeToolSuggestions.shared.record(page)
    }

    func open(_ page: SidebarItem? = nil) {
        if let page, page != .smartScan, page != .settings {
            openTool(page)
            return
        }
        foreground()
        mainPresentationPending = true
        presentWindow?(page)
        scheduleMainFocus()
    }

    private func scheduleMainFocus() {
        // A SwiftUI Window can be attached after openWindow returns, and
        // switching from accessory to regular also takes a run-loop turn.
        DispatchQueue.main.async {
            guard self.mainPresentationPending, let window = self.mainWindow else { return }
            self.mainPresentationPending = false
            if !window.isOnActiveSpace, !window.styleMask.contains(.fullScreen),
               !window.collectionBehavior.contains(.canJoinAllSpaces) {
                window.collectionBehavior.insert(.moveToActiveSpace)
            }
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
            self.foreground()
            self.scheduleUpdateCheck()
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        item?.dismissPreview()
        menu.removeAllItems()
        add(menu, L10n.tr("打开 Mac Manager", "Open Mac Manager"), "macwindow", "open", shortcut: .main)
        menu.addItem(.separator())
        let panel = PerformancePanel.shared
        add(menu, panel.menuTitle, panel.isVisible ? "pin.slash" : "pin", "performance-panel")
        add(menu, L10n.tr("进程监控", "Process monitor"), "waveform.path.ecg", "process-monitor")
        add(menu, L10n.tr("剪贴板历史", "Clipboard history"), "doc.on.clipboard", "history", shortcut: .clips)
        if ClipHistory.shared.enabled {
            let skip = ClipHistory.shared.skippingNext
            add(menu, skip ? L10n.tr("取消跳过下次复制", "Cancel skipping next copy") : L10n.tr("跳过下次复制", "Skip next copy"),
                "eye.slash", "skip", shortcut: .skip)
        }
        add(menu, L10n.tr("区域截图", "Capture selection"), "viewfinder", "region", shortcut: .capture)
        add(menu, DesktopShortcut.screen.title, "display", "screen", shortcut: .screen)
        add(menu, DesktopShortcut.window.title, "macwindow", "window", shortcut: .window)
        if !captureWindows.isEmpty {
            add(menu, DesktopShortcut.captureApp.title, DesktopShortcut.captureApp.icon, "capture-app", shortcut: .captureApp)
        }
        let recorder = ScreenRecorder.shared
        let options: [DesktopShortcut] = recorder.active ? [.pauseRecord, .stopRecord] : [.recordRegion, .recordWindow, .recordScreen]
        for action in options { add(menu, action.title, action.icon, action.id, shortcut: action) }
        if let url = recorder.lastSaved, FileManager.default.fileExists(atPath: url.path) {
            add(menu, L10n.tr("显示上次录屏", "Reveal last recording"), "folder", "show-recording")
        }
        for action in DesktopShortcut.textActions {
            add(menu, action.title, action.icon, action.id, shortcut: action)
        }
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
        for page in SidebarSection.utilities.items + [.devControl] {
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
        command.image = NSImage.managerSymbol(icon, accessibilityDescription: nil)
        menu.addItem(command)
    }

    @objc private func performAction(_ sender: NSMenuItem) {
        guard let action = sender.representedObject as? String else { return }
        // Let the status menu dismiss before showing a nonactivating panel.
        DispatchQueue.main.async {
            if let route = MonitorRoute(moduleID: action) {
                self.openMonitor(route)
                return
            }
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
            case "capture-app": CaptureManager.shared.captureAppWindow()
            case "ocr": CaptureManager.shared.recognize()
            case "translate": CaptureManager.shared.recognize(translate: true)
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
