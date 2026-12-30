import AppKit
import Carbon.HIToolbox
import MacCleanKit
import SwiftUI

enum DesktopShortcut: Hashable, Identifiable, Sendable {
    case main, clips, skip, capture, screen, window, captureApp, ocr, translate, pin, menu, theme
    case annotate, direct, palette, pickColor, pinBoard, editBoard
    case recordRegion, recordWindow, recordScreen, pauseRecord, stopRecord, shelf, focusMenu, awake
    case compress, extract, scan, clean, page(SidebarItem), toolFinder

    static let textActions: [Self] = {
        if #available(macOS 15, *) { return [.ocr, .translate] }
        return [.ocr]
    }()

    static let actions: [Self] = [.capture, .screen, .window, .captureApp, .annotate, .direct] + textActions + [
        .pin, .pinBoard, .editBoard, .pickColor, .palette, .clips, .skip, .menu,
        .recordRegion, .recordWindow, .recordScreen, .pauseRecord, .stopRecord, .shelf, .focusMenu, .awake,
        .compress, .extract, .main, .theme, .scan, .clean
    ]
    static let all = actions + SidebarItem.allCases.map(Self.page) + [.toolFinder]

    var id: String {
        switch self {
        case .recordRegion: "record-region"
        case .recordWindow: "record-window"
        case .recordScreen: "record-screen"
        case .pauseRecord: "pause-record"
        case .stopRecord: "stop-record"
        case .shelf: "menu-shelf"
        case .focusMenu: "focus-menu"
        case .awake: "keep-awake"
        case .main: "open"
        case .clips: "clips"
        case .skip: "skip"
        case .capture: "region"
        case .screen: "screen"
        case .window: "window"
        case .captureApp: "capture-app"
        case .ocr: "ocr"
        case .translate: "translate"
        case .annotate: "annotate"
        case .direct: "direct"
        case .palette: "palette"
        case .pickColor: "color"
        case .editBoard: "edit-board"
        case .pinBoard: "pin-board"
        case .pin: "pin"
        case .menu: "divider"
        case .theme: "theme"
        case .compress: "compress"
        case .extract: "extract"
        case .toolFinder: "tool-finder"
        case .scan: "scan"
        case .clean: "clean"
        case .page(let page): "page." + page.deepLinkID
        }
    }

    var title: String {
        switch self {
        case .recordRegion: L10n.tr("区域录屏", "Record selection")
        case .recordWindow: L10n.tr("窗口录屏", "Record window")
        case .recordScreen: L10n.tr("全屏录制", "Record display")
        case .pauseRecord: L10n.tr("暂停或继续录屏", "Pause or resume recording")
        case .stopRecord: L10n.tr("停止录屏", "Stop recording")
        case .shelf: L10n.tr("菜单栏聚合浮窗", "Menu bar shelf")
        case .focusMenu: MenuVisibility.native ? L10n.tr("菜单栏收藏", "Menu bar favorites") : L10n.tr("切换菜单栏专注模式", "Toggle menu focus")
        case .awake: L10n.tr("切换保持唤醒", "Toggle keep awake")
        case .main: L10n.tr("打开 Mac Manager", "Open Mac Manager")
        case .clips: L10n.tr("剪贴板快捷面板", "Clipboard panel")
        case .skip: L10n.tr("跳过下次复制", "Skip next copy")
        case .capture: L10n.tr("区域截图", "Capture selection")
        case .screen: L10n.tr("全屏截图", "Capture screen")
        case .window: L10n.tr("窗口截图", "Capture window")
        case .captureApp: L10n.tr("截取本应用窗口", "Capture Mac Manager window")
        case .ocr: L10n.tr("框选文字", "Recognize text")
        case .translate: L10n.tr("框选翻译", "Translate selection")
        case .annotate: L10n.tr("区域截图并标注", "Capture and annotate")
        case .direct: L10n.tr("直接区域截图", "Quick selection")
        case .palette: L10n.tr("框选提取配色", "Extract palette")
        case .pickColor: L10n.tr("屏幕取色", "Pick screen color")
        case .editBoard: L10n.tr("标注剪贴板图片", "Annotate clipboard image")
        case .pinBoard: L10n.tr("钉住剪贴板图片", "Pin clipboard image")
        case .pin: L10n.tr("截图贴到桌面", "Pin a screenshot")
        case .menu: MenuVisibility.native ? L10n.tr("管理菜单栏显示开关", "Manage menu bar switches") : L10n.tr("展开或收起菜单栏图标", "Toggle menu bar icons")
        case .theme: L10n.tr("切换深浅主题", "Toggle appearance")
        case .compress: L10n.tr("选择文件压缩", "Choose files to compress")
        case .extract: L10n.tr("选择压缩包解压", "Choose archives to extract")
        case .toolFinder: L10n.tr("搜索全部工具", "Find a tool")
        case .scan: L10n.tr("扫描", "Scan")
        case .clean: L10n.tr("清理所选项目", "Clean selected items")
        case .page(let page): page.title
        }
    }

