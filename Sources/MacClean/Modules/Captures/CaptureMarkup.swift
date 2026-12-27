import AppKit
import MacCleanKit
import Observation

enum MarkupTool: String, CaseIterable, Identifiable {
    case arrow, rectangle, oval, line, pen, highlight, text, number, drop, mosaic, redact, crop, picker
    var id: String { rawValue }
    var isShape: Bool { self == .rectangle || self == .oval }
    var isMarker: Bool { self == .number || self == .drop }
    var icon: String {
        switch self {
        case .line: "line.diagonal"
        case .arrow: "arrow.up.right"
        case .rectangle: "rectangle"
        case .oval: "circle"
        case .pen: "pencil.tip"
        case .highlight: "highlighter"
        case .text: "character.textbox"
        case .number: "1.circle"
        case .drop: "mappin.circle"
        case .mosaic: "square.grid.3x3.fill"
        case .redact: "rectangle.fill"
        case .crop: "crop"
        case .picker: "eyedropper"
        }
    }

    var title: String {
        switch self {
        case .line: L10n.tr("直线", "Line")
        case .arrow: L10n.tr("箭头", "Arrow")
        case .rectangle: L10n.tr("矩形", "Box")
        case .oval: L10n.tr("椭圆", "Oval")
        case .pen: L10n.tr("画笔", "Pen")
        case .highlight: L10n.tr("高亮", "Highlight")
        case .text: L10n.tr("文字", "Text")
        case .number: L10n.tr("序号", "Step")
        case .drop: L10n.tr("水滴", "Pin step")
        case .mosaic: L10n.tr("马赛克", "Mosaic")
        case .redact: L10n.tr("遮盖", "Redact")
        case .crop: L10n.tr("裁剪", "Crop")
        case .picker: L10n.tr("取色", "Pick")
        }
    }

    var sizeTitle: String {
        switch self {
        case .text: L10n.tr("字号", "Text size")
        case .mosaic: L10n.tr("色块大小", "Pixel size")
        case .number, .drop: L10n.tr("大小", "Size")
        default: L10n.tr("粗细", "Size")
        }
    }

    var hint: String {
        switch self {
        case .text: L10n.tr("↩ 确认  ⇧↩ 换行  Esc 取消", "Click to type   ↩ Apply   ⇧↩ New line   Esc Cancel")
        case .number: L10n.tr("点击添加自动递增的序号", "Click to add numbered steps")
        case .drop: L10n.tr("D 水滴 · 点击编号，拖动调整朝向", "D · Click to number a point or drag to orient")
        case .oval: L10n.tr("⇧ 正圆", "Hold ⇧ for a circle")
        case .rectangle: L10n.tr("⇧ 方形", "Hold ⇧ for a square")
        case .crop: L10n.tr("框选保留区域，松开完成裁剪", "Drag to crop the image")
        case .mosaic: L10n.tr("拖出马赛克区域，敏感文字建议用实色遮盖", "Drag to pixelate. Use Redact for sensitive text.")
        case .redact: L10n.tr("拖动以不透明色块覆盖内容", "Drag to cover content with a solid color")
        case .picker: L10n.tr("点击吸取颜色，可用于标注或复制色值", "Click a pixel to use or copy its color")
        default: L10n.tr("拖动绘制 · ⌘Z 撤销 · ⌘⇧Z 重做", "Drag to draw · ⌘Z undo · ⌘⇧Z redo")
        }
    }
}

struct CaptureSwatch: Hashable, Identifiable {
    let r: Int
    let g: Int
    let b: Int
    var id: String { hex }
    var hex: String { String(format: "#%02X%02X%02X", r, g, b) }
    var rgb: String { "rgb(\(r), \(g), \(b))" }
    var hsl: String {
        let red = Double(r)/255, green = Double(g)/255, blue = Double(b)/255
        let high = max(red, green, blue), low = min(red, green, blue), delta = high - low
        let l = (high + low) / 2
        let saturation = delta == 0 ? 0 : delta / (1 - abs(2*l - 1))
        var hue = 0.0
        if delta > 0 {
            if high == red { hue = (green - blue)/delta }
            else if high == green { hue = (blue - red)/delta + 2 }
            else { hue = (red - green)/delta + 4 }
        }
        return "hsl(\((Int((hue*60).rounded())+360)%360), \(Int((saturation*100).rounded()))%, \(Int((l*100).rounded()))%)"
    }

