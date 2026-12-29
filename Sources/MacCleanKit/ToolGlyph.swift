import SwiftUI

/// Same symbol and colour at every size. The surrounding control supplies
/// its localized name, so VoiceOver won't announce the SF Symbol twice.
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
        let ink = item.symbolColor(dark: scheme == .dark)
        let neutral = differentiate || contrast == .increased
        let solid = neutral || reduceTransparency
        let tile = RoundedRectangle(cornerRadius: size * 0.29, style: .continuous)
        Image(systemName: item.icon)
            .symbolRenderingMode(.hierarchical)
            .font(.system(size: size * (size < 30 ? 0.51 : 0.49), weight: .semibold))
            .foregroundStyle(neutral ? Color.primary : ink)
            .frame(width: size, height: size)
            .background {
                if solid {
                    tile.fill(Color(nsColor: .controlBackgroundColor))
                } else {
                    tile.fill(LinearGradient(colors: [ink.opacity(0.26), ink.opacity(0.075)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                }
            }
            .overlay {
                tile.strokeBorder((neutral ? Color.primary : ink).opacity(neutral ? 0.6 : 0.29),
                                  lineWidth: size < 30 ? 0.6 : 0.9)
            }
            .accessibilityHidden(true)
    }
}

extension SidebarItem {
    /// Use a darker foreground on light surfaces for small toolbar glyphs.
    package func symbolColor(dark: Bool) -> Color {
        let hex: Int = switch self {
        case .smartScan, .captures, .spaceLens, .wifiNetworks, .uninstaller, .updater:
            dark ? 0x84D6FF : 0x1555AC
        case .clips, .devControl, .skills, .extensions, .menuBar, .browserExtensions:
            dark ? 0xC2AEFF : 0x6038A7
        case .awake, .optimization, .maintenance, .projectJunk, .unusedApps:
            dark ? 0xFFBD75 : 0x984B09
        case .fileBrowser, .imageViewer, .finderActions, .largeOldFiles, .duplicates:
            dark ? 0x79EADF : 0x006D77
        case .archives, .privacy, .malwareRemoval, .aiBuilds, .shredder:
            dark ? 0xFFA1BA : 0xAF245E
        case .appPermissions, .systemJunk, .mailAttachments, .trashBins, .cleanHistory, .diskHogs:
            dark ? 0x7BE5AC : 0x0B714D
        case .settings: dark ? 0xCDD7ED : 0x40546F
        }
        return Color(red: Double(hex >> 16) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }
}
