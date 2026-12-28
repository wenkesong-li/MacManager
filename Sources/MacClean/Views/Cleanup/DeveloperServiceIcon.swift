import SwiftUI

/// Service identity only. The row's switch and status describe the live process.
struct DeveloperServiceIcon: View {
    let name: String
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        symbol
            .frame(width: 28, height: 28)
            .accessibilityHidden(true)
    }

    @ViewBuilder private var symbol: some View {
        switch name.lowercased().prefix(while: { $0 != "@" && $0 != " " }) {
        case "nacos", "nginx":
            let nginx = name.lowercased().hasPrefix("nginx")
            Canvas { context, _ in
                let shape = nginx
                    ? polygon([(14, 1), (25.5, 7.5), (25.5, 20.5), (14, 27), (2.5, 20.5), (2.5, 7.5)])
                    : Path(roundedRect: CGRect(x: 2, y: 2, width: 24, height: 24), cornerRadius: 6)
                let color = nginx ? Color(red: 0.01, green: 0.62, blue: 0.27)
                                  : Color(red: 0.21, green: 0.41, blue: 0.91)
                context.fill(shape, with: .color(color))
                let letter = polygon([(9, 20), (9, 8), (19, 20), (19, 8)], close: false)
                context.stroke(letter, with: .color(.white), style: StrokeStyle(
                    lineWidth: nginx ? 3 : 2.4, lineCap: .round, lineJoin: .round))
            }
        case "redis", "valkey":
            Canvas { context, _ in
                for y: CGFloat in [18, 13, 8] {
                    let face = polygon([(1.5, y), (14, y + 5), (26.5, y), (26.5, y + 3),
                                        (14, y + 8), (1.5, y + 3)])
                    let top = polygon([(1.5, y), (14, y - 5), (26.5, y), (14, y + 5)])
                    context.fill(face, with: .color(Color(red: 0.66, green: 0.08, blue: 0.11)))
                    context.fill(top, with: .color(Color(red: 0.97, green: 0.22, blue: 0.20)))
                }
                context.fill(Path(ellipseIn: CGRect(x: 8, y: 7, width: 5, height: 2.5)), with: .color(.white))
                context.fill(polygon([(14, 7), (17, 5.5), (21, 7), (18, 8.5)]), with: .color(.white))
            }
        case "minio":
            Canvas { context, _ in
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
            Canvas { context, _ in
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
        case "postgresql", "postgres":
            glyph("p.circle.fill", .indigo)
        case "mariadb":
            glyph("m.circle.fill", .teal)
        case "mongodb", "mongod":
            glyph("leaf.fill", .green)
        case "apache", "httpd":
            glyph("pencil.tip", .pink)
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

    private func glyph(_ symbol: String, _ color: Color) -> some View {
        Image(systemName: symbol).resizable().scaledToFit()
            .foregroundStyle(color).frame(width: 23, height: 23)
    }

    private func polygon(_ points: [(CGFloat, CGFloat)], close: Bool = true) -> Path {
        Path { path in
            path.addLines(points.map { CGPoint(x: $0.0, y: $0.1) })
            if close { path.closeSubpath() }
        }
    }
}
