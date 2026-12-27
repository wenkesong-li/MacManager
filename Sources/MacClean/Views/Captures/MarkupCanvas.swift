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
    var hasAnnotations: Bool { !strokes.isEmpty || pending != nil }
    var canRecordArea: Bool {
        guard let rect = target?.rect else { return true }
        return min(rect.width, rect.height) >= 8
    }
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
    static let textSizes: ClosedRange<Double> = 6...256
    private static let textSizeKey = "captures.markupTextSize"
    var textSize: Double = {
        let saved = UserDefaults.standard.double(forKey: MarkupDocument.textSizeKey)
        return MarkupDocument.textSizes.contains(saved) ? saved : 20
    }()
    var markerSize: Double = 16
    var tileSize: Double = 12
    var shapeFill: MarkupFill = .outline {
        didSet { if shapeFill == .mosaic { editingColor = false } }
    }
    var usesMosaic: Bool { tool == .mosaic || (tool.isShape && shapeFill == .mosaic) }
    var showsSize: Bool {
        ![.redact, .highlight, .picker, .crop].contains(tool) && !(tool.isShape && shapeFill == .solid)
    }
    var toolHint: String {
        guard tool.isShape else { return tool.hint }
        switch shapeFill {
        case .outline: return tool.hint
        case .solid: return L10n.tr("拖动绘制，或点框内填色", "Drag to draw or click inside a shape to fill")
        case .mosaic: return L10n.tr("拖动或点框内打码，敏感内容请用实色", "Drag or click inside a shape. Use solid fill for sensitive details.")
        }
    }
    var magnification: CGFloat = 1
    var pending: MarkupStroke?
    @ObservationIgnored private var insertionScale: CGFloat = 1
    @ObservationIgnored var endTextEditing: (() -> String)?
    var textStroke: MarkupStroke? {
        guard let mark = pending, mark.tool == .text else { return nil }
        return MarkupStroke(tool: .text, start: mark.start, end: mark.end, color: color,
                            width: mark.width, fontSize: textSize / insertionScale)
    }
    private(set) var textOverflows = false
    var message = ""
    var warning: String {
        textOverflows ? L10n.tr("文字会被裁切，请调小字号", "Text will be clipped. Reduce the size.") : message
    }

    func setTextOverflow(_ value: Bool) {
        if editingText, textOverflows != value { textOverflows = value }
    }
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
        insertionScale = scale
        var mark = MarkupStroke(tool: tool, start: point, end: point, color: color,
                                width: max(1, (usesMosaic ? tileSize : weight) / scale),
                                fill: tool.isShape ? shapeFill : .outline)
        switch tool {
        case .picker:
            if let chosen = CaptureSwatch.sample(image, at: point) { color = chosen }
            else { message = L10n.tr("所选像素透明", "Transparent pixel") }
        case .number, .drop:
            mark.text = String(strokes.lazy.filter { $0.tool.isMarker }.count + 1)
            mark.fontSize = markerSize / scale
            if tool == .drop { pending = mark } else { commit(mark) }
        case .pen: mark.points = [point]; pending = mark
        default: pending = mark
        }
    }

    func drag(to point: CGPoint, constrained: Bool = false) {
        guard pending != nil, !editingText else { return }
        if constrained, let mark = pending, mark.tool.isShape {
            let dx = point.x - mark.start.x, dy = point.y - mark.start.y
            let side = min(max(abs(dx), abs(dy)),
                           dx < 0 ? mark.start.x : CGFloat(image.width) - mark.start.x,
                           dy < 0 ? mark.start.y : CGFloat(image.height) - mark.start.y)
            pending?.end = CGPoint(x: mark.start.x + (dx < 0 ? -side : side),
                                   y: mark.start.y + (dy < 0 ? -side : side))
        } else {
            pending?.end = point
        }
        if tool == .pen, pending?.points.last != point { pending?.points.append(point) }
    }

    func finish() {
        guard var stroke = pending, !editingText else { return }
        pending = nil
        // A click inside an existing shape adds a reversible fill above it.
        // Do not reuse coordinates from before the last crop.
        if stroke.tool.isShape, stroke.fill != .outline,
           hypot(stroke.end.x - stroke.start.x, stroke.end.y - stroke.start.y) * insertionScale <= 2 {
            for prior in strokes.reversed() {
                if prior.tool == .crop { break }
                guard prior.tool == stroke.tool, prior.rect.contains(stroke.start) else { continue }
                if prior.tool == .oval && !CGPath(ellipseIn: prior.rect, transform: nil).contains(stroke.start) { continue }
                stroke.start = prior.start
                stroke.end = prior.end
                commit(stroke)
                return
            }
            return
        }
        if stroke.tool == .drop || stroke.tool == .pen || (stroke.tool == .arrow || stroke.tool == .line) && stroke.start != stroke.end ||
            (stroke.rect.width > 1 && stroke.rect.height > 1) { commit(stroke) }
    }

    func finishText(discard: Bool = false) {
        guard var stroke = textStroke else { return }
        textOverflows = false
        pending = nil
        // Read the native editor synchronously, including when a toolbar action
        // such as Copy runs before AppKit would normally end editing.
        let end = endTextEditing
        endTextEditing = nil
        stroke.text = end?() ?? ""
        if !discard && !stroke.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            UserDefaults.standard.set(textSize, forKey: Self.textSizeKey)
            commit(stroke)
        }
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
            var moved = stroke
            moved.start = shift(stroke.start)
            moved.end = shift(stroke.end)
            moved.points = stroke.points.map(shift)
            return moved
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
        if editingText { finishText(discard: true); return }
        if pending != nil { pending = nil; return }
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

    // Preserve native text shortcuts, including Copy for a selected range.
    // With no text selected, ⌘C copies the whole annotated image.
    static func acceptsImageShortcut(_ event: NSEvent, responder: NSResponder?) -> Bool {
        guard let input = responder as? NSTextView else { return true }
        guard input is MarkupTextEditor, !input.hasMarkedText(),
              event.modifierFlags.intersection([.command, .control, .option, .shift]) == .command else { return false }
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "s", "p": return true
        case "c": return input.selectedRange().length == 0
        default: return false
        }
    }

    func makeNSView(context: Context) -> Surface { Surface(document) }
    func updateNSView(_ view: Surface, context: Context) {
        _ = document.image
        _ = document.tool
        view.refresh()
        view.window?.invalidateCursorRects(for: view)
    }

    final class Surface: NSView {
        private let doc: MarkupDocument
        private weak var textEditor: MarkupTextEditor?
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

        func refresh() {
            needsDisplay = true
            if let mark = doc.textStroke { textEditor?.apply(mark, image: doc.image) }
        }

        override func layout() {
            super.layout()
            positionText()
        }

        private func positionText() {
            guard let editor = textEditor, let mark = doc.textStroke, scale > 0 else { return }
            editor.place(mark, image: doc.image, in: imageRect, scale: scale)
            if doc.textOverflows != editor.exceedsImage {
                // A slider can trigger layout during a SwiftUI view update.
                Task { @MainActor [weak self, weak editor] in
                    guard let self, let editor, editor === self.textEditor else { return }
                    self.doc.setTextOverflow(editor.exceedsImage)
                }
            }
        }

        private func startText(_ mark: MarkupStroke) {
            let editor = MarkupTextEditor()
            editor.onChange = { [weak self] in self?.positionText() }
            editor.onEnd = { [weak doc] discard in doc?.finishText(discard: discard) }
            doc.endTextEditing = { [weak editor] in editor?.detach() ?? "" }
            textEditor = editor
            addSubview(editor)
            editor.apply(mark, image: doc.image)
            window?.makeFirstResponder(editor)
        }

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
            guard !doc.saving else { return }
            guard imageRect.contains(p) else { doc.finishText(); return }
            window?.makeFirstResponder(self)
            doc.begin(at: pixel(p), scale: scale)
            if let mark = doc.textStroke { startText(mark) }
            needsDisplay = true
        }
        override func mouseDragged(with event: NSEvent) {
            guard !doc.saving, doc.pending != nil else { return }
            doc.drag(to: pixel(convert(event.locationInWindow, from: nil)),
                     constrained: event.modifierFlags.contains(.shift))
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
            if let stroke = doc.pending, stroke.tool != .text {
                ctx.saveGState()
                ctx.clip(to: rect)
                ctx.translateBy(x: rect.minX, y: rect.minY)
                ctx.scaleBy(x: scale, y: scale)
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

/// A single native input client owns selection, undo and IME composition.
private final class MarkupTextEditor: NSTextView {
    var onChange: (() -> Void)?
    var onEnd: ((Bool) -> Void)?
    private let glyphs: MarkupTextLayout
    private var ink: CaptureSwatch?
    private var textSize: CGFloat?
    private(set) var exceedsImage = false
    private let edits = UndoManager()
    override var undoManager: UndoManager? { edits }

    init(glyphs: MarkupTextLayout = MarkupTextLayout()) {
        self.glyphs = glyphs
        super.init(frame: .zero, textContainer: glyphs.container)
        isRichText = false
        importsGraphics = false
        allowsUndo = true
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticTextReplacementEnabled = false
        isAutomaticSpellingCorrectionEnabled = false
        isContinuousSpellCheckingEnabled = false
        isHorizontallyResizable = false
        isVerticallyResizable = false
        drawsBackground = false
        focusRingType = .none
        wantsLayer = true
        layer?.masksToBounds = true
        setAccessibilityLabel(L10n.tr("标注文字", "Annotation text"))
    }
    required init?(coder: NSCoder) { nil }

    func apply(_ mark: MarkupStroke, image: CGImage) {
        guard ink != mark.color || textSize != mark.fontSize else { return }
        ink = mark.color
        textSize = mark.fontSize
        glyphs.configure(mark, on: image)
        font = glyphs.font
        textColor = mark.color.color
        insertionPointColor = mark.color.darkInk ? .white : .black
        let backdrop = mark.color.darkInk ? NSColor.black : NSColor.white
        layer?.backgroundColor = backdrop.withAlphaComponent(0.78).cgColor
        onChange?()
    }

    func place(_ mark: MarkupStroke, image: CGImage, in rect: CGRect, scale: CGFloat) {
        let text = glyphs.frame(for: mark, on: image)
        let inset = CGSize(width: 4 / scale, height: 3 / scale)
        exceedsImage = !string.isEmpty && (text.maxX > CGFloat(image.width) || text.maxY > CGFloat(image.height))
        layer?.borderColor = (exceedsImage ? NSColor.systemOrange : NSColor.systemBlue).cgColor
        let size = CGSize(width: min(CGFloat(image.width), max(22 / scale, text.width + 2 / scale)) + 2 * inset.width,
                          height: min(CGFloat(image.height), text.height) + 2 * inset.height)
        frame = CGRect(x: rect.minX + (text.minX - inset.width) * scale,
                       y: rect.minY + (text.minY - inset.height) * scale,
                       width: size.width * scale, height: size.height * scale)
        bounds = CGRect(origin: .zero, size: size)
        textContainerInset = inset
        layer?.borderWidth = 1 / scale
        layer?.cornerRadius = 4 / scale
    }

    override func didChangeText() {
        super.didChangeText()
        onChange?()
    }

    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
        if !hasMarkedText(), flags == .shift, event.keyCode == 36 || event.keyCode == 76 {
            super.insertNewline(self)
            return
        }
        super.keyDown(with: event)
    }

    override func insertNewline(_ sender: Any?) {
        if hasMarkedText() { super.insertNewline(sender) }
        else { onEnd?(false) }
    }

    override func cancelOperation(_ sender: Any?) {
        if hasMarkedText() { super.cancelOperation(sender) }
        else { onEnd?(true) }
    }

    func detach() -> String {
        onEnd = nil
        onChange = nil
        if window?.firstResponder === self { window?.makeFirstResponder(superview) }
        removeFromSuperview()
        return string
    }
}