    var color: NSColor { NSColor(srgbRed: CGFloat(r)/255, green: CGFloat(g)/255, blue: CGFloat(b)/255, alpha: 1) }
    var darkInk: Bool { r*299 + g*587 + b*114 > 143_000 }

    init(_ red: Int, _ green: Int, _ blue: Int) { r = red; g = green; b = blue }
    init(_ value: NSColor) {
        let c = value.usingColorSpace(.sRGB) ?? .black
        func byte(_ n: CGFloat) -> Int { min(255, max(0, Int((n*255).rounded()))) }
        self.init(byte(c.redComponent), byte(c.greenComponent), byte(c.blueComponent))
    }

    static let presets = [Self(247, 65, 75), Self(255, 142, 31), Self(255, 213, 36), Self(36, 201, 128),
                          Self(23, 154, 255), Self(133, 90, 244), Self(255, 255, 255), Self(0, 0, 0)]
    static func sample(_ source: CGImage, at point: CGPoint) -> Self? {
        let x = min(source.width - 1, max(0, Int(point.x)))
        let y = min(source.height - 1, max(0, Int(point.y)))
        guard let pixel = source.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)),
              let data = samples(pixel, width: 1, height: 1), data[3] != 0 else { return nil }
        return Self(Int(data[0]), Int(data[1]), Int(data[2]))
    }

    private static func samples(_ image: CGImage, width: Int, height: Int) -> [UInt8]? {
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let ok = bytes.withUnsafeMutableBytes { pointer in
            guard let context = CGContext(data: pointer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: 4 * width, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue) else { return false }
            context.interpolationQuality = .none
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return ok ? bytes : nil
    }

    // Quantize a small grid of real pixels. Avoid picking six near-identical
    // shades of the background in screenshots of a light or dark interface.
    static func palette(_ image: CGImage) -> [Self] {
        guard let data = samples(image, width: min(144, image.width), height: min(144, image.height)) else { return [] }
        var bins = [Int: (n: Int, r: Int, g: Int, b: Int)]()
        for i in stride(from: 0, to: data.count, by: 4) where data[i+3] >= 224 {
            let r = Int(data[i]), g = Int(data[i+1]), b = Int(data[i+2])
            let index = (r >> 4)*256 + (g >> 4)*16 + (b >> 4)
            let v = bins[index] ?? (0,0,0,0)
            bins[index] = (v.0+1, v.1+r, v.2+g, v.3+b)
        }
        var result = [Self]()
        for (_, v) in bins.sorted(by: { $0.value.n == $1.value.n ? $0.key < $1.key : $0.value.n > $1.value.n }) {
            let c = Self(v.r/v.n, v.g/v.n, v.b/v.n)
            if result.allSatisfy({ abs(c.r-$0.r) + abs(c.g-$0.g) + abs(c.b-$0.b) > 64 }) { result.append(c) }
            if result.count == 7 { break }
        }
        return result
    }
}

enum MarkupFill: CaseIterable {
    case outline, solid, mosaic

    var title: String {
        switch self {
        case .outline: L10n.tr("描边", "Outline")
        case .solid: L10n.tr("实色", "Solid")
        case .mosaic: L10n.tr("马赛克", "Mosaic")
        }
    }
}

struct MarkupStroke {
    let tool: MarkupTool
    var start: CGPoint
    var end: CGPoint
    let color: CaptureSwatch
    let width: CGFloat
    var fill: MarkupFill = .outline
    var fontSize: CGFloat = 20
    var points: [CGPoint] = []
    var text = ""
    var rect: CGRect {
        CGRect(x: start.x, y: start.y, width: end.x-start.x, height: end.y-start.y).standardized.integral
    }

    @MainActor
    func rendered(on source: CGImage) -> CGImage? {
        if tool == .crop { return source.cropping(to: rect) }
        let w = source.width, h = source.height
        guard let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.draw(source, in: CGRect(x: 0, y: 0, width: w, height: h))
        context.translateBy(x: 0, y: CGFloat(h))
        context.scaleBy(x: 1, y: -1)
        draw(context, source: source)
        return context.makeImage()
    }

