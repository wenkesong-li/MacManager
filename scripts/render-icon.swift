import AppKit

// Render the same vector used by the menu extra on Apple's 824 pt icon grid.
let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8,
                              samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                              bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
let context = NSGraphicsContext.current!.cgContext
func color(_ rgb: Int, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((rgb >> 16) & 255)/255, green: CGFloat((rgb >> 8) & 255)/255,
            blue: CGFloat(rgb & 255)/255, alpha: alpha)
}
let tile = NSBezierPath()
tile.move(to: .init(x: 401, y: 100))
tile.line(to: .init(x: 623, y: 100))
tile.curve(to: .init(x: 924, y: 401), controlPoint1: .init(x: 850, y: 100), controlPoint2: .init(x: 924, y: 174))
tile.line(to: .init(x: 924, y: 623))
tile.curve(to: .init(x: 623, y: 924), controlPoint1: .init(x: 924, y: 850), controlPoint2: .init(x: 850, y: 924))
tile.line(to: .init(x: 401, y: 924))
tile.curve(to: .init(x: 100, y: 623), controlPoint1: .init(x: 174, y: 924), controlPoint2: .init(x: 100, y: 850))
tile.line(to: .init(x: 100, y: 401))
tile.curve(to: .init(x: 401, y: 100), controlPoint1: .init(x: 100, y: 174), controlPoint2: .init(x: 174, y: 100))
tile.close()
context.saveGState()
context.setShadow(offset: .init(width: 0, height: -17), blur: 26, color: color(0x0e1866,0.24).cgColor)
color(0x2728b7).setFill()
tile.fill()
context.restoreGState()
tile.addClip()
NSGradient(colors: [color(0x3023ab),color(0x5251ed),color(0x427cff)])!.draw(in: tile, angle: 74)
func glow(_ rgb: Int, _ x: CGFloat, _ y: CGFloat, _ radius: CGFloat) {
    NSGradient(colors: [color(rgb), color(rgb,0)])!.draw(fromCenter: .init(x:x,y:y), radius: 0,
        toCenter: .init(x:x,y:y), radius: radius, options: [])
}
glow(0x16dfda, 815, 869, 505)
glow(0x883eff, 132, 285, 515)
color(0xffffff,0.22).setStroke()
tile.lineWidth = 11
tile.stroke()
let xml = try String(contentsOfFile: "assets/mark.svg", encoding: .utf8)
    .replacingOccurrences(of:"currentColor",with:"#ffffff")
    .replacingOccurrences(of:"128",with:"1024")
guard let mark = NSImage(data: Data(xml.utf8)) else { fatalError("Unreadable brand mark") }
context.setShadow(offset: .init(width: 0, height: -11), blur: 19, color: color(0x071874,0.27).cgColor)
mark.draw(in: CGRect(x: 224, y: 224, width: 576, height: 576))
NSGraphicsContext.current = nil
try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "assets/app_icon.png"))
