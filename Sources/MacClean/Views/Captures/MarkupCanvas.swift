import AppKit
import MacCleanKit
import SwiftUI

@MainActor @Observable
final class MarkupDocument {
    private var original: CGImage
    private(set) var image: CGImage
    private(set) var strokes: [MarkupStroke] = []
    private(set) var redoStack: [MarkupStroke] = []
    var target: CaptureTarget?
    var followWindow = false
    var recording = false
    var editingColor = false
    var moving = false
    var tool = MarkupTool.arrow
    var color = CaptureSwatch(hex: UserDefaults.standard.string(forKey: CaptureStyle.inkKey) ?? "") ?? CaptureSwatch.presets[0]
    func setInk(_ ink: CaptureSwatch) {
        color = ink
        if tool != .highlight && tool != .redact {
            UserDefaults.standard.set(ink.hex, forKey: CaptureStyle.inkKey)
        }
    }
    var weight: Double = 3
    var magnification: CGFloat = 1
    var pending: MarkupStroke?
    var draftText = ""
    var message = ""
    var saving = false
    var editingText: Bool { pending?.tool == .text }
    var dimensions: String { "\(image.width) × \(image.height)" }

    init(_ image: CGImage) {
        original = image
        self.image = image
    }

    func select(_ next: MarkupTool) {
        finishText()
        pending = nil
        message = ""
        moving = false
        editingColor = false
        if tool == .highlight || tool == .redact {
            color = CaptureSwatch(hex: UserDefaults.standard.string(forKey: CaptureStyle.inkKey) ?? "") ?? CaptureSwatch.presets[0]
        }
        tool = next
        if next == .redact { color = CaptureSwatch.presets[7] }
        if next == .highlight { color = CaptureSwatch.presets[2] }
    }

    func begin(at point: CGPoint, scale: CGFloat) {
        finishText()
        editingColor = false
        message = ""
        var mark = MarkupStroke(tool: tool, start: point, end: point, color: color,
                                width: max(1, weight/Double(scale)))
        switch tool {
        case .picker:
            if let chosen = CaptureSwatch.sample(image, at: point) { color = chosen }
            else { message = L10n.tr("所选像素透明", "Transparent pixel") }
        case .number:
            mark.text = String(strokes.lazy.filter { $0.tool == .number }.count + 1)
            commit(mark)
        case .text: draftText = ""; pending = mark
        case .pen: mark.points = [point]; pending = mark
        default: pending = mark
        }
    }

    func drag(to point: CGPoint) {
        guard pending != nil, !editingText else { return }
        pending?.end = point
        if tool == .pen, pending?.points.last != point { pending?.points.append(point) }
    }

    func finish() {
        guard let stroke = pending, !editingText else { return }
        pending = nil
        if stroke.tool == .pen || (stroke.tool == .arrow || stroke.tool == .line) && stroke.start != stroke.end ||
            (stroke.rect.width > 1 && stroke.rect.height > 1) { commit(stroke) }
    }

    func finishText() {
        guard var stroke = pending, editingText else { return }
        pending = nil
        stroke.text = draftText.trimmingCharacters(in: .whitespacesAndNewlines)
        draftText = ""
        if !stroke.text.isEmpty { commit(stroke) }
    }

    private func commit(_ stroke: MarkupStroke) {
        guard let output = stroke.rendered(on: image) else {
            message = L10n.tr("无法应用编辑，请缩小图片后重试。", "Unable to apply edit. Try a smaller image.")
            return
        }
        image = output
        strokes.append(stroke)
        redoStack.removeAll()
        if stroke.tool == .crop { magnification = 1 }
    }

    // Rebase the in-place annotations when adjusting the bounds. Strokes
    // stay over the same screen pixels, including undo and redo entries.
    func reframe(_ source: CGImage, offset: CGPoint) -> Bool {
        func shift(_ point: CGPoint) -> CGPoint {
            CGPoint(x: point.x + offset.x, y: point.y + offset.y)
        }
        func shifted(_ stroke: MarkupStroke) -> MarkupStroke {
            MarkupStroke(tool: stroke.tool, start: shift(stroke.start), end: shift(stroke.end),
                         color: stroke.color, width: stroke.width, points: stroke.points.map(shift), text: stroke.text)
        }
        let changes = strokes.map(shifted)
        var result = source
        for mark in changes {
            guard let next = autoreleasepool(invoking: { mark.rendered(on: result) }) else { return false }
            result = next
        }
        original = source
        strokes = changes
        redoStack = redoStack.map(shifted)
        image = result
        return true
    }

    func undo() {
        if pending != nil { pending = nil; draftText = ""; return }
        guard let last = strokes.last else { return }
        // Store commands, not one full-size bitmap per edit.
        var reverted = original
        for stroke in strokes.dropLast() {
            guard let output = autoreleasepool(invoking: { stroke.rendered(on: reverted) }) else { return }
            reverted = output
        }
        image = reverted
        redoStack.append(last)
        strokes.removeLast()
    }

    func redo() {
        guard let stroke = redoStack.last, let output = stroke.rendered(on: image) else { return }
        strokes.append(stroke)
        redoStack.removeLast()
        image = output
    }
}

/// An AppKit drawing surface keeps pointer positions independent of Retina
/// backing scale and SwiftUI layout. A stroke is rasterized once on mouse-up.
struct MarkupCanvas: NSViewRepresentable {
    let document: MarkupDocument

