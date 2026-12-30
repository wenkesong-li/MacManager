import AppKit
import MacCleanKit
import Observation

/// macOS 27 controls third-party items by application. An allowed app may be
/// closed or omit its status item, so these switches are separate from AX hits.
struct MenuSwitch: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let system: Bool
    let allowed: Bool
    let editable: Bool
}

private actor MenuSwitchReader {
    private typealias Node = AXUIElement
    private struct Row {
        let value: MenuSwitch
        let button: Node
        let label: Node?
    }

    private let panelTitles: Set<String> = ["菜单栏", "選單列", "Menu Bar", "Menüleiste"]
    private let sheetTitles: Set<String> = ["菜单栏控制", "選單列控制項", "Menu Bar Controls", "Menüleistensteuerungen"]
    private let done: Set<String> = ["完成", "Done", "Fertig"]
    private let controls: [String: String] = [
        "wifi": "Wi-Fi", "siri": "Siri", "spotlight": L10n.tr("聚焦", "Spotlight"),
        "bluetooth": L10n.tr("蓝牙", "Bluetooth"), "battery": L10n.tr("电池", "Battery"),
        "airdrop": L10n.tr("隔空投送", "AirDrop"), "focus": L10n.tr("专注模式", "Focus"),
        "screenMirroring": L10n.tr("屏幕镜像", "Screen Mirroring"), "display": L10n.tr("显示器", "Display"),
        "sound": L10n.tr("声音", "Sound"), "userSwitcher": L10n.tr("快速用户切换", "Fast User Switching"),
        "textInput": L10n.tr("输入法", "Input menu"), "timeMachine": L10n.tr("时间机器", "Time Machine"),
        "keyboardBrightness": L10n.tr("键盘亮度", "Keyboard brightness"), "vpn": "VPN",
        "weather": L10n.tr("天气", "Weather")
    ]

    private func read(_ node: Node, _ field: String) -> AnyObject? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(node, field as CFString, &value) == .success else { return nil }
        return value
    }

    private func role(_ node: Node) -> String { read(node, "AXRole") as? String ?? "" }
    private func title(_ node: Node) -> String {
        for key in ["AXDescription", "AXTitle"] {
            if let s = read(node, key) as? String, !s.isEmpty { return s }
        }
        return ""
    }
    private func children(_ node: Node) -> [Node] { read(node, "AXChildren") as? [Node] ?? [] }
    private func value(_ node: Node) -> Bool? {
        guard let n = (read(node, "AXValue") as? NSNumber)?.intValue, n == 0 || n == 1 else { return nil }
        return n == 1
    }

    private func window() -> Node? {
        guard AXIsProcessTrusted(), let settings = NSRunningApplication.runningApplications(
            withBundleIdentifier: "com.apple.systempreferences").first else { return nil }
        let ax = AXUIElementCreateApplication(settings.processIdentifier)
        AXUIElementSetMessagingTimeout(ax, 0.35)
        guard let main = read(ax, "AXMainWindow"), CFGetTypeID(main) == AXUIElementGetTypeID() else { return nil }
        let win = main as! Node
        guard let name = read(win, "AXTitle") as? String, panelTitles.contains(name) else { return nil }
        return win
    }

    // Stay inside the Menu Bar pane. Never search the Settings sidebar, other
    // panes or any unrelated dialog for a similarly named button.
    private func collect(_ root: Node, depth: Int = 0) -> [Node] {
        guard depth < 12 else { return [] }
        var list: [Node] = []
        for child in children(root) {
            switch role(child) {
            case "AXGroup", "AXSplitGroup", "AXScrollArea":
                list += collect(child, depth: depth + 1)
            case "AXHeading", "AXButton", "AXStaticText", "AXCheckBox":
                list.append(child)
            default: break
            }
        }
        return list
    }

    private func systemRows(_ nodes: [Node]) -> [Row] {
        nodes.compactMap { node in
            guard role(node) == "AXCheckBox", let key = read(node, "AXIdentifier") as? String,
                  key.hasPrefix("controlcenter-"), key.hasSuffix("-id"),
                  let name = controls[String(key.dropFirst(14).dropLast(3))], let on = value(node) else { return nil }
            return Row(value: MenuSwitch(id: key, name: name, system: true, allowed: on,
                editable: read(node, "AXEnabled") as? Bool == true), button: node, label: nil)
        }
    }

    private func appRows(_ nodes: [Node]) -> [Row] {
        guard nodes.contains(where: { role($0) == "AXHeading" && sheetTitles.contains(title($0)) }) else { return [] }
        let pairs: [(String, Node, Node)] = zip(nodes, nodes.dropFirst()).compactMap { label, box in
            guard role(label) == "AXStaticText", role(box) == "AXCheckBox",
                  let name = read(label, "AXValue") as? String, !name.isEmpty else { return nil }
            return (name, label, box)
        }
        let counts = Dictionary(grouping: pairs, by: { $0.0 })
        var seen = [String: Int]()
        return pairs.compactMap { name, label, node in
            guard let on = value(node) else { return nil }
            let index = seen[name, default: 0]
            seen[name] = index + 1
            let locked = name.lowercased().hasPrefix("mac manager") || counts[name]?.count != 1
            return Row(value: MenuSwitch(id: "app.\(index).\(name)", name: name, system: false,
                allowed: on, editable: !locked && read(node, "AXEnabled") as? Bool == true), button: node, label: label)
        }
    }

    private func press(_ node: Node) -> Bool {
        AXUIElementPerformAction(node, "AXPress" as CFString) == .success
    }

    private func change(_ requested: MenuSwitch, in rows: [Row], window win: Node) -> Bool {
        guard let row = rows.first(where: { $0.value.id == requested.id }),
              row.value == requested, requested.editable, let current = window(), CFEqual(current, win),
              value(row.button) == requested.allowed, read(row.button, "AXEnabled") as? Bool == true else { return false }
        if let label = row.label {
            guard read(label, "AXValue") as? String == requested.name else { return false }
        } else if read(row.button, "AXIdentifier") as? String != requested.id { return false }
        // A request can time out after the switch has changed. Never press twice.
        _ = press(row.button)
        return true
    }

    struct Result: Sendable {
        var switches: [MenuSwitch]
        var confirmed: Bool
        var complete: Bool
    }

    private func changed(_ request: MenuSwitch, rows: [Row]) -> Bool {
        rows.contains { $0.value.id == request.id && $0.value.name == request.name && $0.value.allowed != request.allowed }
    }

    func sync(change requested: MenuSwitch?) async -> Result? {
        var loaded: (Node, [Node], [Row])?
        for _ in 0..<32 {
            guard !Task.isCancelled, AXIsProcessTrusted() else { return nil }
            if let win = window() {
                let body = collect(win)
                let rows = systemRows(body)
                if !rows.isEmpty { loaded = (win, body, rows); break }
            }
            try? await Task.sleep(for: .milliseconds(120))
        }
        guard let (win, body, initial) = loaded else { return nil }
        var system = initial
        var sheet = children(win).first { role($0) == "AXSheet" }
        if let sheet, appRows(collect(sheet)).isEmpty { return nil }
        var confirmed = requested == nil
        // macOS can recreate checkboxes when the status strip moves. Look up
        // the identifier on a new tree rather than polling a stale button.
        if let requested, requested.system {
            guard sheet == nil else { return nil }
            if change(requested, in: system, window: win) {
                for _ in 0..<14 {
                    try? await Task.sleep(for: .milliseconds(100))
                    guard let current = window(), CFEqual(win, current) else { return nil }
                    let rows = systemRows(collect(current))
                    if !rows.isEmpty { system = rows }
                    if changed(requested, rows: rows) { confirmed = true; break }
                }
            }
        }
        // Return verified system rows even if the apps sheet is unavailable.
        let partial = Result(switches: system.map(\.value), confirmed: confirmed, complete: false)
        let existing = sheet != nil
        if !existing {
            let buttons = body.filter { node in
                guard role(node) == "AXButton" else { return false }
                return sheetTitles.contains(title(node).trimmingCharacters(in: CharacterSet(charactersIn: "….")))
            }
            guard buttons.count == 1, let current = window(), CFEqual(current, win),
                  !children(win).contains(where: { role($0) == "AXSheet" }), press(buttons[0]) else { return partial }
        }
        for _ in 0..<20 {
            try? await Task.sleep(for: .milliseconds(100))
            guard let current = window(), CFEqual(win, current) else { return partial }
            sheet = children(current).first { role($0) == "AXSheet" }
            guard let sheet else { continue }
            var nodes = collect(sheet)
            var apps = appRows(nodes)
            guard !apps.isEmpty else { continue }
            if let requested, !requested.system, change(requested, in: apps, window: win) {
                for _ in 0..<14 {
                    try? await Task.sleep(for: .milliseconds(100))
                    guard let current = window(), CFEqual(current, win),
                          let refreshed = children(current).first(where: { role($0) == "AXSheet" }) else { return partial }
                    nodes = collect(refreshed)
                    apps = appRows(nodes)
                    if changed(requested, rows: apps) { confirmed = true; break }
                }
            }
            if !existing, !apps.isEmpty,
               let finish = nodes.first(where: { role($0) == "AXButton" && done.contains(title($0)) }) {
                _ = press(finish)
            }
            return Result(switches: (apps + system).map(\.value), confirmed: confirmed, complete: !apps.isEmpty)
        }
        return partial
    }
}

