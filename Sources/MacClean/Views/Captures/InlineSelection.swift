import AppKit
import MacCleanKit
import SwiftUI

/// The toolbar and handles are siblings of the actual pixel canvas. Only the
/// document's bitmap can be copied, pinned, recognized or saved.
@MainActor
final class InlineSelection: NSView {
    typealias Action = SelectionToolbar.Action
    var complete: ((MarkupDocument, Action) -> Void)?

    private let frozen: CGImage
    private let document: MarkupDocument
    private let canvas: MarkupCanvas.Surface
    private let toolbar: NSHostingView<SelectionToolbar>
    private let tint = CaptureStyle.tint
    private let target: CaptureTarget?
    var selectedBox: CGRect { box }
    private var box: CGRect
    private var adjusting: (start: CGPoint, original: CGRect, edge: Edge)?
    private var toolbarHidden = false

    private struct Edge: OptionSet {
        let rawValue: Int
        static let left = Self(rawValue: 1)
        static let right = Self(rawValue: 2)
        static let top = Self(rawValue: 4)
        static let bottom = Self(rawValue: 8)
        static let new = Self(rawValue: 16)
    }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    init?(size: CGSize, frozen: CGImage, box: CGRect, tool: MarkupTool?, target: CaptureTarget? = nil, recording: Bool = false) {
        guard size.width > 0, size.height > 0,
              let image = frozen.cropping(to: Self.pixels(box, size: size, frame: frozen)) else { return nil }
        self.frozen = frozen
        self.box = box
        self.target = target
        let doc = MarkupDocument(image)
        if let tool { doc.select(tool) } else { doc.moving = true }
        doc.target = target
        doc.followWindow = target?.window != nil
        doc.recording = recording
        document = doc
        canvas = MarkupCanvas.Surface(doc)
        toolbar = NSHostingView(rootView: SelectionToolbar(document: doc) { _ in })
        super.init(frame: CGRect(origin: .zero, size: size))
        toolbar.sizingOptions = []
        toolbar.rootView = SelectionToolbar(document: doc) { [weak self] action in self?.perform(action) }
        addSubview(canvas)
        addSubview(toolbar)
        sync()
        observeCanvas()
    }

    required init?(coder: NSCoder) { nil }

    private static func pixels(_ rect: CGRect, size: CGSize, frame: CGImage) -> CGRect {
        let scaleX = CGFloat(frame.width) / size.width, scaleY = CGFloat(frame.height) / size.height
        let x = (rect.minX * scaleX).rounded(), y = (rect.minY * scaleY).rounded()
        return CGRect(x: x, y: y, width: (rect.maxX * scaleX).rounded()-x, height: (rect.maxY * scaleY).rounded()-y)
    }

    // Redraw only the unscaled canvas while dragging a stroke. Repositioning
    // controls and repainting the entire display on each pointer event is costly.
    private func observeCanvas() {
        withObservationTracking {
            _ = document.image
            _ = document.pending
            _ = document.draftText
        } onChange: { [weak self] in
            Task { @MainActor in self?.observeCanvas() }
        }
        canvas.needsDisplay = true
    }

    private func sync() {
        withObservationTracking {
            _ = document.tool
            positionToolbar()
        } onChange: { [weak self] in
            Task { @MainActor in self?.sync() }
        }
        canvas.frame = box
        canvas.needsDisplay = true
        toolbar.isHidden = toolbarHidden || adjusting != nil
        needsDisplay = true
        window?.invalidateCursorRects(for: self)
        window?.invalidateCursorRects(for: canvas)
    }

    private func positionToolbar() {
        let height = SelectionToolbar.barHeight(document)
        let width = SelectionToolbar.barWidth
        let scale = max(0.1, min(1, (bounds.width-20)/width))
        let w = width * scale, h = height * scale
        let x = min(max(10, box.midX-w/2), bounds.width-w-10)
        // Reserve the expanded height so the toolbar doesn't jump across
        // the selection when the user opens the pen controls.
        let gap: CGFloat = 11
        let available = max(86, height) * scale + gap + 10
        let y: CGFloat
        if bounds.maxY - box.maxY >= available { y = box.maxY + gap }
        else if box.minY >= available { y = box.minY - gap - h }
        else if bounds.maxY - box.maxY >= h + gap + 10 { y = box.maxY + gap }
        else if box.minY >= h + gap + 10 { y = box.minY - gap - h }
        else { y = bounds.maxY - h - 12 }
        toolbar.frame = CGRect(x: x.rounded(), y: y.rounded(), width: w, height: h)
        toolbar.bounds = CGRect(x: 0, y: 0, width: width, height: height)
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
        if document.moving { addCursorRect(box, cursor: .openHand) }
        if !toolbar.isHidden { addCursorRect(toolbar.frame, cursor: .arrow) }
        for (point, edge) in handles {
            let cursor: NSCursor = edge == .top || edge == .bottom ? .resizeUpDown :
                (edge == .left || edge == .right ? .resizeLeftRight : .crosshair)
            addCursorRect(CGRect(x: point.x-5, y: point.y-5, width: 10, height: 10), cursor: cursor)
        }
    }

