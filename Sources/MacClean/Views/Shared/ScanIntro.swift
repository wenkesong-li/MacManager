import SwiftUI
import MacCleanKit

struct ToolGlyph: View {
    let item: SidebarItem
    let size: CGFloat

    var body: some View {
        Image(systemName: item.icon)
            .font(.system(size: size * 0.55, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(item.theme.buttonGradient, in: RoundedRectangle(cornerRadius: size * 0.28))
            .overlay {
                RoundedRectangle(cornerRadius: size * 0.28)
                    .stroke(.white.opacity(0.24), lineWidth: 0.6)
            }
            .shadow(color: item.theme.accentColor.opacity(0.24), radius: size * 0.12, y: size * 0.06)
            .accessibilityHidden(true)
    }
}

struct ScanIntro: View {
    @Environment(AppState.self) private var state
    let title: String
    let subtitle: String
    let theme: ModuleTheme
    let action: () -> Void

    var body: some View {
        ViewThatFits(in: .vertical) {
            content
            ScrollView { content.frame(maxWidth: .infinity) }
        }
    }

    private var content: some View {
        VStack(spacing: 18) {
            ScanArtwork(item: SidebarItem.allCases.first { $0.title == title } ?? state.selectedSidebarItem ?? .smartScan)
                .accessibilityHidden(true)
            Text(title).font(.system(size: 29, weight: .bold, design: .rounded))
            Text(subtitle).font(.title3).foregroundStyle(.secondary)
                .lineSpacing(4).frame(maxWidth: 410)
            ScanButton(theme: theme, action: action).padding(.top, 12)
        }
        .multilineTextAlignment(.center)
        .padding(32)
    }
}

/// Layered, scalable artwork for the different scan targets.
struct ScanArtwork: View {
    let item: SidebarItem

    private var symbols: [String] {
        switch item {
        case .mailAttachments: ["doc.richtext.fill", "photo.fill", "envelope.fill"]
        case .projectJunk: ["curlybraces", "terminal.fill", "shippingbox.fill"]
        case .trashBins: ["doc.fill", "photo.fill", "trash.fill"]
        case .malwareRemoval: ["ladybug.fill", "exclamationmark.triangle.fill", "shield.lefthalf.filled"]
        case .privacy: ["clock.fill", "globe", "hand.raised.fill"]
        case .largeOldFiles: ["film.fill", "clock.fill", "folder.fill"]
        case .duplicates: ["photo.fill", "photo.fill", "square.on.square.fill"]
        case .systemJunk: ["doc.text.fill", "gearshape.fill", "internaldrive.fill"]
        default: ["folder.fill", "doc.fill", item.icon]
        }
    }

    private var highlight: Color {
        switch item.theme {
        case .cleanup: .mint
        case .protection: .orange
        case .files: .cyan
        default: .indigo
        }
    }

    var body: some View {
        ZStack {
            Ellipse()
                .fill(RadialGradient(colors: [highlight.opacity(0.27), .clear],
                                     center: .center, startRadius: 5, endRadius: 121))
                .frame(width: 314, height: 230)
            plate(symbols[0], size: 79, colors: [Color.white, .cyan.opacity(0.72)], ink: .indigo)
                .rotationEffect(.degrees(-27)).offset(x: -66, y: -24)
            plate(symbols[1], size: 81, colors: [.indigo, .blue], ink: .white)
                .rotationEffect(.degrees(23)).offset(x: 65, y: -30)
            plate(symbols[2], size: 125, colors: [highlight, item.theme.accentColor], ink: .white)
                .rotationEffect(.degrees(-6)).offset(y: 13)
            Image(systemName: "sparkle").font(.system(size: 24)).foregroundStyle(highlight)
                .offset(x: -107, y: 42)
            Image(systemName: "sparkles").font(.system(size: 29)).foregroundStyle(.yellow)
                .offset(x: 39, y: -78)
            ZStack {
                Circle().fill(.white.opacity(0.75))
                Circle().strokeBorder(.white, lineWidth: 4)
                Image(systemName: "checkmark").font(.system(size: 18, weight: .heavy))
                    .foregroundStyle(item.theme.accentColor)
                Capsule().fill(.white.gradient).frame(width: 10, height: 27)
                    .rotationEffect(.degrees(-43)).offset(x: 22, y: 25)
            }
            .frame(width: 51, height: 51)
            .shadow(color: .black.opacity(0.24), radius: 6, y: 4)
            .offset(x: 66, y: 45)
        }
        .frame(width: 314, height: 201)
    }

    private func plate(_ symbol: String, size: CGFloat, colors: [Color], ink: Color) -> some View {
        let face = RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
        return ZStack {
            face.fill(colors.last ?? .clear).brightness(-0.14).offset(y: 6)
            face.fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
            face.strokeBorder(LinearGradient(colors: [.white.opacity(0.82), .white.opacity(0.08)],
                                            startPoint: .top, endPoint: .bottom), lineWidth: 1.6)
            Image(systemName: symbol)
                .font(.system(size: size * 0.44, weight: .semibold))
                .foregroundStyle(ink.gradient)
                .shadow(color: .black.opacity(0.18), radius: 3, y: 3)
        }
        .frame(width: size, height: size)
        .shadow(color: .black.opacity(0.18), radius: 11, y: 8)
    }
}
