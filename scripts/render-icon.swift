import AppKit

// Both the Dock artwork and the menu extra use the same three folded paths.
let source = URL(fileURLWithPath: "assets/app_icon.svg")
let svg = try Data(contentsOf: source)
let document = try XMLDocument(data: svg)
guard let mark = try document.nodes(forXPath: "//*[@id='mark']").first as? XMLElement else {
    fatalError("Missing mark group")
}
let paths = mark.elements(forName: "path").compactMap { $0.attribute(forName: "d")?.stringValue }
guard !paths.isEmpty else { fatalError("Missing mark geometry") }
let template = """
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 65 64" width="130" height="128" fill="currentColor">
\(paths.map { "  <path d=\"\($0)\"/>" }.joined(separator: "\n"))
</svg>

"""
try template.write(toFile: "assets/mark.svg", atomically: true, encoding: .utf8)

guard let icon = NSImage(data: svg),
      let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
      let context = NSGraphicsContext(bitmapImageRep: bitmap) else { fatalError("Cannot render icon") }
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = context
icon.draw(in: CGRect(x: 0, y: 0, width: 1024, height: 1024))
NSGraphicsContext.restoreGraphicsState()
guard let png = bitmap.representation(using: .png, properties: [:]) else { fatalError("Cannot encode icon") }
try png.write(to: URL(fileURLWithPath: "assets/app_icon.png"), options: .atomic)