    // Canvas and exports both use upper-left pixel coordinates.
    @MainActor
    func draw(_ ctx: CGContext, source: CGImage) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        let ink = color.color.cgColor
        ctx.setStrokeColor(ink)
        ctx.setFillColor(ink)
        ctx.setLineWidth(width)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        switch tool {
        case .arrow:
            let length = hypot(end.x-start.x, end.y-start.y)
            let angle = atan2(end.y-start.y, end.x-start.x)
            let head = min(length * 0.55, width * 5)
            ctx.move(to: start)
            ctx.addLine(to: CGPoint(x: end.x-cos(angle)*head*0.66, y: end.y-sin(angle)*head*0.66))
            ctx.strokePath()
            ctx.move(to: end)
            for delta in [-0.45, 0.45] {
                ctx.addLine(to: CGPoint(x: end.x-cos(angle+delta)*head, y: end.y-sin(angle+delta)*head))
            }
            ctx.closePath()
            ctx.fillPath()
        case .line:
            ctx.move(to: start)
            ctx.addLine(to: end)
            ctx.strokePath()
        case .rectangle, .oval:
            if tool == .oval { ctx.addEllipse(in: rect) } else { ctx.addRect(rect) }
            switch fill {
            case .outline: ctx.strokePath()
            case .solid: ctx.fillPath()
            case .mosaic:
                ctx.clip()
                drawMosaic(ctx, source: source)
            }
        case .pen:
            if points.count < 2 { ctx.fillEllipse(in: CGRect(x: start.x-width/2, y: start.y-width/2, width: width, height: width)) }
            else { ctx.addLines(between: points); ctx.strokePath() }
        case .highlight: ctx.setAlpha(0.38); ctx.fill(rect)
        case .redact: ctx.setShouldAntialias(false); ctx.fill(rect)
        case .mosaic:
            drawMosaic(ctx, source: source)
        case .text:
            let layout = MarkupTextLayout()
            layout.configure(self, on: source)
            layout.storage.setAttributedString(NSAttributedString(string: text, attributes: [
                .font: layout.font, .foregroundColor: color.color
            ]))
            let origin = layout.frame(for: self, on: source).origin
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
            layout.manager.drawGlyphs(forGlyphRange: layout.manager.glyphRange(for: layout.container), at: origin)
            NSGraphicsContext.restoreGraphicsState()
        case .number, .drop:
            drawMarker(ctx, source: source)
        case .crop:
            ctx.setFillColor(NSColor.black.withAlphaComponent(0.55).cgColor)
            ctx.addRect(CGRect(x: 0, y: 0, width: source.width, height: source.height))
            ctx.addRect(rect)
            ctx.fillPath(using: .evenOdd)
            ctx.setStrokeColor(NSColor.white.cgColor)
            ctx.setLineWidth(2)
            ctx.stroke(rect)
        case .picker: break
        }
    }

    // Keep the shape clip in the original coordinates when a selection is resized.
    private func drawMosaic(_ ctx: CGContext, source: CGImage) {
        let area = rect.intersection(CGRect(x: 0, y: 0, width: source.width, height: source.height))
        guard !area.isEmpty else { return }
        let tile = max(4, width)
        let w = max(1, Int(area.width / tile)), h = max(1, Int(area.height / tile))
        guard let region = source.cropping(to: area),
              let low = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            ctx.fill(area)
            return
        }
        low.interpolationQuality = .medium
        low.draw(region, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let image = low.makeImage() else { ctx.fill(area); return }
        ctx.setBlendMode(.copy)
        ctx.interpolationQuality = .none
        ctx.translateBy(x: area.minX, y: area.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(image, in: CGRect(origin: .zero, size: area.size))
    }

    @MainActor
    private func drawMarker(_ ctx: CGContext, source: CGImage) {
        let label = NSAttributedString(string: text, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .bold),
            .foregroundColor: color.darkInk ? NSColor.black : NSColor.white
        ])
        let bounds = label.size()
        let radius = max(fontSize * 0.86, bounds.width / 2 + fontSize * 0.24)
        let isDrop = tool == .drop
        let available = CGFloat(min(source.width, source.height))
        let scale = min(1, available / (radius * (isDrop ? 5 : 2.1)))
        let r = radius * scale
        var center = start
        if isDrop {
            // The tip stays at the click. Choose the nearest direction with
            // space for the whole bubble, including near a corner.
            let dx = end.x - start.x, dy = end.y - start.y
            let preferred = hypot(dx, dy) > r * 0.25 ? atan2(dy, dx) : -CGFloat.pi / 4
            let room = CGRect(x: 0, y: 0, width: source.width, height: source.height)
                .insetBy(dx: r, dy: r)
            let distance = r * 1.84
            for index in 0...32 {
                let turn = CGFloat((index + 1) / 2) * (index.isMultiple(of: 2) ? -1 : 1)
                let angle = preferred + turn * .pi / 16
                let candidate = CGPoint(x: start.x + cos(angle) * distance, y: start.y + sin(angle) * distance)
                if room.contains(candidate) { center = candidate; break }
            }
            if center == start {
                // After re-framing the target may be completely outside the crop.
                center = CGPoint(x: start.x + cos(preferred) * distance, y: start.y + sin(preferred) * distance)
            }
            ctx.saveGState()
            ctx.translateBy(x: center.x, y: center.y)
            ctx.rotate(by: atan2(start.y - center.y, start.x - center.x) - .pi / 2)
            let tangent = asin(r / distance)
            ctx.move(to: CGPoint(x: 0, y: distance))
            ctx.addArc(center: .zero, radius: r, startAngle: tangent, endAngle: -.pi - tangent, clockwise: true)
            ctx.closePath()
            ctx.setStrokeColor((color.darkInk ? NSColor.black : NSColor.white).withAlphaComponent(0.88).cgColor)
            ctx.setLineWidth(r * 0.085)
            ctx.drawPath(using: .fillStroke)
            ctx.restoreGState()
        } else {
            ctx.fillEllipse(in: CGRect(x: center.x-r, y: center.y-r, width: 2*r, height: 2*r))
        }
        ctx.translateBy(x: center.x, y: center.y)
        ctx.scaleBy(x: scale, y: scale)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        label.draw(at: CGPoint(x: -bounds.width/2, y: -bounds.height/2))
        NSGraphicsContext.restoreGraphicsState()
    }
}

