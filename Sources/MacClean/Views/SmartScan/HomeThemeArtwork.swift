import MacCleanKit
import SwiftUI

/// Keep the complex path geometry out of the animation state. Only the
/// flattened layer moves, leaving the capacity text and hit area stationary.
struct HomeThemeArtwork: View {
    let theme: ManagerTheme
    @Environment(\.reduceWorkspaceMotion) private var reduce
    @Environment(\.moduleIsSelected) private var selected
    @Environment(\.scenePhase) private var phase
    @Environment(\.colorScheme) private var scheme
    @Environment(\.controlActiveState) private var window
    @State private var inViewport = true

    private var active: Bool { !reduce && selected && phase == .active && window != .inactive && inViewport }

    var body: some View {
        if #available(macOS 15, *) {
            artwork.onScrollVisibilityChange(threshold: 0.12) { inViewport = $0 }
        } else {
            artwork
        }
    }

    private var artwork: some View {
        Group {
            if active {
                HomeArtworkLayer(theme: theme, dark: scheme == .dark)
                    .equatable()
                    .modifier(HomeArtworkMotion(theme: theme))
                    .id(theme)
            } else {
                HomeArtworkLayer(theme: theme, dark: scheme == .dark).equatable()
            }
        }
        .accessibilityHidden(true)
    }
}

private struct HomeArtworkMotion: ViewModifier {
    let theme: ManagerTheme
    @State private var floating = false
    @State private var hovered = false

    func body(content: Content) -> some View {
        ZStack {
            content
                .drawingGroup()
                .rotationEffect(.degrees(floating ? angle : 0))
                .offset(y: floating ? lift : 0)
                .animation(cycle, value: floating)
                .rotationEffect(.degrees(hovered ? (theme == .polar ? 21 : 4) : 0))
                .scaleEffect(hovered ? 1.035 : 1)
                .animation(.smooth(duration: 0.56), value: hovered)
        }
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
        .onAppear { floating = true }
    }

    private var angle: Double {
        switch theme {
        case .glacier: -2
        case .polar: 360
        case .dawn: 8
        }
    }

    private var lift: CGFloat {
        switch theme {
        case .glacier: -7
        case .polar: 0
        case .dawn: -4
        }
    }

    private var cycle: Animation {
        switch theme {
        case .glacier: .easeInOut(duration: 3.1).repeatForever(autoreverses: true)
        case .polar: .linear(duration: 56).repeatForever(autoreverses: false)
        case .dawn: .easeInOut(duration: 4.3).repeatForever(autoreverses: true)
        }
    }
}

private struct HomeArtworkLayer: View, Equatable {
    let theme: ManagerTheme
    let dark: Bool

    var body: some View {
        let mark = Image(nsImage: ManagerMark.template).renderingMode(.template)
        Canvas { graphics, size in
            graphics.translateBy(x: size.width / 2, y: size.height / 2)
            switch theme {
            case .glacier:
                let scale = min(size.width / 430, size.height / 312)
                graphics.scaleBy(x: scale, y: scale)
                graphics.rotate(by: .degrees(-9))
                graphics.translateBy(x: -220, y: -145)
                Self.drawStack(&graphics, mark: mark)
            case .polar:
                let scale = min(size.width, size.height) / 298
                graphics.scaleBy(x: scale, y: scale)
                let colors: [Color] = dark
                    ? [Self.rgb(0xadfaff), Self.rgb(0x76bfff), Self.rgb(0xb393ff), Self.rgb(0xfb91fb)]
                    : [Self.rgb(0x00a4b6), Self.rgb(0x1770f2), Self.rgb(0x7946e0), Self.rgb(0xcf3aaf)]
                let spectrum = GraphicsContext.Shading.linearGradient(Gradient(colors: colors),
                    startPoint: CGPoint(x: -120, y: -140), endPoint: CGPoint(x: 18, y: 129))
                for path in Self.halo {
                    graphics.opacity = path.opacity
                    graphics.stroke(path.shape, with: spectrum, lineWidth: 0.88)
                }
            case .dawn:
                let scale = min(size.width / 452, size.height / 314)
                graphics.scaleBy(x: scale, y: scale)
                graphics.rotate(by: .degrees(-14))
                let sunset = GraphicsContext.Shading.linearGradient(
                    Gradient(stops: [.init(color: Self.rgb(0xffb445), location: 0),
                                     .init(color: Self.rgb(0xff695a), location: 0.33),
                                     .init(color: Self.rgb(0xffbe89), location: 0.46),
                                     .init(color: Self.rgb(0xfc4b6e), location: 0.615),
                                     .init(color: Self.rgb(0xb660ff), location: 0.8),
                                     .init(color: Self.rgb(0x6886ff), location: 1)]),
                    startPoint: CGPoint(x: -202, y: -148), endPoint: CGPoint(x: 155, y: 145))
                let light = GraphicsContext.Shading.linearGradient(Gradient(colors: [.white, Self.rgb(0x84edff)]),
                    startPoint: CGPoint(x: -150, y: -135), endPoint: CGPoint(x: 154, y: 132))
                for (i, path) in Self.ribbon.enumerated() {
                    graphics.opacity = path.opacity
                    graphics.stroke(path.shape, with: i.isMultiple(of: 15) ? light : sunset,
                                    lineWidth: i.isMultiple(of: 9) ? 2.4 : 1.8)
                }
            }
        }
        .shadow(color: theme == .glacier ? .blue.opacity(0.30) : theme == .polar ? .purple.opacity(0.46) : .pink.opacity(0.25),
                radius: theme == .polar ? 8 : 14, y: theme == .polar ? 0 : 12)
    }