    private var handles: [(CGPoint, Edge)] {
        [(CGPoint(x: box.minX, y: box.minY), [.top, .left]),
         (CGPoint(x: box.midX, y: box.minY), .top),
         (CGPoint(x: box.maxX, y: box.minY), [.top, .right]),
         (CGPoint(x: box.maxX, y: box.midY), .right),
         (CGPoint(x: box.maxX, y: box.maxY), [.bottom, .right]),
         (CGPoint(x: box.midX, y: box.maxY), .bottom),
         (CGPoint(x: box.minX, y: box.maxY), [.bottom, .left]),
         (CGPoint(x: box.minX, y: box.midY), .left)]
    }

    private func edge(at p: CGPoint) -> Edge {
        guard box.insetBy(dx: -6, dy: -6).contains(p) else { return [] }
        // Small selections must still have a usable center and allow drawing up to the edge.
        if !document.moving && box.contains(p) { return [] }
        var edges: Edge = []
        let dx = min(5, box.width/4), dy = min(5, box.height/4)
        if p.x <= box.minX + dx { edges.insert(.left) }
        else if p.x >= box.maxX - dx { edges.insert(.right) }
        if p.y <= box.minY + dy { edges.insert(.top) }
        else if p.y >= box.maxY - dy { edges.insert(.bottom) }
        return edges
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let target = super.hitTest(point)
        if target === canvas && (document.moving || document.recording) { return self }
        return target
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        window?.makeFirstResponder(self)
        guard toolbar.isHidden || !toolbar.frame.contains(p) else { return }
        if event.clickCount == 2 && box.contains(p) { perform(.done); return }
        document.finishText()
        var edge = edge(at: p)
        if edge.isEmpty && !box.contains(p) {
            guard document.strokes.isEmpty else { return }
            edge = .new
        }
        adjusting = (p, box, edge)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let drag = adjusting else { return }
        let p = convert(event.locationInWindow, from: nil)
        let dx = (p.x - drag.start.x).rounded(), dy = (p.y - drag.start.y).rounded()
        let old = drag.original, edge = drag.edge
        if edge == .new {
            let rect = CGRect(x: drag.start.x, y: drag.start.y, width: dx, height: dy).standardized.integral.intersection(bounds)
            guard rect.width >= 2, rect.height >= 2 else { return }
            box = rect
        } else if edge.isEmpty {
            box = old.offsetBy(dx: min(max(-old.minX, dx), bounds.maxX-old.maxX),
                               dy: min(max(-old.minY, dy), bounds.maxY-old.maxY))
        } else {
            let left = edge.contains(.left) ? max(0, min(old.minX+dx, old.maxX-2)) : old.minX
            let top = edge.contains(.top) ? max(0, min(old.minY+dy, old.maxY-2)) : old.minY
            let right = edge.contains(.right) ? min(bounds.maxX, max(old.maxX+dx, old.minX+2)) : old.maxX
            let bottom = edge.contains(.bottom) ? min(bounds.maxY, max(old.maxY+dy, old.minY+2)) : old.maxY
            box = CGRect(x: left, y: top, width: right-left, height: bottom-top)
        }
        toolbar.isHidden = true
        canvas.isHidden = true
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard let drag = adjusting else { return }
        mouseDragged(with: event)
        adjusting = nil
        canvas.isHidden = false
        if box != drag.original {
            let old = Self.pixels(drag.original, size: bounds.size, frame: frozen)
            let next = Self.pixels(box, size: bounds.size, frame: frozen)
            let offset = CGPoint(x: old.minX-next.minX, y: old.minY-next.minY)
            if let cropped = frozen.cropping(to: next), document.reframe(cropped, offset: offset) {
                var adjusted = target
                adjusted?.adjust(box)
                document.target = adjusted
                if adjusted?.window == nil { document.followWindow = false }
                document.message = ""
            } else { box = drag.original }
        }
        toolbar.isHidden = toolbarHidden
        canvas.frame = box
        positionToolbar()
        window?.invalidateCursorRects(for: self)
        needsDisplay = true
    }

