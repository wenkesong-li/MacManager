import AppKit
import SwiftUI

/// The signed bundle contains only the Lucide vectors used by the app.
/// Keep semantic SF identifiers in preferences and on system-only controls.
@MainActor
private enum ManagerArtwork {
    static let symbols: [String: String] = {
        guard let url = ManagerResources.root?.appendingPathComponent("Lucide/symbols.json"),
              let data = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONDecoder().decode([String: String].self, from: data)) ?? [:]
    }()
    static var images: [String: NSImage] = [:]
    static let solid: Set<String> = ["pin.fill", "star.fill", "pause.fill", "stop.fill", "play.fill",
                                     "cup.and.saucer.fill", "heart.fill", "moon.fill", "bookmark.fill"]

    static func image(_ symbol: String) -> NSImage? {
        guard let name = symbols[symbol] else { return nil }
        return vector(name, filled: solid.contains(symbol))
    }

    static func vector(_ name: String, filled: Bool = false) -> NSImage? {
        let key = filled ? name + ".solid" : name
        if let image = images[key] { return image }
        guard !name.contains("/"), !name.contains("."),
              let url = ManagerResources.root?.appendingPathComponent("Lucide/icons/\(name).svg"),
              var svg = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        svg = svg.replacingOccurrences(of: "currentColor", with: "#000")
        if filled { svg = svg.replacingOccurrences(of: "fill=\"none\"", with: "fill=\"#000\"") }
        // AppKit rasterizes SVG at its declared pixel size. Keep enough samples
        // for the largest Retina tile, then size native menu copies independently.
        for dimension in ["width", "height"] {
            if let range = svg.range(of: "\(dimension)=\"24\"") {
                svg.replaceSubrange(range, with: "\(dimension)=\"96\"")
            }
        }
        guard let image = NSImage(data: Data(svg.utf8)) else { return nil }
        // A native menu can use the underlying NSImage directly, ignoring
        // SwiftUI's overlay and frame. Keep its point size independent of
        // the high-resolution SVG representation used by resizable tiles.
        image.size = NSSize(width: 16, height: 16)
        image.isTemplate = true
        images[key] = image
        return image
    }
}

extension NSImage {
    @MainActor package static func managerSymbol(_ name: String, accessibilityDescription: String?) -> NSImage? {
        guard let icon = ManagerArtwork.image(name)?.copy() as? NSImage else {
            return NSImage(systemSymbolName: name, accessibilityDescription: accessibilityDescription)
        }
        icon.size = NSSize(width: 17, height: 17)
        icon.accessibilityDescription = accessibilityDescription
        return icon
    }
}

package struct ManagerGlyph: View {
    private let name: String
    private let size: CGFloat

    package static func image(for item: SidebarItem) -> Image {
        guard let icon = ManagerArtwork.vector(item.glyphName) else {
            return Image(systemName: item.icon)
        }
        return Image(nsImage: icon).renderingMode(.template)
    }

    package init(_ name: String, size: CGFloat) {
        self.name = name
        self.size = size
    }

    package var body: some View {
        Group {
            if let image = ManagerArtwork.vector(name) {
                Image(nsImage: image).renderingMode(.template).resizable().interpolation(.high)
            } else {
                Image(systemName: "square.dashed").resizable()
            }
        }
        .scaledToFit().frame(width: size, height: size)
    }
}

/// Use the system symbol's font metrics and accessibility description, including
/// for toolbar labels. Physical directions, such as rotate left, stay unchanged.
package struct ManagerSymbol: View {
    private let name: String
    @Environment(\.layoutDirection) private var direction

    package init(_ name: String) { self.name = name }

    package var body: some View {
        if let image = ManagerArtwork.image(name) {
            let mirror = direction == .rightToLeft &&
                ["chevron.forward", "chevron.backward", "arrow.forward", "arrow.backward", "sidebar.leading"].contains(name)
            Image(systemName: "square").hidden()
                .overlay {
                    Image(nsImage: image).renderingMode(.template).resizable().interpolation(.high).scaledToFit()
                        .scaleEffect(x: mirror ? -1.12 : 1.12, y: 1.12)
                }
                .accessibilityRepresentation { Image(systemName: name) }
        } else {
            Image(systemName: name)
        }
    }
}

extension Label where Title == Text, Icon == ManagerSymbol {
    @MainActor package init(_ title: String, managerSymbol name: String) {
        self.init { Text(verbatim: title) } icon: { ManagerSymbol(name) }
    }
}
