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

    func annotate(tool: MarkupTool?, recording: Bool = false) async throws -> (MarkupDocument, SelectionToolbar.Action, CaptureTarget) {
        let content = try await CapturePermission.shared.content()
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
        guard case let .edited(doc, action, area) = await choose(content, frames: frames, tool: tool, recording: recording) else {
            throw CancellationError()
        }
        return (doc, action, area)
    }

    func videoTarget(_ mode: CaptureMode) async throws -> CaptureTarget {
        if mode == .screen { return CaptureTarget(display: CGMainDisplayID()) }
        let content = try await CapturePermission.shared.content()
        guard case let .region(area) = await choose(content, windowOnly: mode == .window) else {
            throw CancellationError()
        }
        return area
    }

    func image(_ mode: CaptureMode = .region) async throws -> CGImage {
        if mode == .window { return try await CaptureWindowPicker().image() }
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
                        tool: MarkupTool? = nil, recording: Bool = false, windowOnly: Bool = false) async -> Result? {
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
                panel.isOpaque = false
                panel.backgroundColor = .clear
                panel.hasShadow = false
                panel.isRestorable = false
                panel.hidesOnDeactivate = false
                panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
                panel.level = .screenSaver
                let view = SelectionView(frame: NSRect(origin: .zero, size: screen.frame.size))
                view.frozen = frame
                view.windowOnly = windowOnly
                view.candidates = CaptureTarget.windows(content, on: number.uint32Value)
                panel.acceptsMouseMovedEvents = true
                view.finish = { [weak self, weak panel] rect, window in
                    guard let self, let rect, let panel else { self?.cancel(); return }
                    let target = CaptureTarget(display: number.uint32Value, rect: rect, window: window)
                    guard let frame else {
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
                panels.append(panel)
                panel.orderFrontRegardless()
                panel.makeFirstResponder(view)
                view.refreshHover()
            }
            guard let first = panels.first else { finish(nil); return }
            let focused = panels.first { $0.frame.contains(NSEvent.mouseLocation) } ?? first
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
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if let editor = contentView as? InlineSelection, !(firstResponder is NSTextView),
           editor.handle(event) { return true }
        return super.performKeyEquivalent(with: event)
    }

    override func keyDown(with event: NSEvent) {
        if let editor = contentView as? InlineSelection, !(firstResponder is NSTextView),
           editor.handle(event) { return }
        super.keyDown(with: event)
    }

    override func cancelOperation(_ sender: Any?) { contentView?.cancelOperation(sender) }
    override func rightMouseDown(with event: NSEvent) { cancelOperation(nil) }
    override var canBecomeKey: Bool { true }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

private final class SelectionView: NSView {
    var frozen: CGImage?
    var finish: ((CGRect?, CaptureTarget.Window?) -> Void)?
    var candidates: [CaptureTarget.Window] = []
    var windowOnly = false
    private let snap = CaptureStyle.snap
    private let tint = CaptureStyle.tint
    private var hover: CaptureTarget.Window?
    private var tracking: NSTrackingArea?
    private var dragged = false
    private var cycling = 0
    private var start: CGPoint?
    private var box = CGRect.zero

    override var acceptsFirstResponder: Bool { true }
    override var isFlipped: Bool { true }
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
        updateHover(convert(window.mouseLocationOutsideOfEventStream, from: nil), flags: NSEvent.modifierFlags)
    }

    private func updateHover(_ p: CGPoint, flags: NSEvent.ModifierFlags) {
        guard start == nil else { return }
        let snapping = windowOnly || (snap != flags.contains(.option))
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
        if start == nil { window?.makeKey(); mouseMoved(with: event) }
    }
    override func mouseExited(with event: NSEvent) {
        guard start == nil else { return }
        hover = nil
        box = .zero
        needsDisplay = true
    }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 49, start == nil { cycling += 1; refreshHover(); return }
        if event.keyCode == 36, hover != nil { finish?(box, hover); return }
        if event.keyCode == 53 { cancelOperation(nil); return }
        super.keyDown(with: event)
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeKey()
        let point = convert(event.locationInWindow, from: nil)
        updateHover(point, flags: event.modifierFlags)
        start = point
        dragged = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start else { return }
        let end = convert(event.locationInWindow, from: nil)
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
        NSColor.black.withAlphaComponent(0.34).setFill()
        let mask = NSBezierPath(rect: bounds)
        if !box.isEmpty { mask.append(NSBezierPath(rect: box)) }
        mask.windingRule = .evenOdd
        mask.fill()
        let help: String
        if box.isEmpty {
            help = windowOnly ? L10n.tr("点选窗口或在窗口内拖选 · Esc 取消", "Click a window or drag inside · Esc to cancel")
                : L10n.tr("拖动框选 · 点选窗口 · 空格切换 · Esc 取消", "Drag a region · Click a window · Space to cycle · Esc to cancel")
        } else {
            tint.setStroke()
            let border = NSBezierPath(rect: box.insetBy(dx: 1, dy: 1))
            border.lineWidth = 2
            border.stroke()
            let scale = window?.backingScaleFactor ?? 1
            let app = !dragged || windowOnly ? hover.map { String($0.app.prefix(28)) + "   " } ?? "" : ""
            help = app + "\(Int(box.width * scale)) × \(Int(box.height * scale))"
        }
        let text = NSAttributedString(string: help, attributes: [
            .font: NSFont.systemFont(ofSize: 13, weight: .medium), .foregroundColor: NSColor.white
        ])
        let size = text.size()
        let x = box.isEmpty ? bounds.midX - size.width / 2 : min(bounds.maxX - size.width - 18, box.minX + 16)
        let y = box.isEmpty ? bounds.midY : (box.minY > 44 ? box.minY - 32 : (box.maxY < bounds.maxY - 38 ? box.maxY + 12 : box.minY + 14))
        let label = NSRect(origin: CGPoint(x: x, y: y), size: size)
        NSColor.black.withAlphaComponent(0.78).setFill()
        NSBezierPath(roundedRect: label.insetBy(dx: -12, dy: -6), xRadius: 9, yRadius: 9).fill()
        text.draw(in: label)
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
