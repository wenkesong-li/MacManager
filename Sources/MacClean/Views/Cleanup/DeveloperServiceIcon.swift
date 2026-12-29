import SwiftUI

/// Service identity only. The row's switch and status describe the live process.
struct DeveloperServiceIcon: View {
    let name: String
    let size: CGFloat
    @Environment(\.colorScheme) private var scheme

    init(name: String, size: CGFloat = 28) {
        self.name = name
        self.size = size
    }

    var body: some View {
        symbol
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }

    @ViewBuilder private var symbol: some View {
        switch name.lowercased().prefix(while: { $0 != "@" && $0 != " " }) {
        case "nacos", "nacos-server":
            // Native rendering of the open loop used in the Nacos console favicon.
            mark { context in
                var ribbon = Path()
                ribbon.move(to: CGPoint(x: 12.35, y: 12.3))
                ribbon.addLine(to: CGPoint(x: 10.35, y: 10.3))
                ribbon.addArc(center: CGPoint(x: 6.65, y: 14), radius: 5.23,
                              startAngle: .degrees(-45), endAngle: .degrees(45), clockwise: true)
                ribbon.addLine(to: CGPoint(x: 17.65, y: 10.3))
                ribbon.addArc(center: CGPoint(x: 21.35, y: 14), radius: 5.23,
                              startAngle: .degrees(-135), endAngle: .degrees(135), clockwise: false)
                ribbon.addLine(to: CGPoint(x: 15.65, y: 15.7))
                let colors = Gradient(colors: [
                    Color(red: 0.26, green: 0.55, blue: 1),
                    Color(red: 0.14, green: 0.76, blue: 0.98),
                    Color(red: 0.06, green: 0.84, blue: 0.85)
                ])
                context.stroke(ribbon, with: .linearGradient(colors, startPoint: CGPoint(x: 0, y: 8),
                                                             endPoint: CGPoint(x: 28, y: 20)),
                               style: StrokeStyle(lineWidth: 2.85, lineCap: .butt, lineJoin: .round))
            }
        case "nginx":
            mark { context in
                let hex = polygon([(14, 0.8), (25.5, 7.4), (25.5, 20.6), (14, 27.2), (2.5, 20.6), (2.5, 7.4)])
                context.fill(hex, with: .color(Color(red: 0, green: 0.60, blue: 0.22)))
                let letter = polygon([(9.1, 20.2), (9.1, 7.8), (18.9, 20.2), (18.9, 7.8)], close: false)
                context.stroke(letter, with: .color(.white), style: StrokeStyle(
                    lineWidth: 2.75, lineCap: .round, lineJoin: .round))
            }
        case "valkey":
            mark { context in
                let vee = polygon([(1.2, 3.5), (8, 3.5), (14, 15), (20, 3.5), (26.8, 3.5), (14, 26)])
                context.fill(vee, with: .color(.cyan))
                context.fill(polygon([(1.2, 3.5), (8, 3.5), (17.4, 20), (14, 26)]), with: .color(.indigo))
            }
        case "redis", "redis-server":
            mark { context in
                for y: CGFloat in [17.8, 13, 8.2] {
                    let face = polygon([(1.5, y), (14, y + 5), (26.5, y), (26.5, y + 3),
                                        (14, y + 8), (1.5, y + 3)])
                    let top = polygon([(1.5, y), (14, y - 5), (26.5, y), (14, y + 5)])
                    context.fill(face, with: .color(Color(red: 0.75, green: 0.11, blue: 0.07)))
                    context.fill(polygon([(14, y + 5), (26.5, y), (26.5, y + 3), (14, y + 8)]),
                                 with: .color(Color(red: 0.58, green: 0.09, blue: 0.05)))
                    context.fill(top, with: .color(Color(red: 1, green: 0.25, blue: 0.19)))
                }
                context.fill(Path(ellipseIn: CGRect(x: 6, y: 7.1, width: 5.5, height: 2.4)), with: .color(.white))
                context.fill(polygon([(10, 6), (12.8, 5.8), (13.7, 4.5), (15.1, 5.8), (18, 6), (15.8, 6.8),
                                      (16, 7.8), (13.8, 7.2), (11.8, 7.8), (12.2, 6.7)]), with: .color(.white))
                context.fill(polygon([(11, 10.2), (15, 8.7), (19, 10.2), (15, 11.7)]), with: .color(.white))
                context.fill(polygon([(18, 8.7), (18, 6.4), (23.5, 8.5)]), with: .color(.black.opacity(0.65)))
            }
        case "minio":
            mark { context in
                let plum = scheme == .dark ? Color(red: 1, green: 0.41, blue: 0.55)
                                            : Color(red: 0.71, green: 0.05, blue: 0.23)
                var bird = Path()
                bird.move(to: CGPoint(x: 2, y: 11))
                bird.addCurve(to: CGPoint(x: 15, y: 10), control1: CGPoint(x: 7, y: 2),
                              control2: CGPoint(x: 15, y: 2))
                bird.addLine(to: CGPoint(x: 15, y: 13))
                bird.addLine(to: CGPoint(x: 26, y: 13))
                bird.addQuadCurve(to: CGPoint(x: 12, y: 21), control: CGPoint(x: 21, y: 22))
                bird.addLine(to: CGPoint(x: 7, y: 26))
                bird.addLine(to: CGPoint(x: 10, y: 19))
                bird.addLine(to: CGPoint(x: 10, y: 9))
                bird.closeSubpath()
                context.fill(bird, with: .color(plum))
                context.fill(polygon([(15, 13), (26, 13), (15, 18)]), with: .color(.pink))
                context.fill(Path(ellipseIn: CGRect(x: 9.5, y: 6, width: 2, height: 2)), with: .color(.white))
            }
        case "mysql", "mysqld":
            mark { context in
                let blue = scheme == .dark ? Color(red: 0.28, green: 0.77, blue: 1)
                                            : Color(red: 0.01, green: 0.46, blue: 0.65)
                var dolphin = Path()
                dolphin.move(to: CGPoint(x: 4, y: 18))
                dolphin.addQuadCurve(to: CGPoint(x: 10, y: 8), control: CGPoint(x: 5, y: 11))
                dolphin.addLine(to: CGPoint(x: 8, y: 3))
                dolphin.addQuadCurve(to: CGPoint(x: 15, y: 6), control: CGPoint(x: 13, y: 3))
                dolphin.addQuadCurve(to: CGPoint(x: 25, y: 12), control: CGPoint(x: 23, y: 5))
                dolphin.addLine(to: CGPoint(x: 28, y: 15))
                dolphin.addQuadCurve(to: CGPoint(x: 17, y: 13), control: CGPoint(x: 24, y: 16))
                dolphin.addLine(to: CGPoint(x: 15, y: 18))
                dolphin.addLine(to: CGPoint(x: 13, y: 13))
                dolphin.addQuadCurve(to: CGPoint(x: 6, y: 18), control: CGPoint(x: 8, y: 14))
                dolphin.addQuadCurve(to: CGPoint(x: 10, y: 24), control: CGPoint(x: 10, y: 19))
                dolphin.addLine(to: CGPoint(x: 5, y: 21))
                dolphin.addLine(to: CGPoint(x: 1, y: 24))
                dolphin.addQuadCurve(to: CGPoint(x: 4, y: 18), control: CGPoint(x: 1, y: 20))
                context.fill(dolphin, with: .color(blue))
                context.fill(Path(ellipseIn: CGRect(x: 20, y: 9.5, width: 2, height: 2)), with: .color(.white))
            }
        case "postgresql", "postgres", "psql":
            mark { context in
                let blue = Color(red: 0.19, green: 0.40, blue: 0.58)
                var ear = Path()
                ear.move(to: CGPoint(x: 13, y: 4))
                ear.addCurve(to: CGPoint(x: 5, y: 21), control1: CGPoint(x: -3, y: -4),
                             control2: CGPoint(x: 0, y: 12))
                ear.addQuadCurve(to: CGPoint(x: 13, y: 4), control: CGPoint(x: 12, y: 17))
                for side in [ear, ear.applying(CGAffineTransform(translationX: 28, y: 0).scaledBy(x: -1, y: 1))] {
                    context.fill(side, with: .color(blue))
                    context.stroke(side, with: .color(.white), lineWidth: 0.9)
                }
                var face = Path(roundedRect: CGRect(x: 7, y: 2, width: 15, height: 16), cornerRadius: 7)
                face.move(to: CGPoint(x: 12, y: 16))
                face.addCurve(to: CGPoint(x: 17, y: 26), control1: CGPoint(x: 12, y: 23),
                              control2: CGPoint(x: 12, y: 27))
                face.addQuadCurve(to: CGPoint(x: 19, y: 14), control: CGPoint(x: 20, y: 25))
                context.fill(face, with: .color(blue))
                context.stroke(face, with: .color(.white), lineWidth: 1)
                for x: CGFloat in [9.5, 17.5] {
                    context.fill(Path(ellipseIn: CGRect(x: x, y: 9, width: 2.2, height: 1.7)), with: .color(.white))
                }
            }
        case "mariadb":
            glyph("m.circle.fill", .teal)
        case "mongodb", "mongod", "mongodb-community":
            mark { context in
                var leaf = Path()
                leaf.move(to: CGPoint(x: 14, y: 0))
                leaf.addCurve(to: CGPoint(x: 14, y: 24), control1: CGPoint(x: 8, y: 7), control2: CGPoint(x: 4, y: 16))
                leaf.addCurve(to: CGPoint(x: 14, y: 0), control1: CGPoint(x: 24, y: 16), control2: CGPoint(x: 20, y: 7))
                context.fill(leaf, with: .color(Color(red: 0.13, green: 0.70, blue: 0.29)))
                context.fill(polygon([(14, 7), (13.2, 23), (14, 28), (14.8, 23)]), with: .color(.mint))
            }
        case "apache", "httpd":
            mark { context in
                let feather = polygon([(6, 27), (11, 16), (9, 18), (12, 9), (13, 11), (13.4, 6),
                                       (19, 1), (22, 2), (21, 8), (16, 11), (20, 10), (16, 17),
                                       (12, 18), (15, 18), (10, 21)])
                context.fill(feather, with: .linearGradient(Gradient(colors: [.orange, .pink, .purple]),
                    startPoint: CGPoint(x: 19, y: 1), endPoint: CGPoint(x: 8, y: 24)))
                context.stroke(polygon([(6, 27), (15, 11), (20, 4)], close: false),
                               with: .color(.indigo), lineWidth: 0.65)
            }
        case "memcached":
            glyph("memorychip.fill", .teal)
        case "caddy":
            glyph("lock.shield.fill", .cyan)
        case "node.js", "node":
            glyph("hexagon.fill", .green)
        case "java":
            glyph("cup.and.saucer.fill", .orange)
        case "go":
            glyph("hare.fill", .cyan)
        case "php":
            glyph("chevron.left.forwardslash.chevron.right", .indigo)
        default:
            glyph("server.rack", .secondary)
        }
    }

    /// Keep every path in a 28-point coordinate space and rasterize at the destination size.
    private func mark(_ draw: @escaping (inout GraphicsContext) -> Void) -> some View {
        Canvas { context, bounds in
            context.scaleBy(x: bounds.width / 28, y: bounds.height / 28)
            draw(&context)
        }
    }

    private func glyph(_ symbol: String, _ color: Color) -> some View {
        Image(systemName: symbol).resizable().scaledToFit()
            .foregroundStyle(color).frame(width: size * 0.84, height: size * 0.84)
    }

    private func polygon(_ points: [(CGFloat, CGFloat)], close: Bool = true) -> Path {
        Path { path in
            path.addLines(points.map { CGPoint(x: $0.0, y: $0.1) })
            if close { path.closeSubpath() }
        }
    }
}
