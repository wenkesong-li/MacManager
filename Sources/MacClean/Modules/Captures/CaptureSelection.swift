import AppKit
import MacCleanKit
@preconcurrency import ScreenCaptureKit

/// Direct mode captures just the final rectangle. Interactive mode freezes the
/// displays before drawing any overlays. Frames never leave this session.
@MainActor
final class CaptureSelection: NSObject {
    private enum Result {
        case region(CaptureTarget)
        case edited(MarkupDocument, SelectionToolbar.Action, CaptureTarget)
    }

    private var panels: [NSPanel] = []
    private var selection: CheckedContinuation<Result?, Never>?

    private weak var menu: NSMenu?
    private weak var popover: NSPanel?

    init(menu: NSMenu?, popover: NSPanel?) {
        self.menu = menu
        self.popover = popover
        super.init()
    }

    func dismissStatusMenu() {
        if let menu, ShortcutCenter.shared.trackingMenu === menu { menu.cancelTrackingWithoutAnimation() }
        menu = nil
        popover?.orderOut(nil)
        popover = nil
    }

    private func freezeDisplays(_ content: SCShareableContent) async throws -> [CGDirectDisplayID: CGImage] {
        var frames = [CGDirectDisplayID: CGImage]()
        for screen in NSScreen.screens {
            guard let id = (screen.deviceDescription[.init("NSScreenNumber")] as? NSNumber)?.uint32Value,
                  let display = content.displays.first(where: { $0.displayID == id }) else { continue }
            let filter = SCContentFilter(display: display, excludingWindows: [])
            frames[id] = try await Self.snapshot(filter)
        }
        guard !frames.isEmpty else {
            throw CaptureError(L10n.tr("未找到可用显示器。", "No display available."))
        }
        return frames
    }

    func annotate(tool: MarkupTool?, recording: Bool = false) async throws -> (MarkupDocument, SelectionToolbar.Action, CaptureTarget) {
        let content = try await CapturePermission.shared.content()
        let frames = try await freezeDisplays(content)
        if !recording { Task(priority: .utility) { await CaptureOCR.shared.prepare() } }
        guard case let .edited(doc, action, area) = await choose(content, frames: frames, tool: tool, recording: recording) else {
            throw CancellationError()
        }
        return (doc, action, area)
    }

