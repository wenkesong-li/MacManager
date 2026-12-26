import SwiftUI

/// A compact page identity. Parent layouts own margins and trailing actions.
struct ToolHeader: View {
    let item: SidebarItem
    let subtitle: String

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            ToolGlyph(item: item, size: 46)
            VStack(alignment: .leading, spacing: 4) {
                Text(item.title)
                    .font(.system(size: 23, weight: .bold, design: .rounded))
                    .accessibilityAddTraits(.isHeader)
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct ToolSurface: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @AppStorage("removeBackgroundColors") private var neutral = false

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 17, style: .continuous)
        content
            .background {
                if reduceTransparency || neutral {
                    shape.fill(Color(nsColor: .controlBackgroundColor))
                } else {
                    shape.fill(.white.opacity(scheme == .dark ? 0.061 : 0.68))
                }
            }
            .overlay {
                shape.strokeBorder(.primary.opacity(scheme == .dark ? 0.09 : 0.065))
                    .allowsHitTesting(false)
            }
    }
}

extension View {
    func toolSurface() -> some View { modifier(ToolSurface()) }
}