    override func rightMouseDown(with event: NSEvent) { perform(.cancel) }
    override func cancelOperation(_ sender: Any?) { perform(.cancel) }

    private func perform(_ action: Action) {
        if action == .done && document.recording { perform(.record); return }
        if action == .record && (!document.strokes.isEmpty || document.pending != nil) { return }
        if action == .move {
            document.finishText()
            document.editingColor = false
            document.message = ""
            document.moving = true
            window?.makeFirstResponder(self)
            return
        }
        if action != .cancel {
            guard adjusting == nil else { return }
            document.finishText()
            if document.pending != nil { document.finish() }
        }
        complete?(document, action)
    }

    func handle(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
        if flags == .command || flags == [.command, .shift] {
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "z": flags.contains(.shift) ? document.redo() : document.undo()
            case "c": perform(.copy)
            case "s": perform(.save)
            case "p": perform(.pin)
            case "w": perform(.cancel)
            default: return false
            }
            return true
        }
        guard flags.isEmpty else { return false }
        switch event.keyCode {
        case 36, 76: perform(.done)
        case 53:
            if document.editingColor { document.editingColor = false }
            else { perform(.cancel) }
        case 48:
            guard !document.editingText, adjusting == nil else { return false }
            toolbarHidden.toggle()
            toolbar.isHidden = toolbarHidden
            window?.invalidateCursorRects(for: self)
            needsDisplay = true
        default: return false
        }
        return true
    }

    override func draw(_ dirtyRect: NSRect) {
        NSImage(cgImage: frozen, size: bounds.size).draw(in: bounds, from: .zero, operation: .copy,
            fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.none.rawValue])
        if canvas.isHidden, let original = adjusting?.original, !document.strokes.isEmpty {
            NSImage(cgImage: document.image, size: original.size).draw(in: original, from: .zero,
                operation: .copy, fraction: 1, respectFlipped: true, hints: nil)
        }
        NSColor.black.withAlphaComponent(0.34).setFill()
        let mask = NSBezierPath(rect: bounds)
        mask.append(NSBezierPath(rect: box))
        mask.windingRule = .evenOdd
        mask.fill()
        let blue = tint
        blue.setStroke()
        let border = NSBezierPath(rect: box.insetBy(dx: -0.75, dy: -0.75))
        border.lineWidth = 1.5
        border.stroke()
        for (point, _) in handles {
            let dot = NSBezierPath(roundedRect: CGRect(x: point.x-3.5, y: point.y-3.5, width: 7, height: 7),
                                   xRadius: 1.6, yRadius: 1.6)
            NSColor.white.setFill()
            dot.fill()
            dot.lineWidth = 1.5
            dot.stroke()
        }
        if !toolbar.isHidden {
            NSGraphicsContext.saveGraphicsState()
            let shadow = NSShadow()
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.36)
            shadow.shadowBlurRadius = 13
            shadow.shadowOffset = NSSize(width: 0, height: -3)
            shadow.set()
            NSColor.windowBackgroundColor.setFill()
            NSBezierPath(roundedRect: toolbar.frame, xRadius: 13, yRadius: 13).fill()
            NSGraphicsContext.restoreGraphicsState()
        }
        let pixels = Self.pixels(box, size: bounds.size, frame: frozen)
        let text = NSAttributedString(string: "\(Int(pixels.width)) × \(Int(pixels.height))", attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium), .foregroundColor: NSColor.white
        ])
        let size = text.size()
        let x = min(bounds.maxX-size.width-14, max(12, box.minX+6))
        let above = box.minY-30
        let y = above >= 6 ? above : box.maxY+12
        let label = CGRect(origin: CGPoint(x: x, y: y), size: size)
        let bubble = label.insetBy(dx: -9, dy: -5)
        guard bounds.contains(bubble), toolbar.isHidden || !bubble.intersects(toolbar.frame) else { return }
        NSColor.black.withAlphaComponent(0.78).setFill()
        NSBezierPath(roundedRect: bubble, xRadius: 7, yRadius: 7).fill()
        text.draw(in: label)
    }
}