    func appWindow(_ id: CGWindowID) async throws -> CGImage {
        guard ManagerStatus.shared.captureWindows.contains(where: { $0.windowNumber == Int(id) }) else {
            throw CaptureError(L10n.tr("窗口已关闭或已最小化。", "The window is closed or minimized."))
        }
        let content: SCShareableContent
        if #available(macOS 14.4, *) {
            content = try await SCShareableContent.currentProcess
        } else {
            content = try await CapturePermission.shared.content()
        }
        guard let window = content.windows.first(where: { $0.windowID == id && $0.isOnScreen }),
              ManagerStatus.shared.captureWindows.contains(where: { $0.windowNumber == Int(id) }) else {
            throw CaptureError(L10n.tr("未找到本应用窗口，请重试。", "App window unavailable. Try again."))
        }
        return try await Self.snapshot(SCContentFilter(desktopIndependentWindow: window))
    }

    func videoTarget(_ mode: CaptureMode) async throws -> CaptureTarget {
        if mode == .screen { return CaptureTarget(display: CGMainDisplayID()) }
        let content = try await CapturePermission.shared.content()
        guard case let .region(area) = await choose(content, recording: true, windowOnly: mode == .window) else {
            throw CancellationError()
        }
        return area
    }

    func image(_ mode: CaptureMode = .region) async throws -> CGImage {
        // A live re-capture after selection would lose the menu and could
        // expose unrelated content underneath it. Crop the frozen pixels.
        if menu != nil || popover != nil {
            defer { dismissStatusMenu() }
            let content = try await CapturePermission.shared.content()
            let frames = try await freezeDisplays(content)
            if mode == .screen {
                let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) }
                let id = (screen?.deviceDescription[.init("NSScreenNumber")] as? NSNumber)?.uint32Value
                guard let frame = frames[id ?? CGMainDisplayID()] else {
                    throw CaptureError(L10n.tr("显示器已断开，请重新框选。", "Display disconnected. Select an area again."))
                }
                return frame
            }
            guard case let .region(area) = await choose(content, frames: frames, windowOnly: mode == .window, edit: false),
                  let frame = frames[area.display], let rect = area.rect else { throw CancellationError() }
            let size = CGDisplayBounds(area.display).size
            let pixels = rect.applying(CGAffineTransform(scaleX: CGFloat(frame.width) / size.width,
                                                        y: CGFloat(frame.height) / size.height))
            guard let cropped = frame.cropping(to: pixels.integral) else {
                throw CaptureError(L10n.tr("无法截取所选窗口区域。", "Could not capture this window area."))
            }
            return cropped
        }
        if mode == .window {
            // Use the system picker when there is no reason to request broader
            // access. Our picker also exposes our own normal windows.
            guard !ManagerStatus.shared.captureWindows.isEmpty,
                  !CaptureManager.hideWindows, CapturePermission.shared.granted || CGPreflightScreenCaptureAccess()
            else { return try await CaptureWindowPicker().image() }
            let content = try await CapturePermission.shared.content()
            guard case let .region(selection) = await choose(content, windowOnly: true),
                  let target = selection.window else { throw CancellationError() }
            let refreshed = try await CapturePermission.shared.content()
            guard let window = refreshed.windows.first(where: {
                $0.windowID == target.id && $0.owningApplication?.processID == target.pid
            }) else { throw CaptureError(L10n.tr("所选窗口已关闭。", "Window no longer available.")) }
            let image = try await Self.snapshot(SCContentFilter(desktopIndependentWindow: window))
            guard let rect = selection.rect, rect != target.frame else { return image }
            let relative = rect.offsetBy(dx: -target.frame.minX, dy: -target.frame.minY)
            let pixels = relative.applying(CGAffineTransform(scaleX: CGFloat(image.width) / target.frame.width,
                                                             y: CGFloat(image.height) / target.frame.height))
            guard let cropped = image.cropping(to: pixels.integral) else {
                throw CaptureError(L10n.tr("无法截取所选窗口区域。", "Could not capture this window area."))
            }
            return cropped
        }
        let content = try await CapturePermission.shared.content()
        let displayID: CGDirectDisplayID
        let rect: CGRect?
        if mode == .region {
            guard case let .region(area) = await choose(content) else { throw CancellationError() }
            displayID = area.display
            rect = area.rect
            try await Task.sleep(for: .milliseconds(120))
        } else {
            displayID = CGMainDisplayID()
            rect = nil
        }
        guard let display = content.displays.first(where: { $0.displayID == displayID }) else {
            throw CaptureError(L10n.tr("显示器已断开，请重新框选。", "Display disconnected. Select an area again."))
        }
        return try await Self.snapshot(SCContentFilter(display: display, excludingWindows: []), rect: rect)
    }

    fileprivate static func snapshot(_ filter: SCContentFilter, rect: CGRect? = nil) async throws -> CGImage {
        let size = rect?.size ?? filter.contentRect.size
        guard size.width > 0, size.height > 0 else {
            throw CaptureError(L10n.tr("所选窗口或屏幕已不可用。", "The selected window or screen is no longer available."))
        }
        let config = SCStreamConfiguration()
        if let rect { config.sourceRect = rect }
        config.showsCursor = false
        config.ignoreShadowsSingleWindow = true
        let scale = CGFloat(filter.pointPixelScale)
        config.width = max(1, Int((size.width * scale).rounded()))
        config.height = max(1, Int((size.height * scale).rounded()))
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }

    private func choose(_ content: SCShareableContent, frames: [CGDirectDisplayID: CGImage] = [:],
                        tool: MarkupTool? = nil, recording: Bool = false, windowOnly: Bool = false,
                        edit: Bool = true) async -> Result? {
        let center = NotificationCenter.default
        let workspace = NSWorkspace.shared.notificationCenter
        defer {
            center.removeObserver(self)
            workspace.removeObserver(self)
        }
        return await withCheckedContinuation { continuation in
            selection = continuation
            for screen in NSScreen.screens {
                guard let number = screen.deviceDescription[.init("NSScreenNumber")] as? NSNumber else { continue }
                let frame = frames[number.uint32Value]
                guard frames.isEmpty || frame != nil else { continue }
                let panel = SelectionPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                                           backing: .buffered, defer: false)
                // Even a borderless panel gets a scale-and-bounce transition on macOS.
                // Keep the frozen desktop pixel-aligned from its very first frame.
                panel.animationBehavior = .none
                panel.isOpaque = false
                panel.backgroundColor = .clear
                panel.hasShadow = false
                panel.isRestorable = false
                panel.hidesOnDeactivate = false
                // A drag in the title/menu bar band belongs to the selection,
                // never to WindowServer's window moving or tiling gestures.
                panel.isMovable = false
                panel.isMovableByWindowBackground = false
                panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
                panel.level = .screenSaver
                panel.setFrame(screen.frame, display: false)
                let view = SelectionView(frame: NSRect(origin: .zero, size: screen.frame.size))
                view.frozen = frame
                view.windowOnly = windowOnly
                view.recording = recording
                view.candidates = CaptureTarget.windows(content, on: number.uint32Value,
                                                        includeMenu: menu != nil, popover: popover)
                panel.acceptsMouseMovedEvents = true
                view.finish = { [weak self, weak panel] rect, window in
                    guard let self, let rect, let panel else { self?.cancel(); return }
                    // Menu windows disappear when tracking ends. A subsequent
                    // switch to video should record the area, not a stale ID.
                    let target = CaptureTarget(display: number.uint32Value, rect: rect,
                                               window: window?.isTransient == true ? nil : window)
                    guard edit, let frame else {
                        self.finish(.region(target))
                        return
                    }
                    guard let editor = InlineSelection(size: panel.frame.size, frozen: frame, box: rect, tool: tool,
                                                       target: target, recording: recording)
                    else { self.cancel(); return }
                    editor.complete = { [weak self, weak editor] document, action in
                        guard let self, let editor else { return }
                        var area = target
                        area.adjust(editor.selectedBox)
                        if !document.followWindow { area.window = nil }
                        self.finish(action == .cancel ? nil : .edited(document, action, area))
                    }
                    self.panels.filter { $0 !== panel }.forEach { $0.orderOut(nil) }
                    panel.contentView = editor
                    panel.makeKey()
                    panel.makeFirstResponder(editor)
                }
                panel.contentView = view
                panel.makeFirstResponder(view)
                view.refreshHover()
                panel.displayIfNeeded()
                panels.append(panel)
            }
            guard let first = panels.first else { finish(nil); return }
            // Compute the initial highlight on every display before showing any mask.
            panels.forEach { $0.orderFrontRegardless() }
            dismissStatusMenu()
            // The top row is maxY (exclusive) in screen coordinates, but
            // minY (inclusive) in the flipped selection view.
            let pointer = NSEvent.mouseLocation
            let focused = panels.first { panel in
                guard let view = panel.contentView else { return false }
                return view.bounds.contains(view.convert(panel.convertPoint(fromScreen: pointer), from: nil))
            } ?? first
            focused.makeKey()
            center.addObserver(self, selector: #selector(cancel), name: NSApplication.didResignActiveNotification, object: nil)
            center.addObserver(self, selector: #selector(cancel), name: NSApplication.didChangeScreenParametersNotification, object: nil)
            workspace.addObserver(self, selector: #selector(cancel), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
            workspace.addObserver(self, selector: #selector(cancel), name: NSWorkspace.screensDidSleepNotification, object: nil)
        }
    }

    @objc private func cancel() { finish(nil) }

    private func finish(_ area: Result?) {
        guard let continuation = selection else { return }
        selection = nil
        panels.forEach { $0.orderOut(nil); $0.contentView = nil }
        panels.removeAll()
        continuation.resume(returning: area)
    }
}

final class SelectionPanel: NSPanel {
    override func sendEvent(_ event: NSEvent) {
        // The first row may miss normal view hit-testing at y == frame.height.
        // The picker owns the whole panel. Resume normal AppKit dispatch as
        // soon as it gives way to the editor and its interactive controls.
        if let picker = contentView as? SelectionView {
            switch event.type {
            case .leftMouseDown: picker.mouseDown(with: event); return
            case .leftMouseDragged: picker.mouseDragged(with: event); return
            case .leftMouseUp: picker.mouseUp(with: event); return
            default: break
            }
        }
        super.sendEvent(event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if let editor = contentView as? InlineSelection,
           MarkupCanvas.acceptsImageShortcut(event, responder: firstResponder),
           editor.handle(event) { return true }
        return super.performKeyEquivalent(with: event)
    }

    override func keyDown(with event: NSEvent) {
        if let editor = contentView as? InlineSelection,
           MarkupCanvas.acceptsImageShortcut(event, responder: firstResponder),
           editor.handle(event) { return }
        super.keyDown(with: event)
    }

    override func cancelOperation(_ sender: Any?) { contentView?.cancelOperation(sender) }
    override func rightMouseDown(with event: NSEvent) { cancelOperation(nil) }
    nonisolated override var canBecomeKey: Bool { true }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

private final class SelectionView: NSView {
    var frozen: CGImage?
    var finish: ((CGRect?, CaptureTarget.Window?) -> Void)?
    var candidates: [CaptureTarget.Window] = []
    var windowOnly = false
    var recording = false
    private let snap = CaptureStyle.snap
    private let tint = CaptureStyle.tint
    private var hover: CaptureTarget.Window?
    private var tracking: NSTrackingArea?
    private var dragged = false
    private var cycling = 0
    private var initialOptionHeld = NSEvent.modifierFlags.contains(.option)
    private var start: CGPoint?
    private var box = CGRect.zero

    override var acceptsFirstResponder: Bool { true }
    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }
    override func cancelOperation(_ sender: Any?) { finish?(nil, nil) }
    override func rightMouseDown(with event: NSEvent) { finish?(nil, nil) }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    func refreshHover() {
        guard let window, start == nil else { return }
        let point = window.convertPoint(fromScreen: NSEvent.mouseLocation)
        updateHover(convert(point, from: nil), flags: NSEvent.modifierFlags)
    }

    private func updateHover(_ p: CGPoint, flags: NSEvent.ModifierFlags) {
        guard start == nil else { return }
        // Releasing an Option-based shortcut must not toggle the highlight.
        let option = flags.contains(.option)
        if !option { initialOptionHeld = false }
        let snapping = windowOnly || (snap != (option && !initialOptionHeld))
        let matches = snapping && bounds.contains(p) ? candidates.filter { $0.frame.contains(p) } : []
        let hit = matches.isEmpty ? nil : matches[cycling % matches.count]
        guard hit?.id != hover?.id else { return }
        hover = hit
        box = hit?.frame.intersection(bounds) ?? .zero
        needsDisplay = true
    }

    override func flagsChanged(with event: NSEvent) { refreshHover() }
    override func mouseMoved(with event: NSEvent) {
        cycling = 0
        updateHover(convert(event.locationInWindow, from: nil), flags: event.modifierFlags)
    }
    override func mouseEntered(with event: NSEvent) {
        if start == nil { window?.makeKey(); mouseMoved(with: event); needsDisplay = true }
    }
    override func mouseExited(with event: NSEvent) {
        guard start == nil else { return }
        hover = nil
        box = .zero
        needsDisplay = true
    }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 49, start == nil { cycling += 1; refreshHover(); return }
        if event.keyCode == 36, start == nil, hover != nil { finish?(box, hover); return }
        if event.keyCode == 53 { cancelOperation(nil); return }
        super.keyDown(with: event)
    }

    private func dragPoint(_ event: NSEvent) -> CGPoint {
        let p = convert(event.locationInWindow, from: nil)
        return CGPoint(x: min(bounds.maxX, max(bounds.minX, p.x)),
                       y: min(bounds.maxY, max(bounds.minY, p.y)))
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeKey()
        let point = dragPoint(event)
        updateHover(point, flags: event.modifierFlags)
        start = point
        dragged = false
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start else { return }
        let end = dragPoint(event)
        guard dragged || hypot(end.x-start.x, end.y-start.y) > 3 else { return }
        dragged = true
        let rect = CGRect(x: start.x, y: start.y, width: end.x-start.x, height: end.y-start.y)
            .standardized.integral.intersection(bounds)
        box = windowOnly ? .zero : rect
        if windowOnly, let hover { box = rect.intersection(hover.frame) }
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard start != nil else { return }
        mouseDragged(with: event)
        start = nil
        guard box.width >= 2 && box.height >= 2 else {
            dragged = false
            hover = nil
            box = .zero
            refreshHover()
            needsDisplay = true
            return
        }
        finish?(box, dragged && !windowOnly ? nil : hover)
    }

    override func draw(_ dirtyRect: NSRect) {
        if let frozen {
            NSImage(cgImage: frozen, size: bounds.size).draw(in: bounds, from: .zero, operation: .copy,
                fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.none.rawValue])
        } else { bounds.fill(using: .clear) }
        NSColor.black.withAlphaComponent(0.42).setFill()
        let mask = NSBezierPath(rect: bounds)
        if !box.isEmpty { mask.append(NSBezierPath(rect: box)) }
        mask.windingRule = .evenOdd
        mask.fill()

        // A hovered window can cover the entire screen. Keep a visible veil
        // until the user actually selects it or starts a freehand rectangle.
        if !dragged, hover != nil, !box.isEmpty {
            NSColor.black.withAlphaComponent(0.19).setFill()
            box.fill()
        }
        if !box.isEmpty {
            tint.setStroke()
            let border = NSBezierPath(rect: box.insetBy(dx: 1, dy: 1))
            border.lineWidth = 2
            border.stroke()
        }
        let prompt = start == nil ? drawPrompt() : NSRect.zero
        guard !box.isEmpty else { return }
        let scale = window?.backingScaleFactor ?? 1
        let app = !dragged || windowOnly ? hover.map { String($0.app.prefix(28)) + "   " } ?? "" : ""
        let text = NSAttributedString(string: app + "\(Int(box.width * scale)) × \(Int(box.height * scale))", attributes: [
            .font: NSFont.systemFont(ofSize: 13, weight: .medium), .foregroundColor: NSColor.white
        ])
        let size = text.size()
        let x = max(14, min(bounds.maxX - size.width - 18, box.minX + 16))
        let y = box.minY > 44 ? box.minY - 32 : (box.maxY < bounds.maxY - 38 ? box.maxY + 12 : box.minY + 14)
        var label = NSRect(origin: CGPoint(x: x, y: y), size: size)
        if !prompt.isEmpty, prompt.intersects(label.insetBy(dx: -18, dy: -12)) {
            label.origin.y = prompt.maxY + 14
        }
        NSColor.black.withAlphaComponent(0.78).setFill()
        NSBezierPath(roundedRect: label.insetBy(dx: -12, dy: -6), xRadius: 9, yRadius: 9).fill()
        text.draw(in: label)
    }

    // Draw in the selection view so the hint is present on the first frame,
    // cannot intercept clicks, and never becomes part of the source bitmap.
    private func drawPrompt() -> NSRect {
        guard let window, bounds.contains(convert(window.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil))
        else { return .zero }
        let mode = recording ? L10n.tr("选择录屏范围", "Select recording area") : L10n.tr("截图模式", "Screenshot mode")
        let hint: String
        if windowOnly {
            hint = L10n.tr("单击窗口或在窗口内拖选", "Click a window or drag inside it")
        } else if hover != nil {
            hint = L10n.tr("单击选取窗口 · 拖动框选 · 空格切换", "Click window · Drag a region · Space to cycle")
        } else {
            hint = L10n.tr("拖动框选", "Drag to select a region")
        }
        let title = NSAttributedString(string: mode, attributes: [
            .font: NSFont.systemFont(ofSize: 14, weight: .semibold), .foregroundColor: NSColor.white
        ])
        let cancel = L10n.tr("Esc 取消", "Esc to cancel")
        let style: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13, weight: .medium),
            .foregroundColor: NSColor.white.withAlphaComponent(0.9)
        ]
        let full = NSAttributedString(string: hint + " · " + cancel, attributes: style)
        let base = title.size().width + 78
        let detail = base + full.size().width <= bounds.width - 24
            ? full : NSAttributedString(string: cancel, attributes: style)
        let width = ceil(base + detail.size().width)
        let top = (window.screen?.safeAreaInsets.top ?? 0) + 18
        let rect = NSRect(x: floor(bounds.midX - width / 2), y: top, width: width, height: 40)
        let plate = NSBezierPath(roundedRect: rect, xRadius: 14, yRadius: 14)
        NSColor(calibratedRed: 0.07, green: 0.09, blue: 0.14, alpha: 0.94).setFill()
        plate.fill()
        NSColor.white.withAlphaComponent(0.25).setStroke()
        plate.lineWidth = 1
        plate.stroke()
        let icon = NSImage(systemSymbolName: recording ? "video" : "viewfinder", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(paletteColors: [.init(calibratedRed: 0.39, green: 0.79, blue: 1, alpha: 1)]))
        icon?.draw(in: NSRect(x: rect.minX + 13, y: rect.midY - 10, width: 20, height: 20),
                   from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        title.draw(at: NSPoint(x: rect.minX + 40, y: floor(rect.midY - title.size().height / 2)))
        let divider = ceil(rect.minX + 52 + title.size().width)
        NSColor.white.withAlphaComponent(0.3).setFill()
        NSRect(x: divider, y: rect.midY - 7, width: 1, height: 14).fill()
        detail.draw(at: NSPoint(x: divider + 12, y: floor(rect.midY - detail.size().height / 2)))
        return rect
    }
}

