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
                        wash(colors[0], 0.1, warm ? 0.18 : 0.91, night ? 0.55 : 0.44, 0.72)
                        wash(colors[1], warm ? 0.64 : 0.93, 0.06, night ? 0.56 : 0.42, 0.65)
                        wash(colors[2], 0.92, 0.93, night ? 0.44 : 0.41, 0.64)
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
