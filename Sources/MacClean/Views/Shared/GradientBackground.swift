import AppKit
import SwiftUI
import MacCleanKit

extension Color {
    init(light: Color, dark: Color) {
        self = Color(nsColor: NSColor(name: nil) { appearance in
            let darkMode = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return NSColor(darkMode ? dark : light)
        })
    }
}

public enum ModuleTheme {
    case smartScan, cleanup, protection, performance, applications, files, settings

    public var accentColor: Color {
        switch self {
        case .smartScan, .cleanup: .managerAccent
        case .files: SidebarItem.captures.toolTint
        case .applications: SidebarItem.diskHogs.toolTint
        case .performance: SidebarItem.optimization.toolTint
        case .protection: SidebarItem.privacy.toolTint
        case .settings: .managerMuted
        }
    }

    public var colors: [Color] { [accentColor, accentColor.opacity(0.72)] }
    public var buttonColors: [Color] { colors }
    public var gradient: LinearGradient {
        LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }
    public var buttonGradient: LinearGradient { gradient }
}

public struct GradientBackgroundView: View {
    @AppStorage(ManagerTheme.key) private var design: ManagerTheme = .polar
    @AppStorage("removeBackgroundColors") private var neutral = false
    @Environment(\.accessibilityReduceTransparency) private var solid
    @Environment(\.reduceWorkspaceMotion) private var reduced
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var scheme

    public init(theme: ModuleTheme) {}

    public var body: some View {
        if neutral {
            Color(nsColor: .windowBackgroundColor)
        } else {
            design.canvas.overlay {
                if !solid && contrast != .increased {
                    let colors = design.highlights
                    let warm = design == .dawn
                    let night = scheme == .dark
                    Canvas { context, size in
                        let bounds = Path(CGRect(origin: .zero, size: size))
                        func wash(_ tint: Color, _ x: CGFloat, _ y: CGFloat, _ alpha: Double, _ radius: CGFloat) {
                            let center = CGPoint(x: size.width * x, y: size.height * y)
                            let paint = GraphicsContext.Shading.radialGradient(
                                Gradient(colors: [tint.opacity(alpha), tint.opacity(0)]),
                                center: center, startRadius: 0, endRadius: size.width * radius)
                            context.fill(bounds, with: paint)
                        }
                        // Keep the reading area quieter than the corners and
                        // the navigation rail, including on ultrawide screens.
                        wash(colors[0], 0.03, warm ? 0.04 : 0.96, night ? 0.51 : 0.37, 0.74)
                        wash(colors[1], warm ? 0.62 : 0.94, -0.04, night ? 0.46 : 0.34, 0.68)
                        wash(colors[2], 1.02, 1.07, night ? 0.35 : 0.29, 0.61)
                    }
                    .allowsHitTesting(false)
                }
            }
            .id(design)
            .transition(.opacity)
            .animation(reduced ? nil : .easeInOut(duration: 0.32), value: design)
        }
    }
}
