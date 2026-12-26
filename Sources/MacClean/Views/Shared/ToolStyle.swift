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

/// Shared control sizes for tool panes. Keep alert, menu and toolbar controls native.
struct ToolActionStyle: ButtonStyle {
    enum Kind { case primary, secondary, destructive }
    private let kind: Kind
    private let compact: Bool
    @Environment(\.isEnabled) private var enabled
    @Environment(\.colorScheme) private var scheme

    init(_ kind: Kind, compact: Bool = false) {
        self.kind = kind
        self.compact = compact
    }

    private var color: Color {
        switch kind {
        case .primary: Color(red: 0.32, green: 0.30, blue: 0.82)
        case .destructive: Color(red: 0.79, green: 0.15, blue: 0.21)
        case .secondary: .primary
        }
    }

    func makeBody(configuration: Configuration) -> some View {
        let secondary = kind == .secondary || !enabled
        let shape = RoundedRectangle(cornerRadius: compact ? 8 : 10, style: .continuous)
        configuration.label
            .font(.system(size: compact ? 12 : 13, weight: .semibold))
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(enabled ? (secondary ? Color.primary : .white) : .secondary)
            .padding(.horizontal, compact ? 10 : 15)
            .padding(.vertical, 4)
            .frame(minHeight: compact ? 28 : 34)
            .contentShape(Rectangle())
            .background {
                if secondary {
                    shape.fill(Color.primary.opacity(scheme == .dark ? 0.10 : 0.055))
                } else {
                    shape.fill(color.gradient)
                }
            }
            .overlay {
                shape.strokeBorder(Color.primary.opacity(secondary ? 0.11 : 0.06))
                    .allowsHitTesting(false)
            }
            .brightness(configuration.isPressed ? -0.09 : 0)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
    }
}

struct ToolIconStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    var destructive = false

    func makeBody(configuration: Configuration) -> some View {
        let ink = destructive ? Color.red : Color.primary
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(ink.opacity(enabled ? 0.88 : 0.4))
            .frame(width: 28, height: 28)
            .background(ink.opacity(configuration.isPressed ? 0.18 : 0.07),
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
    }
}

/// One control owns the whole line, including the gap after the checkmark.
/// Do not use for rows containing other actions.
struct ToolRowToggleStyle: ToggleStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 10) {
                Image(systemName: configuration.isOn ? "checkmark.square.fill" : "square")
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(configuration.isOn ? Color.white : Color.secondary, Color.accentColor)
                    .font(.system(size: 17, weight: .medium))
                    .frame(width: 18)
                    .accessibilityHidden(true)
                configuration.label
            }
            .padding(.horizontal, 5)
            .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
            .background(configuration.isOn ? Color.accentColor.opacity(0.08) : .clear,
                        in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(enabled ? 1 : 0.6)
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.checkbox)
        }
    }
}