    private static func rgb(_ code: Int) -> Color {
        Color(red: Double(code >> 16) / 255, green: Double(code >> 8 & 255) / 255, blue: Double(code & 255) / 255)
    }

    private static func drawStack(_ context: inout GraphicsContext, mark: Image) {
        let chassis = Path { p in
            p.move(to: CGPoint(x: 199, y: 16))
            p.addQuadCurve(to: CGPoint(x: 241, y: 16), control: CGPoint(x: 220, y: 6))
            p.addLine(to: CGPoint(x: 406, y: 94))
            p.addQuadCurve(to: CGPoint(x: 406, y: 117), control: CGPoint(x: 429, y: 105))
            p.addLine(to: CGPoint(x: 241, y: 197))
            p.addQuadCurve(to: CGPoint(x: 199, y: 197), control: CGPoint(x: 219, y: 208))
            p.addLine(to: CGPoint(x: 34, y: 117))
            p.addQuadCurve(to: CGPoint(x: 34, y: 94), control: CGPoint(x: 10, y: 105))
            p.closeSubpath()
        }
        let rim = GraphicsContext.Shading.linearGradient(Gradient(stops: [
            .init(color: rgb(0x38deff), location: 0), .init(color: rgb(0x3288ff), location: 0.18),
            .init(color: rgb(0x3248ee), location: 0.46), .init(color: rgb(0x716bff), location: 0.5),
            .init(color: rgb(0x3854ef), location: 0.58), .init(color: rgb(0x387bff), location: 0.9),
            .init(color: rgb(0x97e7ff), location: 1)]),
            startPoint: CGPoint(x: 22, y: 0), endPoint: CGPoint(x: 418, y: 0))
        let plate = GraphicsContext.Shading.linearGradient(Gradient(stops: [
            .init(color: rgb(0xddffff), location: 0), .init(color: rgb(0x7be8ff), location: 0.27),
            .init(color: rgb(0x479afb), location: 0.58), .init(color: rgb(0x6e76fb), location: 1)]),
            startPoint: CGPoint(x: 109, y: 17), endPoint: CGPoint(x: 281, y: 192))
        for level in (0...2).reversed() {
            var layer = context
            layer.translateBy(x: 0, y: CGFloat(level) * 45)
            layer.fill(chassis, with: rim)
            for i in 0..<3 {
                layer.fill(Path(ellipseIn: CGRect(x: 348 - 10 * i, y: 139 + 5 * i, width: 5, height: 5)), with: .color(.white))
            }
            layer.translateBy(x: 0, y: -13)
            layer.opacity = 0.94 - Double(level) * 0.08
            layer.fill(chassis, with: plate)
            layer.opacity = 1
            layer.stroke(chassis, with: .color(.white.opacity(0.94)), lineWidth: 2)
            layer.stroke(chassis.applying(.init(translationX: 22, y: 11).scaledBy(x: 0.90, y: 0.90)),
                         with: .color(.white.opacity(0.52)), lineWidth: 1.1)
            if level == 0 {
                // Stamp the actual menu glyph onto the upper glass plate.
                var symbol = layer.resolve(mark)
                symbol.shading = .color(.white)
                layer.concatenate(CGAffineTransform(a: 1.815, b: 0.855, c: -1.815, d: 0.855, tx: 220, ty: 51))
                layer.draw(symbol, in: CGRect(x: 0, y: 0, width: 65, height: 64))
            }
        }
    }

    private struct Strand {
        let shape: Path
        let opacity: Double
    }

    private static let halo: [Strand] = {
        var lines = [Strand]()
        for group in 0..<3 {
            let rotation = 0.24 + Double(group) * 21 * .pi / 180
            let phase = Double(group) * 2 * .pi / 3
            for index in 0..<46 {
                let t = Double(index) / 45
                let q = 2.6 * (t - 0.5)
                let shape = closedCurve(steps: 168) { a in
                    let r = 104 + 37 * cos(3 * a + phase + q) + 5 * sin(5 * a + q)
                    return CGPoint(x: r * cos(a + rotation), y: r * sin(a + rotation))
                }
                lines.append(Strand(shape: shape, opacity: 0.13 + 0.54 * pow(abs(2 * t - 1), 6)))
            }
        }
        return lines
    }()

    private static let ribbon: [Strand] = {
        var lines = [Strand]()
        for index in 0..<110 {
            let t = Double(index) / 109
            let u = 2 * Double.pi * t
            let shape = closedCurve(steps: 180) { a in
                let r = 134 + 41 * cos(3 * a + u) + 13 * cos(2 * a)
                return CGPoint(x: 1.2 * r * cos(a - 0.37), y: 0.78 * r * sin(a - 0.37) + 26 * sin(3 * a + u))
            }
            lines.append(Strand(shape: shape, opacity: 0.33 + 0.55 * pow(abs(2 * t - 1), 6)))
        }
        return lines
    }()

    private static func closedCurve(steps: Int, point: (Double) -> CGPoint) -> Path {
        var shape = Path()
        shape.addLines((0..<steps).map { point(Double($0) * 2 * .pi / Double(steps)) })
        shape.closeSubpath()
        return shape
    }
}
