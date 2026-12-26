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
            ZStack {
                ForEach(0..<3) { index in
                    Circle()
                        .stroke(theme.accentColor.opacity(0.28 - Double(index) * 0.08), lineWidth: 1)
                        .frame(width: CGFloat(124 + index * 30))
                }
                ToolGlyph(item: SidebarItem.allCases.first { $0.title == title } ?? state.selectedSidebarItem ?? .smartScan, size: 86)
                    .rotationEffect(.degrees(-8))
                Image(systemName: "sparkle")
                    .font(.title).foregroundStyle(.cyan).offset(x: 66, y: -48)
            }.frame(width: 190, height: 190).accessibilityHidden(true)
            Text(title).font(.system(size: 29, weight: .bold, design: .rounded))
            Text(subtitle).font(.title3).foregroundStyle(.secondary)
                .lineSpacing(4).frame(maxWidth: 410)
            ScanButton(theme: theme, action: action).padding(.top, 12)
        }
        .multilineTextAlignment(.center)
        .padding(32)
    }
}