    var icon: String {
        switch self {
        case .recordRegion: "video"
        case .recordWindow: "macwindow"
        case .recordScreen: "display"
        case .pauseRecord: "pause.circle"
        case .stopRecord: "stop.circle"
        case .shelf: "menubar.arrow.up.rectangle"
        case .focusMenu: MenuVisibility.native ? "star" : "moon"
        case .awake: "cup.and.saucer"
        case .main: "macwindow"
        case .clips: "doc.on.clipboard"
        case .skip: "eye.slash"
        case .capture: "viewfinder"
        case .screen: "display"
        case .window: "macwindow.on.rectangle"
        case .captureApp: "macwindow"
        case .ocr: "text.viewfinder"
        case .translate: "translate"
        case .annotate: "pencil.tip"
        case .direct: "bolt"
        case .palette: "swatchpalette"
        case .pickColor: "eyedropper"
        case .editBoard: "pencil.and.outline"
        case .pinBoard: "doc.on.clipboard"
        case .pin: "pin"
        case .menu: "menubar.rectangle"
        case .theme: "circle.lefthalf.filled"
        case .compress: "archivebox"
        case .extract: "doc.zipper"
        case .toolFinder: "rectangle.and.text.magnifyingglass"
        case .scan: "magnifyingglass"
        case .clean: "trash"
        case .page(let page): page.icon
        }
    }

    // Legacy preferences held only an on/off switch for five fixed hotkeys.
    var legacy: (number: Int, code: Int)? {
        switch self {
        case .clips: (1, kVK_ANSI_V)
        case .capture: (2, kVK_ANSI_S)
        case .menu: (3, kVK_ANSI_M)
        case .ocr: (4, kVK_ANSI_O)
        case .pin: (5, kVK_ANSI_P)
        default: nil
        }
    }

    var localOnly: Bool { self == .scan || self == .clean || self == .toolFinder }
    var canChangeScope: Bool {
        if case .page = self { return true }
        return false
    }

    var standard: ShortcutPreference {
        if self == .stopRecord {
            return .init(binding: .init(keyCode: UInt32(kVK_ANSI_S), modifiers: UInt32(controlKey | optionKey | cmdKey)),
                         enabled: true, global: true)
        }
        if let legacy {
            return .init(binding: .init(keyCode: UInt32(legacy.code), modifiers: UInt32(controlKey | optionKey)),
                         enabled: false, global: true)
        }
        let code: Int?
        switch self {
        case .page(.settings): code = kVK_ANSI_Comma
        case .toolFinder: code = kVK_ANSI_F
        case .scan: code = kVK_ANSI_R
        case .clean: code = kVK_ANSI_K
        case .page(let page):
            let digits = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5,
                          kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9]
            code = SidebarItem.keyboardShortcutItems.firstIndex(of: page).map { digits[$0] }
        default: code = nil
        }
        return .init(binding: code.map { .init(keyCode: UInt32($0), modifiers: UInt32(cmdKey)) },
                     enabled: code != nil, global: code == nil)
    }
}

struct ShortcutPreference: Codable, Equatable {
    var binding: ShortcutBinding?
    var enabled: Bool
    var global: Bool
}

@MainActor @Observable
final class ShortcutCenter {
    static let shared = ShortcutCenter()
    private static let preferenceKey = "desktop.shortcuts.v2"
    private var preferences: [String: ShortcutPreference] = [:]
    // Shortcut registrations outlive language changes. Keep causes, not rendered text.
    private enum ShortcutIssue: Equatable {
        case unavailable, globalOnly, reserved, conflict(DesktopShortcut)

