import AppKit
import SwiftUI
import CryptoKit
import MacCleanKit
@preconcurrency import ScreenCaptureKit

/// Accessibility objects stay on this worker. Never read menus, document
/// contents or a list of all windows. Only the status bar itself is queried.
private actor StatusReader {
    struct Item: Identifiable, Sendable {
        var id: String
        let key: String
        let identity: UUID
        var persistent = true
        let owner: pid_t
        let app: String
        let label: String
        let frame: CGRect
        let visible: Bool
        let movable: Bool
        let anchor: Bool
        let overflowExpanded: Bool?
        let liveActivity: Bool
    }

    // AX handles are only valid in this process. The UUID also changes when
    // the OS replaces a node without changing its name or screen position.
    private var nodes: [UUID: AXUIElement] = [:]
    private var sharedKeys = Set<String>()
    private func read(_ node: AXUIElement, _ key: String) -> AnyObject? {
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(node, key as CFString, &value)
        return value
    }

    private func rect(_ node: AXUIElement) -> CGRect? {
        var origin = CGPoint.zero, size = CGSize.zero
        guard let position = read(node, "AXPosition"), let extent = read(node, "AXSize"),
              CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(extent) == AXValueGetTypeID(),
              AXValueGetValue(position as! AXValue, .cgPoint, &origin),
              AXValueGetValue(extent as! AXValue, .cgSize, &size), size.width > 2, size.height > 2 else { return nil }
        return CGRect(origin: origin, size: size)
    }

    private func owner(_ node: AXUIElement) -> pid_t {
        var pid: pid_t = 0
        AXUIElementGetPid(node, &pid)
        return pid
    }

    // AX handles cross the main queue only for one synchronous operation.
    // The reader never accesses the handle until the main-thread call returns.
    private struct HitHandle: @unchecked Sendable {
        let element: AXUIElement
    }

    private func hit(_ point: CGPoint, root: AXUIElement) -> AXUIElement? {
        // A system-wide hit test can synchronously re-enter our own AppKit
        // windows. Keep this call on the main thread even when the scan
        // began before a selection panel was presented. All enumeration,
        // foreign AX attribute reads and bookkeeping remain on the worker.
        guard !Task.isCancelled else { return nil }
        let system = HitHandle(element: root)
        @MainActor func resolve() -> HitHandle? {
            guard !CaptureManager.shared.busy,
                  !NSApp.windows.contains(where: { $0 is SelectionPanel && $0.isVisible }) else { return nil }
            var value: AXUIElement?
            AXUIElementCopyElementAtPosition(system.element, Float(point.x), Float(point.y), &value)
            return value.map { HitHandle(element: $0) }
        }
        if Thread.isMainThread { return MainActor.assumeIsolated { resolve() }?.element }
        return DispatchQueue.main.sync { resolve() }?.element
    }

    private func overflowState(_ bundle: String, _ identifier: String?) -> Bool? {
        guard bundle == "com.apple.MenuBarAgent" else { return nil }
        switch identifier {
        case "menu-bar-overflow-indicator": return false
        case "menu-bar-overflow-indicator-expanded": return true
        default: return nil
        }
    }

    func inspect(_ strip: CGRect) -> [Item] {
        guard AXIsProcessTrusted() else { nodes.removeAll(); return [] }
        let root = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(root, 0.12)
        var elements = [AXUIElement]()
        var items = [Item]()
        var used = [UUID: AXUIElement]()
        var counts = [String: Int]()
        func add(_ element: AXUIElement, scanning: Bool) {
            guard !elements.contains(where: { CFEqual(element, $0) }),
                  let frame = rect(element), frame.width <= 480, frame.height <= 62 else { return }
            let pid = owner(element)
            guard let application = NSRunningApplication(processIdentifier: pid), !application.isTerminated else { return }
            let app = application.localizedName ?? application.bundleIdentifier ?? "macOS"
            let bundle = application.bundleIdentifier ?? app
            let role = read(element, "AXRole") as? String
            let subrole = read(element, "AXSubrole") as? String
            guard !scanning || subrole == "AXMenuExtra" || subrole == "AXLiveActivity" ||
                    ((role == "AXButton" || role == "AXMenuBarItem") &&
                     (["com.apple.controlcenter", "com.apple.systemuiserver"].contains(bundle) ||
                      overflowState(bundle, read(element, "AXIdentifier") as? String) != nil)) else { return }
            let center = CGPoint(x: frame.midX, y: frame.midY)
            let onBar = strip.contains(center)
            if scanning && !onBar { return }
            // Hosted status items may have both an AXGroup and a child button.
            guard !items.contains(where: { $0.owner == pid && abs($0.frame.midX - center.x) < 4 && abs($0.frame.midY-center.y) < 4 }) else { return }
            let actual = onBar ? hit(center, root: root) : nil
            // Control Center owns several status items. A matching process
            // alone does not mean the hit landed on the same item.
            let visible = onBar && actual.map { hit in
                if CFEqual(hit, element) { return true }
                guard owner(hit) == pid, let found = rect(hit),
                      abs(found.midX - frame.midX) <= 4, abs(found.midY - frame.midY) <= 4 else { return false }
                if let a = read(hit, "AXIdentifier") as? String, !a.isEmpty,
                   let b = read(element, "AXIdentifier") as? String, !b.isEmpty, a != b,
                   role != "AXGroup" { return false }
                return true
            } == true
            let node = visible ? actual ?? element : element
            let label = ["AXDescription", "AXTitle", "AXHelp"].compactMap { read(node, $0) as? String }
                .first { !$0.isEmpty }.map { String($0.prefix(72)) } ?? app
            let identifier = [node, element].compactMap { read($0, "AXIdentifier") as? String }
                .first(where: { !$0.isEmpty }) ?? "item"
            let overflow = overflowState(bundle, identifier)
            let key = bundle + "." + (overflow == nil ? identifier : "menu-bar-overflow-indicator")
            let token = nodes.first(where: { CFEqual($0.value, node) })?.key ?? UUID()
            counts[key, default: 0] += 1
            elements.append(element)
            used[token] = node
            let fixed = ["clock", "controlcenter", "bentobox", "audiovideo"]
            let tag = identifier.lowercased()
            let activity = subrole == "AXLiveActivity" || tag.hasPrefix("live-activity")
            let anchor = visible && !activity && overflow == nil && !fixed.contains { tag == $0 || tag.hasSuffix("." + $0) }
                && bundle != "com.apple.screencaptureui" && frame.width < 160
            let movable = anchor && (subrole == "AXMenuExtra" || role == "AXMenuBarItem" || role == "AXGroup")
            items.append(Item(id: key + ".0", key: key, identity: token, owner: pid, app: app, label: label,
                              frame: frame, visible: visible, movable: movable, anchor: anchor,
                              overflowExpanded: overflow, liveActivity: activity))
        }

        let apps = NSWorkspace.shared.runningApplications.filter {
            $0.bundleURL?.pathExtension == "app" && !$0.isTerminated && $0.processIdentifier != getpid()
        }
        for app in apps {
            if Task.isCancelled { return [] }
            let ax = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(ax, 0.065)
            guard let bar = read(ax, "AXExtrasMenuBar"), CFGetTypeID(bar) == AXUIElementGetTypeID(),
                  let children = read(bar as! AXUIElement, "AXChildren") as? [AXUIElement] else { continue }
            for child in children { add(child, scanning: false) }
        }
        // System-hosted buttons on recent macOS versions are not always in the
        // owning app's AXExtrasMenuBar. Check the actual hit targets as well.
        var seen = Set<AXUIElement>()
        for x in stride(from: strip.maxX-5, through: strip.minX+4, by: -10) {
            if Task.isCancelled { return [] }
            if let node = hit(CGPoint(x: x, y: strip.midY), root: root), seen.insert(node).inserted {
                add(node, scanning: true)
            }
        }
        // Never assign favorites by discovery order. Some hosts reuse a
        // generic AX identifier for several icons, including live counters.
        sharedKeys.formUnion(counts.filter { $0.value > 1 }.keys)
        for i in items.indices where sharedKeys.contains(items[i].key) {
            let name = items[i].label.lowercased().filter { $0.isLetter }
            let discriminator = SHA256.hash(data: Data(name.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
            items[i].id = items[i].key + ".name." + discriminator
        }
        let grouped = Dictionary(grouping: items, by: \.id)
        for i in items.indices where (grouped[items[i].id]?.count ?? 0) > 1 {
            items[i].persistent = false
            items[i].id = items[i].identity.uuidString
        }
        nodes = used
        return items.sorted { $0.frame.minX < $1.frame.minX }
    }

    enum MoveResult { case changed, denied, delivered, busy }

    // Both mouse endpoints must still identify the exact extras from the
    // user's preview. Do not post a click to stale coordinates or retry a drag.
    func move(_ item: Item, relativeTo anchor: Item, after: Bool, in band: CGRect) async -> MoveResult {
        guard AXIsProcessTrusted(), CGPreflightPostEventAccess() else { return .denied }
        guard item.visible, anchor.visible, item.movable, anchor.anchor, item.identity != anchor.identity else { return .changed }
        let root = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(root, 0.1)
        func current(_ item: Item) -> CGRect? {
            guard let n = nodes[item.identity], owner(n) == item.owner, let frame = rect(n),
                  abs(frame.midX-item.frame.midX) <= 2, abs(frame.midY-item.frame.midY) <= 2,
                  abs(frame.width-item.frame.width) <= 3, frame.width >= 8 else { return nil }
            let p = CGPoint(x: frame.midX, y: frame.midY)
            guard band.contains(p), let match = hit(p, root: root), CFEqual(match,n) else { return nil }
            return frame
        }
        guard let target = current(anchor), let from = current(item),
              abs(from.midY-target.midY) <= 5 else { return .changed }
        let start = CGPoint(x: from.midX, y: from.midY)
        let sign: CGFloat = after ? 1 : -1
        let end = CGPoint(x: target.midX + sign * target.width * 0.32, y: from.midY)
        guard band.contains(end), abs(end.x-start.x) > 8 else { return .changed }
        guard let original = CGEvent(source: nil)?.location,
              !CGEventSource.buttonState(.combinedSessionState, button: .left),
              !CGEventSource.buttonState(.combinedSessionState, button: .right),
              CGEventSource.flagsState(.combinedSessionState)
                .intersection([.maskControl, .maskShift, .maskAlternate]).isEmpty else { return .busy }

        // Preallocate the entire gesture, including mouse-up, before starting.
        // No synthetic keyboard events, no global tap, and no cursor hiding.
        let steps = max(8, min(22, Int(abs(end.x - start.x)/10)))
        func event(_ type: CGEventType, _ point: CGPoint) -> CGEvent? {
            let e = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)
            e?.flags = .maskCommand
            e?.setIntegerValueField(.mouseEventClickState, value: 1)
            return e
        }
        let drags = (1...steps).compactMap { i in
            event(.leftMouseDragged, CGPoint(x: start.x+(end.x-start.x)*CGFloat(i)/CGFloat(steps), y: start.y))
        }
        guard drags.count == steps, let down = event(.leftMouseDown, start),
              let up = event(.leftMouseUp, end), !Task.isCancelled else { return .changed }
        down.post(tap: .cghidEventTap)
        try? await Task.sleep(for: .milliseconds(85))
        for drag in drags {
            drag.post(tap: .cghidEventTap)
            try? await Task.sleep(for: .milliseconds(15))
        }
        try? await Task.sleep(for: .milliseconds(50))
        up.post(tap: .cghidEventTap)
        try? await Task.sleep(for: .milliseconds(35))
        if let now = CGEvent(source: nil)?.location, abs(now.x-end.x) < 5, abs(now.y-end.y) < 5 {
            CGWarpMouseCursorPosition(original)
        }
        return .delivered
    }

    enum PressResult { case accepted, changed, unavailable, unknown }

    func press(_ item: Item, afterReveal: Bool) -> PressResult {
        guard AXIsProcessTrusted(), let node = nodes[item.identity], owner(node) == item.owner,
              let frame = rect(node) else { return .changed }
        if !afterReveal && (abs(frame.midX-item.frame.midX) > 4 || abs(frame.midY-item.frame.midY) > 4) { return .changed }
        if let expected = item.overflowExpanded,
           overflowState("com.apple.MenuBarAgent", read(node, "AXIdentifier") as? String) != expected { return .changed }
        if item.visible || afterReveal {
            // Recheck after the shelf closes. An application can have multiple
            // neighboring icons, so checking only its PID isn't sufficient.
            let root = AXUIElementCreateSystemWide()
            AXUIElementSetMessagingTimeout(root, 0.18)
            guard let target = hit(CGPoint(x: frame.midX, y: frame.midY), root: root),
                  owner(target) == item.owner, CFEqual(target, node) else { return .changed }
        }
        AXUIElementSetMessagingTimeout(node, 0.7)
        var actions: CFArray?
        guard AXUIElementCopyActionNames(node, &actions) == .success,
              let names = actions as? [String],
              let action = ["AXPress", "AXShowMenu"].first(where: { names.contains($0) }) else { return .unavailable }
        switch AXUIElementPerformAction(node, action as CFString) {
        case .success: return .accepted
        case .cannotComplete: return .unknown
        default: return .unavailable
        }
    }
}

struct ShelfItem: Identifiable {
    fileprivate let entry: StatusReader.Item
    let icon: NSImage?
    var id: String { entry.id }
    var name: String { entry.label }
    var canOrganize: Bool { entry.persistent }
    var isHosted: Bool { entry.key.hasPrefix("com.apple.MenuBarAgent.") }
    var systemID: String? {
        guard ["com.apple.MenuBarAgent.", "com.apple.controlcenter.", "com.apple.systemuiserver."].contains(where: { entry.key.hasPrefix($0) }),
              let start = entry.key.range(of: ".com.apple.menuextra.") else { return nil }
        return "controlcenter-" + String(entry.key[start.upperBound...]) + "-id"
    }
    var detail: String { entry.app }
    var visible: Bool { entry.visible }
    var movable: Bool { entry.movable }
    var anchor: Bool { entry.anchor }
    var overflowExpanded: Bool? { entry.overflowExpanded }
    var liveActivity: Bool { entry.liveActivity }
    var frame: CGRect { entry.frame }
}

/// A real menu extra, never a bare screen coordinate or the system chevron.
struct ShelfDrop {
    let neighbor: ShelfItem
    let after: Bool
    var line: CGFloat { after ? neighbor.frame.maxX : neighbor.frame.minX }
}

private final class ShelfPanel: NSPanel {
    nonisolated override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { orderOut(nil) }
    override func resignKey() {
        super.resignKey()
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.isKeyWindow, self.attachedSheet == nil else { return }
            self.orderOut(nil)
        }
    }
    override func orderOut(_ sender: Any?) {
        super.orderOut(sender)
        contentView = nil
        MenuShelf.shared.observe(panel: false)
    }
}

