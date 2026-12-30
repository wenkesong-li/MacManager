import SwiftUI

/// Consistent artwork for the tool picker, page titles and menu bar panels.
/// The parent control supplies the localized name and VoiceOver action.
package struct ToolGlyph: View {
    let item: SidebarItem
    let size: CGFloat
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiate

    package init(item: SidebarItem, size: CGFloat) {
        self.item = item
        self.size = size
    }

    package var body: some View {
        let compact = size < 32
        let dark = scheme == .dark
        let monochrome = contrast == .increased || differentiate
        let colors = item.artwork
        let tile = RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
        ManagerGlyph(item.glyphName, size: (size * (compact ? 0.66 : 0.59)).rounded())
            .foregroundStyle(monochrome ? Color.primary : Color.white)
            .frame(width: size, height: size)
            .background {
                if monochrome {
                    tile.fill(Color(nsColor: .controlBackgroundColor))
                        .overlay(tile.strokeBorder(Color.primary.opacity(contrast == .increased ? 0.85 : 0.44)))
                } else if reduceTransparency {
                    tile.fill(colors.base)
                } else {
                    // Keep the centre dark enough for fine white strokes. The rim
                    // follows the light source rather than the reading direction.
                    tile.fill(LinearGradient(
                        stops: [.init(color: colors.light, location: 0),
                                .init(color: colors.mid, location: 0.49),
                                .init(color: colors.base, location: 1)],
                        startPoint: UnitPoint(x: 0.24, y: 0), endPoint: UnitPoint(x: 0.72, y: 1)))
                        .overlay {
                            if !compact {
                                tile.strokeBorder(
                                    LinearGradient(colors: [.white.opacity(0.68), .white.opacity(0.12),
                                                            .black.opacity(dark ? 0.18 : 0.10)],
                                                   startPoint: .top, endPoint: .bottom),
                                    lineWidth: size / 48)
                            }
                        }
                        .shadow(color: compact ? .clear : colors.base.opacity(dark ? 0.33 : 0.22),
                                radius: size * 0.095, y: size * 0.06)
                }
            }
            .accessibilityHidden(true)
    }
}

/// A single colour ramp per family keeps highly related actions recognizable.
/// ToolGlyph renders at 20–68 points. The standalone symbol uses a separate
/// accessible foreground that is legible directly on the window background.
private struct ToolArtwork {
    let light: Color
    let mid: Color
    let base: Color

    init(_ light: Int, _ mid: Int, _ base: Int) {
        func rgb(_ n: Int) -> Color {
            Color(red: Double(n >> 16) / 255, green: Double(n >> 8 & 255) / 255, blue: Double(n & 255) / 255)
        }
        self.light = rgb(light)
        self.mid = rgb(mid)
        self.base = rgb(base)
    }

    static let azure = ToolArtwork(0x52ACFF, 0x2676E4, 0x284EC5)
    static let iris = ToolArtwork(0xA598FF, 0x7955E2, 0x5531B7)
    static let tangerine = ToolArtwork(0xFFAE4B, 0xDB671A, 0xB64217)
    static let teal = ToolArtwork(0x37C6C6, 0x008991, 0x006383)
    static let rose = ToolArtwork(0xF782A1, 0xD63E72, 0xA42961)
    static let jade = ToolArtwork(0x40C79D, 0x108957, 0x046557)
    static let indigo = ToolArtwork(0x8799FA, 0x505ED2, 0x3D38A4)
    static let graphite = ToolArtwork(0x99A7BD, 0x566987, 0x37445E)
}

extension SidebarItem {
    /// The route identifier and any persisted shortcuts are independent of
    /// these Lucide names. Each feature has its own silhouette even without tint.
    package var glyphName: String {
        switch self {
        case .smartScan: "layout-dashboard"
        case .systemJunk: "brush-cleaning"
        case .mailAttachments: "paperclip"
        case .trashBins: "trash-2"
        case .malwareRemoval: "shield-check"
        case .privacy: "fingerprint"
        case .wifiNetworks: "wifi"
        case .appPermissions: "key-round"
        case .optimization: "activity"
        case .maintenance: "wrench"
        case .uninstaller: "layout-grid"
        case .unusedApps: "app-window"
        case .extensions: "puzzle"
        case .updater: "cloud-download"
        case .spaceLens: "chart-pie"
        case .largeOldFiles: "file-search"
        case .duplicates: "copy"
        case .shredder: "shredder"
        case .browserExtensions: "globe"
        case .diskHogs: "square-terminal"
        case .projectJunk: "folder-code"
        case .cleanHistory: "history"
        case .skills: "blocks"
        case .menuBar: "panel-top"
        case .awake: "coffee"
        case .captures: "camera"
        case .clips: "clipboard-list"
        case .archives: "file-archive"
        case .fileBrowser: "columns-2"
        case .finderActions: "mouse-pointer-click"
        case .settings: "settings-2"
        case .aiBuilds: "cpu"
        case .devControl: "server"
        case .imageViewer: "images"
        }
    }

    fileprivate var artwork: ToolArtwork {
        switch self {
        case .smartScan, .captures, .wifiNetworks, .uninstaller, .updater: .azure
        case .clips, .skills, .extensions, .browserExtensions: .iris
        case .awake, .optimization, .maintenance, .projectJunk, .unusedApps: .tangerine
        case .fileBrowser, .imageViewer, .finderActions, .largeOldFiles, .duplicates: .teal
        case .archives, .privacy, .malwareRemoval, .aiBuilds, .shredder: .rose
        case .appPermissions, .systemJunk, .mailAttachments, .trashBins, .cleanHistory: .jade
        case .spaceLens, .menuBar, .devControl: .indigo
        case .settings, .diskHogs: .graphite
        }
    }

    package func symbolColor(dark: Bool) -> Color {
        dark ? artwork.light : artwork.base
    }
}
