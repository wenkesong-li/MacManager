import SwiftUI

/// A short entrance and pointer-driven motion. No animation clock runs while idle.
struct AuroraField: View {
    @Environment(\.reduceWorkspaceMotion) private var reduce
    @Environment(\.moduleIsSelected) private var selected
    @Environment(\.scenePhase) private var phase
    @AppStorage("removeBackgroundColors") private var plain = false
    @State private var arrived = false
    @State private var drift: CGFloat = 0

    var body: some View {
        GeometryReader { proxy in
            // Dim the strands behind both text columns on a narrow window.
            let edge = min(0.39, max(0.22, 204 / max(1, proxy.size.width)))
            let responding = selected && !reduce && phase == .active && !plain
            ZStack {
                if plain {
                    Color(nsColor: .controlBackgroundColor)
                } else {
                    Color(red: 0.042, green: 0.055, blue: 0.134)
                    RadialGradient(colors: [Color(red: 0.15, green: 0.13, blue: 0.46), .clear],
                                   center: .init(x: 0.50, y: 0.38), startRadius: 0, endRadius: proxy.size.width * 0.53)
                    Filaments(bend: responding ? drift + (arrived ? 0 : 0.48) : 0)
                        .animation(responding ? .smooth(duration: 0.62) : nil, value: drift)
                        .animation(responding ? .easeOut(duration: 1.25) : nil, value: arrived)
                        .mask(LinearGradient(stops: [
                            .init(color: .white.opacity(0.045), location: 0),
                            .init(color: .white.opacity(0.16), location: edge),
                            .init(color: .white, location: min(0.48, edge + 0.15)),
                            .init(color: .white, location: max(0.52, 0.85 - edge)),
                            .init(color: .white.opacity(0.16), location: 1 - edge),
                            .init(color: .white.opacity(0.035), location: 1)
                        ], startPoint: .leading, endPoint: .trailing))
                }
            }
            .onContinuousHover { event in
                guard responding else { return }
                switch event {
                case .active(let point):
                    let difference = point.y / max(1, proxy.size.height) - 0.5
                    drift = (difference * 16).rounded() / 28
                case .ended: drift = 0
                }
            }
            .onAppear { arrived = true }
            .onChange(of: responding) { _, enabled in if !enabled { drift = 0 } }
        }
        .accessibilityHidden(true)
    }
}

/// Two continuous families of cubic paths twist around a common centerline.
/// The bright edge is a separate stroke so it remains crisp on Retina screens.
private struct Filaments: View, Animatable {
    nonisolated var bend: CGFloat
    nonisolated var animatableData: CGFloat {
        get { bend }
        set { bend = newValue }
    }

    var body: some View {
        Canvas { graphics, size in
            let w = size.width, h = size.height
            func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * w, y: y * h) }
            let blue = Color(red: 0.055, green: 0.46, blue: 1)
            let aqua = Color(red: 0.20, green: 1, blue: 0.98)
            let violet = Color(red: 0.52, green: 0.20, blue: 1)
            let rose = Color(red: 0.96, green: 0.47, blue: 1)
            let shading = GraphicsContext.Shading.linearGradient(
                Gradient(colors: [blue, aqua, blue, violet, rose, blue]),
                startPoint: point(0.29, 0.93), endPoint: point(0.74, 0.24))
            graphics.blendMode = .plusLighter
            for band in 0..<2 {
                let count = band == 0 ? 48 : 31
                for i in 0...count {
                    let t = CGFloat(i) / CGFloat(count)
                    let d = bend * sin(.pi * (0.36 + 0.55 * t))
                    var line = Path()
                    if band == 0 {
                        line.move(to: point(0, 0.77))
                        line.addCurve(to: point(0.46 + 0.086 * t, 0.25 + 0.49 * t + d),
                                      control1: point(0.34, 0.53 + 0.27 * t),
                                      control2: point(0.31 + 0.06 * t, 1.53 - 0.94 * t))
                        line.addCurve(to: point(1, 0.37),
                                      control1: point(0.55 + 0.05 * t, -0.41 + 0.73 * t + d),
                                      control2: point(0.67, 0.89 - 0.72 * t))
                    } else {
                        line.move(to: point(0.12, 0.43))
                        line.addCurve(to: point(0.54, 0.72 - 0.48 * t - d),
                                      control1: point(0.38, 0.89 - 0.7 * t),
                                      control2: point(0.45, -0.56 + 1.48 * t - d))
                        line.addCurve(to: point(0.94, 0.66),
                                      control1: point(0.63, 1.6 - 1.24 * t),
                                      control2: point(0.65, 0.14 + 0.42 * t))
                    }
                    if i == 0 || i == count {
                        graphics.drawLayer { glow in
                            glow.addFilter(.blur(radius: 12))
                            glow.opacity = 0.49
                            glow.stroke(line, with: shading, lineWidth: 12)
                        }
                    }
                    var stroke = graphics
                    stroke.opacity = (band == 0 ? 0.21 : 0.15) + 0.55 * pow(Double(2 * t - 1), 4.0)
                    stroke.stroke(line, with: shading, lineWidth: i == 0 ? 1.7 : 0.78)
                }
            }
            for i in 0..<54 {
                let x = 0.28 + CGFloat((i * 257) % 409) / 910
                let y = CGFloat((i * 73) % 137) / 137
                let dot = point(x, y + 0.1 * bend)
                let size: CGFloat = i.isMultiple(of: 6) ? 2 : 1.1
                graphics.fill(Path(ellipseIn: CGRect(x: dot.x, y: dot.y, width: size, height: size)),
                              with: .color(.white.opacity(i.isMultiple(of: 4) ? 0.65 : 0.3)))
            }
        }
    }
}