@MainActor @Observable
final class MenuShelf {
    static let shared = MenuShelf()
    @ObservationIgnored private let reader = StatusReader()
    @ObservationIgnored private var panel: ShelfPanel?
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var pageVisible = false
    @ObservationIgnored private var floating = false
    @ObservationIgnored private var generation = UUID()
    private(set) var items = [ShelfItem]()
    private var previewItems = [ShelfItem]()
    private(set) var moving = false
    private(set) var strip: CGImage?
    private(set) var stripFrame = CGRect.zero
    private var displayBand = CGRect.zero
    var overflow: ShelfItem? { previewItems.first { $0.visible && $0.overflowExpanded != nil } }
    var popupIsOpen: Bool { floating }
    private(set) var loading = false
    private(set) var accessible = AXIsProcessTrusted()
    private(set) var lastUpdate: Date?
    private(set) var moveVerified = false
    private(set) var hint = "" { didSet { moveVerified = false } }
    private(set) var groups = UserDefaults.standard.stringArray(forKey: "shelf.groups") ?? []
    private var mapping = UserDefaults.standard.dictionary(forKey: "shelf.members") as? [String: String] ?? [:]
    private var favorites = UserDefaults.standard.stringArray(forKey: "shelf.favorites") ?? []
    // The main page and the transient shelf have separate search state.
    func filtered(query: String, group: String, onlyHidden: Bool) -> [ShelfItem] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let terms = needle.split(whereSeparator: \.isWhitespace).map(String.init)
        return items.filter { item in
            guard !onlyHidden || !item.visible,
                  group.isEmpty || (group == "*" ? pinned(item) : mapping[item.id] == group) else { return false }
            if terms.isEmpty { return true }
            let text = [item.name, item.detail, groupName(item) ?? ""].joined(separator: " ")
                .replacingOccurrences(of: "‑", with: "-")
            return terms.allSatisfy { text.localizedStandardContains($0.replacingOccurrences(of: "‑", with: "-")) }
        }.sorted { a, b in
            let f = favorites.firstIndex(of: a.id) ?? Int.max
            let g = favorites.firstIndex(of: b.id) ?? Int.max
            return f == g ? a.frame.minX < b.frame.minX : f < g
        }
    }
    func prioritize(_ item: ShelfItem) {
        guard item.canOrganize else { return }
        favorites.removeAll { $0 == item.id }
        favorites.insert(item.id, at: 0)
        UserDefaults.standard.set(favorites, forKey: "shelf.favorites")
    }
    func pinned(_ item: ShelfItem) -> Bool { favorites.contains(item.id) }
    func togglePin(_ item: ShelfItem) {
        guard item.canOrganize else { return }
        if pinned(item) { favorites.removeAll { $0 == item.id } }
        else { favorites.append(item.id) }
        UserDefaults.standard.set(favorites, forKey: "shelf.favorites")
    }
    func addGroup(_ name: String) {
        let label = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(20))
        guard !label.isEmpty, label != "*", !groups.contains(label) else { return }
        groups.append(label)
        UserDefaults.standard.set(groups, forKey: "shelf.groups")
    }
    func removeGroup(_ title: String) {
        groups.removeAll { $0 == title }
        mapping = mapping.filter { $0.value != title }
        UserDefaults.standard.set(groups, forKey: "shelf.groups")
        UserDefaults.standard.set(mapping, forKey: "shelf.members")
    }
    func assign(_ item: ShelfItem, to name: String?) {
        guard item.canOrganize else { return }
        mapping[item.id] = name
        UserDefaults.standard.set(mapping, forKey: "shelf.members")
    }
    func groupName(_ item: ShelfItem) -> String? { mapping[item.id] }

    func observe(page: Bool? = nil, panel: Bool? = nil) {
        if let page { pageVisible = page }
        if let panel { floating = panel }
        refresh()
    }

    func refresh() {
        loop?.cancel()
        generation = UUID()
        guard pageVisible || floating else {
            items = []
            previewItems = []
            strip = nil
            loading = false
            lastUpdate = nil
            return
        }
        let current = generation
        loop = Task {
            while !Task.isCancelled && current == generation {
                let shown = NSApp.windows.contains { $0.isVisible && !$0.isMiniaturized &&
                    !($0 is NSPanel) && $0.level == .normal && $0.occlusionState.contains(.visible) }
                if !moving, NSEvent.pressedMouseButtons == 0, !CaptureManager.shared.busy, floating || (pageVisible && shown) {
                    await load(current)
                }
                do { try await Task.sleep(for: .seconds(3)) } catch { return }
            }
        }
    }

    private func load(_ token: UUID) async {
        guard let screen = (floating ? panel?.screen : NSApp.mainWindow?.screen) ?? NSScreen.main,
              let id = (screen.deviceDescription[.init("NSScreenNumber")] as? NSNumber)?.uint32Value else { return }
        let bounds = CGDisplayBounds(id)
        let height = min(46, max(NSStatusBar.system.thickness, screen.safeAreaInsets.top))
        let width = bounds.width
        let band = CGRect(x: bounds.maxX-width, y: bounds.minY, width: width, height: height)
        let granted = AXIsProcessTrusted()
        loading = items.isEmpty
        let observed = granted ? await reader.inspect(band) : []
        guard generation == token, !Task.isCancelled else { return }
        guard !CaptureManager.shared.busy else { loading = false; return }
        let visibleLeft = observed.filter(\.visible).map(\.frame.minX).min()
        let left = max(band.minX, min(band.maxX - 480, (visibleLeft ?? band.midX) - 12))
        let region = CGRect(x: floor(left), y: band.minY, width: band.maxX-floor(left), height: height)
        var snapshot: CGImage?
        // Sample only the menu strip on screen while the page or shelf is open.
        // No disk cache, no permission prompts and no desktop-sized snapshots.
        if (!granted || visibleLeft != nil), CGPreflightScreenCaptureAccess(), NSMenu.menuBarVisible(),
           let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true),
           let display = content.displays.first(where: { $0.displayID == id }) {
            let filter = SCContentFilter(display: display, excludingWindows: [])
            let conf = SCStreamConfiguration()
            conf.sourceRect = region.offsetBy(dx: -bounds.minX, dy: -bounds.minY)
            conf.width = Int(region.width*CGFloat(filter.pointPixelScale))
            conf.height = Int(region.height*CGFloat(filter.pointPixelScale))
            conf.showsCursor = false
            snapshot = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: conf)
        }
        guard generation == token, !Task.isCancelled else { return }
        // Publish a single frame. Never crop a new screenshot with the
        // previous scan's coordinates after an app or status item moved.
        guard !moving, !CaptureManager.shared.busy, NSEvent.pressedMouseButtons == 0, CGDisplayBounds(id) == bounds else {
            loading = false
            return
        }
        var icons = [pid_t: NSImage]()
        previewItems = observed.map { entry in
            if !entry.visible || snapshot == nil, icons[entry.owner] == nil {
                icons[entry.owner] = NSRunningApplication(processIdentifier: entry.owner)?.icon
            }
            return ShelfItem(entry: entry, icon: icons[entry.owner])
        }
        items = previewItems.filter { $0.entry.owner != getpid() && $0.overflowExpanded == nil }
        accessible = granted
        strip = snapshot
        stripFrame = region
        displayBand = band
        loading = false
        lastUpdate = .now
    }

    func thumbnail(_ item: ShelfItem) -> CGImage? {
        guard let strip, item.visible, stripFrame.width > 0 else { return nil }
        let scale = CGFloat(strip.width) / stripFrame.width
        let r = item.frame.intersection(stripFrame)
        guard !r.isNull, r.width > 3 else { return nil }
        return strip.cropping(to: CGRect(x: (r.minX-stripFrame.minX)*scale,y: 0,width: r.width*scale,height: CGFloat(strip.height)))
    }

    func previewItem(x: CGFloat, width: CGFloat) -> ShelfItem? {
        guard width > 0, x >= 0, x <= width else { return nil }
        let absolute = stripFrame.minX + x / width * stripFrame.width
        return previewItems.first { $0.visible && absolute >= $0.frame.minX && absolute < $0.frame.maxX }
    }

    func toggleOverflow() {
        guard let arrow = overflow, let expanded = arrow.overflowExpanded, !moving,
              !CaptureManager.shared.busy, !MenuVisibility.shared.busy else { return }
        moving = true
        hint = ""
        let band = displayBand
        Task {
            defer { moving = false; refresh() }
            // Do not dismiss the shelf when expanding the system status area.
            // Expansion replaces the AX identifier and exposes additional items.
            _ = await reader.press(arrow.entry, afterReveal: false)
            for _ in 0..<3 {
                try? await Task.sleep(for: .milliseconds(180))
                let all = await reader.inspect(band)
                if all.contains(where: { $0.visible && $0.overflowExpanded == !expanded }) { return }
            }
            hint = L10n.tr("菜单栏状态已变化，请点击屏幕顶部的双箭头。", "Menu bar changed. Click the double arrow at the top of your screen.")
        }
    }

    func leftOfOverflow(_ item: ShelfItem) -> Bool {
        guard let arrow = overflow, arrow.overflowExpanded == true, item.visible else { return false }
        return item.frame.midX < arrow.frame.minX
    }

    // The chevron belongs to MenuBarAgent. Dropping on the boundary needs a
    // real, independently verified neighbor so it can't click the chevron.
    private func rightOfArrow(_ source: ShelfItem) -> ShelfDrop? {
        guard let arrow = overflow, let first = previewItems.first(where: {
            $0.anchor && $0.frame.midX > arrow.frame.maxX
        }), first.id != source.id else { return nil }
        // Inserting *before* the first visible item when crossing from the
        // hidden side can immediately overflow the same icon again.
        return ShelfDrop(neighbor: first, after: leftOfOverflow(source))
    }

    func previewDrop(_ source: ShelfItem, x: CGFloat, width: CGFloat) -> ShelfDrop? {
        guard source.movable, width > 0, x >= 0, x <= width else { return nil }
        let point = stripFrame.minX + x / width * stripFrame.width
        if let arrow = overflow, point >= arrow.frame.minX - 3, point <= arrow.frame.maxX + 5 {
            return rightOfArrow(source)
        }
        if let item = previewItem(x: x, width: width) {
            guard item.anchor, source.id != item.id else { return nil }
            let delta = point - item.frame.midX
            let after = abs(delta) <= item.frame.width * 0.2 ? source.frame.midX < item.frame.midX : delta > 0
            return ShelfDrop(neighbor: item, after: after)
        }
        // Gaps between icons are valid slots. Do not bridge the notch or
        // arbitrary empty desktop space to an unrelated icon.
        let edges = previewItems.filter { $0.anchor && $0.id != source.id }.flatMap {
            [ShelfDrop(neighbor: $0, after: false), ShelfDrop(neighbor: $0, after: true)]
        }
        guard let closest = edges.min(by: { abs($0.line - point) < abs($1.line - point) }),
              abs(closest.line - point) <= 12 else { return nil }
        return closest
    }

    func moveToRight(_ source: ShelfItem) {
        moveInPreview(source, to: rightOfArrow(source))
    }

    func moveInPreview(_ source: ShelfItem?, to drop: ShelfDrop?) {
        guard !moving, !CaptureManager.shared.busy, !MenuVisibility.shared.busy else { return }
        if let source, !source.movable {
            hint = source.liveActivity
                ? L10n.tr("这是系统实时活动，不能像普通菜单栏图标一样排序。", "Live Activities can't be reordered like status icons.")
                : L10n.tr("此控件的位置由系统管理。请选择普通应用图标。", "macOS manages this control. Choose an app icon.")
            return
        }
        guard let source, let drop, drop.neighbor.anchor, source.id != drop.neighbor.id else {
            hint = L10n.tr("请将图标拖到目标图标或相邻空隙。", "Drag the icon to another icon or the gap next to it.")
            return
        }
        let target = drop.neighbor
        let crossesRight = leftOfOverflow(source) && !leftOfOverflow(target)
        let crossesLeft = !leftOfOverflow(source) && leftOfOverflow(target)
        let low = min(source.frame.midX, target.frame.midX)
        let high = max(source.frame.midX, target.frame.midX)
        if !crossesLeft, !crossesRight, (source.frame.midX > target.frame.midX) == drop.after,
           !previewItems.contains(where: { $0.visible && $0.frame.midX > low && $0.frame.midX < high }) {
            hint = L10n.tr("图标已在这个位置。", "Already in this position.")
            return
        }
        moving = true
        hint = L10n.tr("正在调整菜单栏…", "Moving menu bar item…")
        let band = displayBand
        Task {
            defer {
                moving = false
                refresh()
            }
            switch await reader.move(source.entry, relativeTo: target.entry, after: drop.after, in: band) {
            case .denied:
                hint = L10n.tr("请允许 Mac Manager 使用辅助功能。", "Allow Accessibility for Mac Manager.")
            case .busy:
                hint = L10n.tr("请松开修饰键和鼠标后重试。", "Release mouse buttons and modifier keys, then try again.")
            case .changed:
                hint = L10n.tr("菜单栏位置已变化，请展开双箭头后重新拖动。", "Menu bar changed. Expand the double arrow and drag again.")
            case .delivered:
                // Re-read the whole bar, since a move can also shift the
                // visible boundary beyond the previous screenshot's bounds.
                for delay in [360, 260] {
                    try? await Task.sleep(for: .milliseconds(delay))
                    let actual = await reader.inspect(band)
                    func find(_ item: ShelfItem) -> StatusReader.Item? {
                        actual.first { $0.visible && $0.owner == item.entry.owner &&
                            ($0.identity == item.entry.identity || ($0.persistent && $0.id == item.id)) }
                    }
                    guard let a = find(source), abs(a.frame.midX - source.frame.midX) > 3 else { continue }
                    let boundary = actual.first { $0.visible && $0.overflowExpanded != nil }
                    if let boundary {
                        if crossesRight && a.frame.midX < boundary.frame.maxX { continue }
                        if crossesLeft && a.frame.midX > boundary.frame.minX { continue }
                    }
                    if let b = find(target) {
                        guard (a.frame.midX > b.frame.midX) == drop.after else { continue }
                    } else if !crossesRight || boundary == nil { continue }
                    hint = crossesRight ? L10n.tr("已移到双箭头右侧。", "Moved to the right of the double arrow.")
                        : L10n.tr("已确认菜单栏顺序更新。", "Menu bar order verified.")
                    moveVerified = true
                    return
                }
                hint = L10n.tr("未确认移动。请展开双箭头，按住 ⌘ 拖到更靠近时钟的位置。", "Move not confirmed. Expand the double arrow and Command-drag closer to the clock.")
            }
        }
    }

    func openFromPreview(x: CGFloat, width: CGFloat) {
        guard width > 0 else { return }
        guard accessible else { permissions(); return }
        guard !moving else { return }
        guard let item = previewItem(x: x, width: width) else {
            hint = L10n.tr("此位置没有可操作的图标，正在刷新。", "No actionable icon here. Refreshing.")
            refresh()
            return
        }
        if item.entry.owner == getpid() {
            hint = L10n.tr("可直接拖动 Mac Manager 的图标，单击屏幕顶部的原图标打开菜单。", "Drag this icon to move it. Click the original in the menu bar to open Mac Manager.")
            return
        }
        open(item)
    }

    func open(_ item: ShelfItem) {
        if item.overflowExpanded != nil { toggleOverflow(); return }
        guard !moving else { return }
        panel?.orderOut(nil)
        hint = ""
        let tools = DesktopTools.shared
        let expand = !item.visible && tools.collapsed
        if expand { tools.peek() }
        Task {
            if expand { try? await Task.sleep(for: .milliseconds(430)) }
            switch await reader.press(item.entry, afterReveal: expand) {
            case .accepted: return
            case .changed:
                hint = L10n.tr("图标位置已变化，已刷新。请重新选择。", "The icon moved. Select it again after refresh.")
                refresh()
            case .unknown:
                hint = L10n.tr("应用未确认点击，请检查菜单是否已打开。", "The app didn't confirm the click. Check whether its menu opened.")
            case .unavailable:
                hint = L10n.tr("此图标无法直接打开，请先在菜单栏展开。", "Reveal this icon in the menu bar to open it.")
            }
            if !pageVisible { ManagerStatus.shared.open(.menuBar) }
        }
    }

    func showFavorites() {
        if popupIsOpen { dismiss() }
        present(favoritesOnly: true)
    }

    func showIfHidden() { if !popupIsOpen { present() } }

    func toggle() {
        if popupIsOpen { dismiss() } else { present() }
    }

    private func present(favoritesOnly: Bool = false) {
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        guard let frame = screen?.visibleFrame else { return }
        let width = min(608, frame.width-20)
        let size = CGSize(width: width, height: min(360, frame.height-12))
        let prevOrigin = panel?.frame.origin
        let pop = panel ?? ShelfPanel(contentRect: CGRect(origin: .zero, size: size),
                                      styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        pop.isOpaque = false
        pop.backgroundColor = .clear
        pop.hasShadow = true
        pop.hidesOnDeactivate = false
        pop.isRestorable = false
        pop.level = .popUpMenu
        pop.identifier = CaptureManager.overlayID
        pop.collectionBehavior = [.fullScreenAuxiliary, .moveToActiveSpace]
        pop.contentView = NSHostingView(rootView: MenuShelfView(floating: true, favoritesOnly: favoritesOnly).frame(width: size.width,height: size.height))
        pop.setContentSize(size)
        let x = min(frame.maxX-width-8, max(frame.minX+8, NSEvent.mouseLocation.x-width/2))
        let previous = prevOrigin.map { NSRect(origin: $0, size: size) }
        if let previous, frame.contains(previous) {
            pop.setFrameOrigin(previous.origin)
        } else {
            pop.setFrameOrigin(CGPoint(x: x, y: frame.maxY-size.height-7))
        }
        panel = pop
        hint = ""
        pop.makeKeyAndOrderFront(nil)
        observe(panel: true)
    }

    func dismiss() { panel?.orderOut(nil) }

    static var permissionName: String {
        if #available(macOS 27.3, *) {
            return L10n.tr("系统与 App 保护覆盖", "System & App Protection Override")
        }
        return L10n.tr("辅助功能", "Accessibility")
    }

    static var permissionGuide: String {
        if #available(macOS 27.3, *) {
            return L10n.tr("在“系统与 App 保护覆盖”中添加 Mac Manager。读取开关需要允许控制“系统设置”，操作图标需要相应应用的授权。",
                           "Add Mac Manager under System & App Protection Override. Allow System Settings for switches and each app whose icon you use.")
        }
        return L10n.tr("允许辅助功能后可识别、搜索和操作菜单栏图标。", "Allow Accessibility to identify, search and use status items.")
    }

    func permissions() {
        accessible = AXIsProcessTrusted()
        if !accessible {
            // Register the request only when the user asks. On macOS 27.3
            // this no longer guarantees that the Settings pane appears.
            _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        }
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    func screenPermissions() {
        let pane = "Privacy_ScreenCapture"
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?" + pane) {
            NSWorkspace.shared.open(url)
        }
    }
}