@MainActor @Observable
final class MenuVisibility {
    static let shared = MenuVisibility()
    nonisolated static var native: Bool {
        if #available(macOS 27, *) { return true }
        return false
    }
    @ObservationIgnored private let reader = MenuSwitchReader()
    private(set) var rows: [MenuSwitch] = []
    var pending: MenuSwitch?
    func matching(_ item: ShelfItem) -> MenuSwitch? {
        if let id = item.systemID {
            return rows.first { $0.system && $0.id == id }
        }
        guard !item.isHosted else { return nil }
        let matching = rows.filter { !$0.system && $0.name == item.detail }
        return matching.count == 1 ? matching.first : nil
    }

    private(set) var busy = false
    private(set) var updated: Date?
    private(set) var message = ""
    private(set) var verified = false

    func openSettings() {
        if let link = URL(string: "x-apple.systempreferences:com.apple.ControlCenter-Settings.extension") {
            NSWorkspace.shared.open(link)
        }
    }

    func sync(change: MenuSwitch? = nil) {
        guard !busy else { return }
        guard AXIsProcessTrusted() else { MenuShelf.shared.permissions(); return }
        pending = nil
        busy = true
        message = ""
        verified = false
        openSettings()
        Task {
            defer { busy = false }
            guard let result = await reader.sync(change: change) else {
                rows = []
                updated = nil
                message = L10n.tr("未能读取系统开关。请确认允许控制“系统设置”，关闭其中的对话框后重新同步。", "Could not read switches. Close any Settings dialogs and sync again, or open Menu Bar Controls.")
                if NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.systempreferences" { NSApp.activate() }
                return
            }
            rows = result.switches
            updated = .now
            verified = result.confirmed
            if let change {
                message = verified ? (change.allowed ? L10n.format("已隐藏「\(change.name)」菜单栏图标", "Hid the \(change.name) menu bar icon") :
                    L10n.format("已允许「\(change.name)」在菜单栏显示", "Allowed \(change.name) in the menu bar"))
                    : L10n.tr("状态已变化或系统未确认操作。已重新读取开关。", "The setting changed or macOS did not confirm the action. Refreshed.")
            }
            if !result.complete {
                if !message.isEmpty { message += " · " }
                message += L10n.tr("仅获取到系统开关，应用列表请重新同步。", "Only system controls are available. Sync again for apps.")
            }
            if NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.systempreferences" {
                NSApp.activate()
            }
            MenuShelf.shared.refresh()
        }
    }
}