/// Both the live editor and bitmap renderer lay out the same glyphs in source
/// pixels. Zooming only changes the view transform, never the line breaks.
@MainActor
final class MarkupTextLayout {
    let storage = NSTextStorage()
    let manager = NSLayoutManager()
    let container = NSTextContainer()
    private(set) var font = NSFont.boldSystemFont(ofSize: 13)

    init() {
        container.lineFragmentPadding = 0
        container.widthTracksTextView = false
        container.heightTracksTextView = false
        storage.addLayoutManager(manager)
        manager.addTextContainer(container)
    }

    func configure(_ mark: MarkupStroke, on image: CGImage) {
        font = NSFont.systemFont(ofSize: mark.fontSize, weight: .bold)
        let width = CGFloat(image.width)
        // Near the right edge leave room for a few characters before wrapping.
        let column = min(width, max(font.pointSize * 5, width - mark.start.x))
        container.containerSize = CGSize(width: column, height: .greatestFiniteMagnitude)
    }

    func frame(for mark: MarkupStroke, on image: CGImage) -> CGRect {
        manager.ensureLayout(for: container)
        let used = manager.usedRect(for: container)
        // The union can include the entire column after an explicit newline.
        // Size the editor to the visible lines so the rest stays clickable.
        var width: CGFloat = 0
        manager.enumerateLineFragments(forGlyphRange: manager.glyphRange(for: container)) { _, line, _, _, _ in
            width = max(width, ceil(line.maxX))
        }
        let height = ceil(max(used.maxY, manager.extraLineFragmentRect.maxY, manager.defaultLineHeight(for: font)))
        return CGRect(x: max(0, min(mark.start.x, CGFloat(image.width) - width)),
                      y: max(0, min(mark.start.y, CGFloat(image.height) - height)),
                      width: width, height: height)
    }
}