    func makeNSView(context: Context) -> Surface { Surface(document) }
    func updateNSView(_ view: Surface, context: Context) {
        _ = document.image
        _ = document.pending
        _ = document.draftText
        _ = document.tool
        view.needsDisplay = true
        view.window?.invalidateCursorRects(for: view)
    }

    final class Surface: NSView {
        private let doc: MarkupDocument
        private var pointer: CGPoint?
        private var tracking: NSTrackingArea?
        override var isFlipped: Bool { true }
        override var acceptsFirstResponder: Bool { true }
        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        private var scale: CGFloat { min(bounds.width/CGFloat(doc.image.width), bounds.height/CGFloat(doc.image.height)) }
        private var imageRect: CGRect {
            let w = CGFloat(doc.image.width) * scale, h = CGFloat(doc.image.height) * scale
            return CGRect(x: bounds.midX-w/2, y: bounds.midY-h/2, width: w, height: h)
        }

        init(_ document: MarkupDocument) {
            self.doc = document
            super.init(frame: .zero)
            setAccessibilityLabel(L10n.tr("截图标注画布", "Screenshot canvas"))
        }
        required init?(coder: NSCoder) { nil }

        override func resetCursorRects() {
            addCursorRect(imageRect, cursor: doc.moving ? .openHand : doc.tool == .text ? .iBeam : .crosshair)
        }
        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let tracking { removeTrackingArea(tracking) }
            let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                      owner: self, userInfo: nil)
            tracking = area
            addTrackingArea(area)
        }

        private func pixel(_ p: CGPoint) -> CGPoint {
            let r = imageRect
            return CGPoint(x: min(r.width, max(0, p.x-r.minX))/scale,
                           y: min(r.height, max(0, p.y-r.minY))/scale)
        }

        override func mouseMoved(with event: NSEvent) {
            guard !doc.moving, doc.tool == .picker else { return }
            let p = convert(event.locationInWindow, from: nil)
            pointer = imageRect.contains(p) ? p : nil
            needsDisplay = true
        }

        override func mouseExited(with event: NSEvent) { pointer = nil; needsDisplay = true }
        override func mouseDown(with event: NSEvent) {
            let p = convert(event.locationInWindow, from: nil)
            guard !doc.saving, imageRect.contains(p) else { return }
            window?.makeFirstResponder(self)
            doc.begin(at: pixel(p), scale: scale)
            needsDisplay = true
        }
        override func mouseDragged(with event: NSEvent) {
            guard !doc.saving, doc.pending != nil else { return }
            doc.drag(to: pixel(convert(event.locationInWindow, from: nil)))
            needsDisplay = true
        }
        override func mouseUp(with event: NSEvent) {
            guard !doc.saving, doc.pending != nil else { return }
            mouseDragged(with: event)
            doc.finish()
            needsDisplay = true
        }

        override func draw(_ dirtyRect: NSRect) {
            guard let ctx = NSGraphicsContext.current?.cgContext, scale > 0 else { return }
            let rect = imageRect
            ctx.saveGState()
            ctx.translateBy(x: rect.minX, y: rect.maxY)
            ctx.scaleBy(x: 1, y: -1)
            ctx.draw(doc.image, in: CGRect(origin: .zero, size: rect.size))
            ctx.restoreGState()
            if var stroke = doc.pending {
                ctx.saveGState()
                ctx.clip(to: rect)
                ctx.translateBy(x: rect.minX, y: rect.minY)
                ctx.scaleBy(x: scale, y: scale)
                if stroke.tool == .text { stroke.text = doc.draftText + "▏" }
                stroke.draw(ctx, source: doc.image)
                ctx.restoreGState()
            }
            if !doc.moving, doc.tool == .picker, let pointer {
                drawLoupe(ctx, point: pointer)
            }
        }

        private func drawLoupe(_ ctx: CGContext, point: CGPoint) {
            let p = pixel(point)
            guard let shade = CaptureSwatch.sample(doc.image, at: p) else { return }
            let region = CGRect(x: floor(p.x)-5, y: floor(p.y)-5, width: 11, height: 11)
            let target = region.intersection(CGRect(x: 0, y: 0, width: doc.image.width, height: doc.image.height))
            guard let sample = doc.image.cropping(to: target) else { return }
            let zone = visibleRect
            let x = point.x+128 > zone.maxX ? point.x-122 : point.x+18
            let y = max(zone.minY, min(zone.maxY-133, point.y-52))
            let box = CGRect(x: x, y: y, width: 105, height: 133)
            NSColor(white: 0.08, alpha: 0.97).setFill()
            NSBezierPath(roundedRect: box, xRadius: 10, yRadius: 10).fill()
            ctx.saveGState()
            ctx.interpolationQuality = .none
            ctx.translateBy(x: x+3+(target.minX-region.minX)*9, y: y+3+(target.maxY-region.minY)*9)
            ctx.scaleBy(x: 9, y: -9)
            ctx.draw(sample, in: CGRect(origin: .zero, size: target.size))
            ctx.restoreGState()
            let center = CGRect(x: x+48, y: y+48, width: 9, height: 9)
            ctx.setStrokeColor((shade.darkInk ? NSColor.black : NSColor.white).cgColor)
            ctx.stroke(center, width: 2)
            (shade.hex as NSString).draw(at: CGPoint(x: x+21, y: y+109),
                withAttributes: [.font: NSFont.monospacedSystemFont(ofSize: 14, weight: .medium), .foregroundColor: NSColor.white])
        }
    }
}
