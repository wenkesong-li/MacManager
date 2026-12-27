import AppKit
import MacCleanKit
import Observation

enum MarkupTool: String, CaseIterable, Identifiable {
    case arrow, rectangle, oval, line, pen, highlight, text, number, mosaic, redact, crop, picker
    var id: String { rawValue }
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
        case .mosaic: L10n.tr("马赛克", "Mosaic")
        case .redact: L10n.tr("遮盖", "Redact")
        case .crop: L10n.tr("裁剪", "Crop")
        case .picker: L10n.tr("取色", "Pick")
        }
    }

    var hint: String {
        switch self {
        case .text: L10n.tr("点击图片定位文字，输入后回车确认", "Click to place text, type and press Return")
        case .number: L10n.tr("点击添加自动递增的序号", "Click to add numbered steps")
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

struct MarkupStroke {
    let tool: MarkupTool
    let start: CGPoint
    var end: CGPoint
    let color: CaptureSwatch
    let width: CGFloat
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
        case .rectangle: ctx.stroke(rect)
        case .oval: ctx.strokeEllipse(in: rect)
        case .pen:
            if points.count < 2 { ctx.fillEllipse(in: CGRect(x: start.x-width/2, y: start.y-width/2, width: width, height: width)) }
            else { ctx.addLines(between: points); ctx.strokePath() }
        case .highlight: ctx.setAlpha(0.38); ctx.fill(rect)
        case .redact: ctx.setShouldAntialias(false); ctx.fill(rect)
        case .mosaic:
            let rect = self.rect.intersection(CGRect(x: 0, y: 0, width: source.width, height: source.height))
            guard !rect.isEmpty else { return }
            let tile = max(5, width * 3.5)
            let w = max(1, Int(rect.width/tile)), h = max(1, Int(rect.height/tile))
            guard !rect.isEmpty, let region = source.cropping(to: rect),
                  let low = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
                ctx.fill(rect)
                return
            }
            low.interpolationQuality = .medium
            low.draw(region, in: CGRect(x: 0, y: 0, width: w, height: h))
            guard let image = low.makeImage() else { ctx.fill(rect); return }
            ctx.setBlendMode(.copy)
            ctx.interpolationQuality = .none
            ctx.translateBy(x: rect.minX, y: rect.maxY)
            ctx.scaleBy(x: 1, y: -1)
            ctx.draw(image, in: CGRect(origin: .zero, size: rect.size))
        case .number, .text:
            let numbered = tool == .number
            let size = max(13, width * (numbered ? 3.4 : 4.6))
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: size, weight: .bold),
                .foregroundColor: numbered ? (color.darkInk ? NSColor.black : NSColor.white) : color.color
            ]
            let label = NSAttributedString(string: text, attributes: attrs)
            let bounds = label.size()
            var p = start
            if numbered {
                let r = max(size * 0.85, bounds.width/2 + size * 0.25)
                ctx.fillEllipse(in: CGRect(x: start.x-r, y: start.y-r, width: 2*r, height: 2*r))
                p = CGPoint(x: start.x - bounds.width/2, y: start.y - bounds.height/2)
            } else {
                p = CGPoint(x: max(0, min(p.x, CGFloat(source.width)-bounds.width)), y: max(0, min(p.y, CGFloat(source.height)-bounds.height)))
            }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
            label.draw(at: p)
            NSGraphicsContext.restoreGraphicsState()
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
}