/// The system picker grants access to the specific window the user selects.
/// This does not imply permission to capture the whole screen.
@MainActor
private final class CaptureWindowPicker: NSObject, SCContentSharingPickerObserver {
    private var selection: CheckedContinuation<SCContentFilter, Error>?

    func image() async throws -> CGImage {
        let picker = SCContentSharingPicker.shared
        let previous = picker.defaultConfiguration
        let active = picker.isActive
        var options = SCContentSharingPickerConfiguration()
        options.allowedPickerModes = [.singleWindow]
        options.allowsChangingSelectedContent = false
        picker.defaultConfiguration = options
        picker.add(self)
        picker.isActive = true
        defer {
            picker.remove(self)
            picker.defaultConfiguration = previous
            picker.isActive = active
        }
        let filter = try await withCheckedThrowingContinuation { continuation in
            selection = continuation
            picker.present(using: .window)
        }
        return try await CaptureSelection.snapshot(filter)
    }

    private func finish(_ result: sending Result<SCContentFilter, Error>) {
        let continuation = selection
        selection = nil
        continuation?.resume(with: result)
    }

    nonisolated func contentSharingPicker(_ picker: SCContentSharingPicker, didCancelFor stream: SCStream?) {
        Task { @MainActor in self.finish(.failure(CancellationError())) }
    }

    nonisolated func contentSharingPicker(_ picker: SCContentSharingPicker, didUpdateWith filter: SCContentFilter, for stream: SCStream?) {
        Task { @MainActor in self.finish(.success(filter)) }
    }

    nonisolated func contentSharingPickerStartDidFailWithError(_ error: Error) {
        Task { @MainActor in self.finish(.failure(error)) }
    }
}