        var message: String {
            switch self {
            case .unavailable:
                L10n.tr("快捷键已被占用，请尝试其他组合。", "Shortcut unavailable. Try another combination.")
            case .globalOnly:
                L10n.tr("此键位只支持全局快捷键。", "This key requires a global shortcut.")
            case .conflict(let other):
                L10n.format("与「\(other.title)」冲突，已保留原设置。", "Already used by \(other.title). Previous binding kept.")
            case .reserved:
                L10n.tr("此组合用于系统或常用编辑操作，请换一组按键。", "This shortcut is reserved by macOS or a standard editing command.")
            }
        }
    }

    private var issues: [DesktopShortcut: ShortcutIssue] = [:]
    func problem(for action: DesktopShortcut) -> String? { issues[action]?.message }
    private(set) var registered: Set<DesktopShortcut> = []
    @ObservationIgnored private var keys: [DesktopShortcut: EventHotKeyRef] = [:]
    @ObservationIgnored private var handler: EventHandlerRef?
    @ObservationIgnored private(set) weak var trackingMenu: NSMenu?
    @ObservationIgnored private var menuObserver: CFRunLoopObserver?
    @ObservationIgnored private var menuMonitor: Any?
    @ObservationIgnored private var inspectingMenuEvent = false
    private var recording: DesktopShortcut?
    private var stopNeeded = false

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.preferenceKey),
           let saved = try? JSONDecoder().decode([String: ShortcutPreference].self, from: data) {
            preferences = saved
            // Preserve existing assignments when adopting the new local shortcut.
            if saved[DesktopShortcut.toolFinder.id] == nil,
               saved.values.contains(where: { $0.enabled && $0.binding == DesktopShortcut.toolFinder.standard.binding }) {
                preferences[DesktopShortcut.toolFinder.id] = ShortcutPreference(binding: nil, enabled: false, global: false)
            }
        } else {
            for shortcut in DesktopShortcut.actions {
                guard let legacy = shortcut.legacy, UserDefaults.standard.bool(forKey: "globalShortcut.\(legacy.number)") else { continue }
                var preference = shortcut.standard
                preference.enabled = true
                preferences[shortcut.id] = preference
            }
        }
    }

    func preference(_ action: DesktopShortcut) -> ShortcutPreference {
        preferences[action.id] ?? action.standard
    }

    func active(_ action: DesktopShortcut) -> ShortcutBinding? {
        let value = preference(action)
        guard recording == nil, value.enabled, !value.global || registered.contains(action) else { return nil }
        return value.binding
    }

    func localKey(_ action: DesktopShortcut) -> KeyboardShortcut? {
        preference(action).global ? nil : active(action)?.keyboardShortcut
    }

    func hint(_ action: DesktopShortcut, label: String) -> String {
        guard let key = active(action) else { return label }
        return label + "  " + key.display
    }

    func start() {
        guard handler == nil else { return }
        var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var key = EventHotKeyID()
            guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                    nil, MemoryLayout<EventHotKeyID>.size, nil, &key) == noErr,
                  key.signature == 0x4D4D4752, DesktopShortcut.all.indices.contains(Int(key.id))
            else { return OSStatus(eventNotHandledErr) }
            let action = DesktopShortcut.all[Int(key.id)]
            Task { @MainActor in ShortcutCenter.shared.perform(action) }
            return noErr
        }, 1, &event, nil, &handler)
        if status == noErr { resume() }
    }

    // While AppKit tracks a status menu, it can consume Carbon hotkeys before
    // the application handler runs. Route only our registered capture keys
    // through the local tracking loop until this menu closes.
    private static let menuActions: [DesktopShortcut] = [
        .capture, .screen, .window, .annotate, .direct, .ocr, .translate, .pin, .palette,
        .captureApp, .pickColor, .recordRegion, .recordScreen, .recordWindow, .pauseRecord, .stopRecord
    ]

    func beginTracking(_ menu: NSMenu) {
        guard menuObserver == nil, recording == nil,
              Self.menuActions.contains(where: registered.contains) else { return }
        trackingMenu = menu
        for action in Self.menuActions {
            if let key = keys.removeValue(forKey: action) { UnregisterEventHotKey(key) }
        }

        // Menu tracking normally bypasses NSApplication.sendEvent. Peek
        // first so mouse movement and unmatched keys stay in their own queue.
        let observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeSources.rawValue,
                                                         true, 0) { [weak self] _, _ in
            MainActor.assumeIsolated {
                guard let self, self.trackingMenu != nil, !self.inspectingMenuEvent else { return }
                self.inspectingMenuEvent = true
                defer { self.inspectingMenuEvent = false }
                guard let event = NSApp.nextEvent(matching: .any, until: .distantPast,
                                                  inMode: .eventTracking, dequeue: false),
                      let action = self.menuAction(event),
                      let key = NSApp.nextEvent(matching: .keyDown, until: .distantPast,
                                                inMode: .eventTracking, dequeue: true) else { return }
                if !key.isARepeat { self.perform(action) }
            }
        }
        menuObserver = observer
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, CFRunLoopMode(RunLoop.Mode.eventTracking.rawValue as CFString))
        menuMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.trackingMenu != nil else { return event }
            return self.handlePanelShortcut(event) ? nil : event
        }
    }

    func endTracking(_ menu: NSMenu) {
        guard trackingMenu === menu else { return }
        trackingMenu = nil
        if let menuObserver { CFRunLoopObserverInvalidate(menuObserver) }
        menuObserver = nil
        if let menuMonitor { NSEvent.removeMonitor(menuMonitor) }
        menuMonitor = nil
        for action in Self.menuActions where registered.contains(action) && keys[action] == nil {
            guard let binding = active(action), install(action, binding: binding) else {
                registered.remove(action)
                issues[action] = .unavailable
                continue
            }
        }
    }

    private func menuAction(_ event: NSEvent) -> DesktopShortcut? {
        guard event.type == .keyDown, recording == nil else { return nil }
        let binding = ShortcutBinding(keyCode: UInt32(event.keyCode),
                                      modifiers: ShortcutBinding.carbonModifiers(event.modifierFlags))
        return Self.menuActions.first { registered.contains($0) && active($0) == binding }
    }

    func handlePanelShortcut(_ event: NSEvent) -> Bool {
        guard let action = menuAction(event) else { return false }
        if !event.isARepeat { perform(action) }
        return true
    }

    func record(_ action: DesktopShortcut, active: Bool) {
        if active {
            if recording == nil { for key in registered { unregister(key) } }
            recording = action
            issues[action] = nil
        } else if recording == action {
            recording = nil
            resume()
        }
    }

    func assign(_ binding: ShortcutBinding?, to action: DesktopShortcut) {
        var value = preference(action)
        value.binding = binding
        value.enabled = binding != nil
        update(action, value)
    }

    func update(_ action: DesktopShortcut, _ value: ShortcutPreference) {
        issues[action] = nil
        if value.enabled {
            guard let binding = value.binding, binding.isValid, !(action.localOnly && value.global) else { return }
            if !value.global && binding.keyboardShortcut == nil {
                issues[action] = .globalOnly
                return
            }
            if let other = DesktopShortcut.all.first(where: { $0 != action && preference($0).enabled && preference($0).binding == binding }) {
                issues[action] = .conflict(other)
                return
            }
            guard !Self.reserved(binding) else {
                issues[action] = .reserved
                return
            }
        }
        // Acquire the new key before releasing the old one. A failed change
        // must not disable the working combination or change its saved state.
        if value.global, value.enabled, let binding = value.binding, recording == nil {
            if !(registered.contains(action) && preference(action).binding == binding) {
                guard install(action, binding: binding) else { issues[action] = .unavailable; return }
            }
        } else {
            unregister(action)
        }
        if action == .stopRecord && !stopNeeded { unregister(action) }
        preferences[action.id] = value
        if let data = try? JSONEncoder().encode(preferences) {
            UserDefaults.standard.set(data, forKey: Self.preferenceKey)
        }
    }

    private static func reserved(_ binding: ShortcutBinding) -> Bool {
        if binding.modifiers == UInt32(cmdKey),
           [kVK_ANSI_A, kVK_ANSI_C, kVK_ANSI_X, kVK_ANSI_V, kVK_ANSI_Z, kVK_ANSI_Q,
            kVK_ANSI_W, kVK_ANSI_M, kVK_ANSI_H, kVK_Tab, kVK_Space].contains(Int(binding.keyCode)) { return true }
        var list: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&list) == noErr,
              let entries = list?.takeRetainedValue() as? [[String: Any]] else { return false }
        return entries.contains {
            $0["kHISymbolicHotKeyEnabled"] as? Bool == true &&
            $0["kHISymbolicHotKeyCode"] as? UInt32 == binding.keyCode &&
            $0["kHISymbolicHotKeyModifiers"] as? UInt32 == binding.modifiers
        }
    }

    // A stop key should never consume another app's shortcut while idle.
    func enableRecordingStop(_ enabled: Bool) {
        stopNeeded = enabled
        guard enabled else { unregister(.stopRecord); return }
        let value = preference(.stopRecord)
        guard recording == nil, value.enabled, value.global, let binding = value.binding else { return }
        guard binding.isValid, !Self.reserved(binding), install(.stopRecord, binding: binding) else {
            issues[.stopRecord] = .unavailable
            return
        }
        issues[.stopRecord] = nil
    }

    private func resume() {
        for action in DesktopShortcut.all where action != .stopRecord {
            let value = preference(action)
            guard value.global, value.enabled, let binding = value.binding, binding.isValid else { continue }
            if !install(action, binding: binding) { issues[action] = .unavailable }
            else if issues[action] == .unavailable { issues[action] = nil }
        }
        if stopNeeded { enableRecordingStop(true) }
    }

    private func install(_ action: DesktopShortcut, binding: ShortcutBinding) -> Bool {
        guard handler != nil, let index = DesktopShortcut.all.firstIndex(of: action) else { return false }
        var key: EventHotKeyRef?
        guard RegisterEventHotKey(binding.keyCode, binding.modifiers,
                                  EventHotKeyID(signature: 0x4D4D4752, id: UInt32(index)),
                                  GetApplicationEventTarget(), 0, &key) == noErr, let key else { return false }
        unregister(action)
        keys[action] = key
        registered.insert(action)
        return true
    }

    private func unregister(_ action: DesktopShortcut) {
        if let key = keys.removeValue(forKey: action) { UnregisterEventHotKey(key) }
        registered.remove(action)
    }

    private func perform(_ action: DesktopShortcut) {
        guard registered.contains(action), recording == nil else { return }
        switch action {
        case .capture, .screen, .window, .annotate, .direct, .ocr, .translate, .pin, .palette:
            break // Freeze the menu in the screenshot before ending tracking.
        default:
            trackingMenu?.cancelTrackingWithoutAnimation()
        }
        switch action {
        case .page(let item): ManagerStatus.shared.open(item)
        case .main: ManagerStatus.shared.open()
        case .clips: DesktopTools.shared.toggleClipboard()
        case .skip:
            if ClipHistory.shared.enabled { ClipHistory.shared.toggleSkipNext() }
            else { ManagerStatus.shared.open(.clips) }
        case .menu:
            if !MenuVisibility.native && DesktopTools.shared.enabled { DesktopTools.shared.toggle() }
            else { ManagerStatus.shared.open(.menuBar) }
        case .recordRegion: CaptureManager.shared.record(.region)
        case .recordWindow: CaptureManager.shared.record(.window)
        case .recordScreen: CaptureManager.shared.record(.screen)
        case .pauseRecord: ScreenRecorder.shared.pauseOrResume()
        case .stopRecord: ScreenRecorder.shared.stop()
        case .shelf: MenuShelf.shared.toggle()
        case .focusMenu: DesktopTools.shared.toggleFocus()
        case .awake: KeepAwake.shared.toggle()
        case .screen: CaptureManager.shared.capture(.screen, fromShortcut: true)
        case .window: CaptureManager.shared.capture(.window, fromShortcut: true)
        case .captureApp: CaptureManager.shared.captureAppWindow()
        case .capture: CaptureManager.shared.capture(.region, fromShortcut: true)
        case .ocr: CaptureManager.shared.recognize(fromShortcut: true)
        case .translate: CaptureManager.shared.recognize(translate: true, fromShortcut: true)
        case .annotate: CaptureManager.shared.capture(.region, edit: true, fromShortcut: true)
        case .direct: CaptureManager.shared.capture(.region, edit: false, fromShortcut: true)
        case .palette: CaptureManager.shared.palette(fromShortcut: true)
        case .pickColor: CaptureColors.shared.pick()
        case .editBoard: CaptureManager.shared.editClipboard()
        case .pinBoard: CaptureManager.shared.pinClipboard()
        case .pin: CaptureManager.shared.pin(fromShortcut: true)
        case .theme:
            let dark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let mode: AppearanceMode = dark ? .light : .dark
            UserDefaults.standard.set(mode.rawValue, forKey: AppearanceManager.defaultsKey)
            AppearanceManager.apply(mode)
        case .compress, .extract: ManagerStatus.shared.chooseArchive?(action == .extract)
        case .scan, .clean, .toolFinder: break // Selection-specific commands are deliberately app-local.
        }
    }
}
