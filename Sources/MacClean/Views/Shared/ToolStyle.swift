import SwiftUI
import MacCleanKit

extension Color {
    static var managerAccent: Color { ManagerTheme.current.accent }
    static var managerFill: Color { ManagerTheme.current.fill }
    static var managerPanel: Color { ManagerTheme.current.panel }
    static var managerCanvas: Color { ManagerTheme.current.canvas }
    static var managerMuted: Color { ManagerTheme.current.muted }
}

extension SidebarItem {
    var toolSymbol: String {
        switch self {
        case .smartScan: "desktopcomputer"
        case .systemJunk: "sparkles"
        case .diskHogs: "terminal"
        case .uninstaller: "square.grid.2x2"
        case .privacy: "lock.shield"
        case .optimization: "waveform.path.ecg"
        case .captures: "viewfinder"
        case .archives: "doc.zipper"
        case .finderActions: "cursorarrow.click.2"
        case .menuBar: "menubar.rectangle"
        case .spaceLens: "internaldrive"
        default: icon
        }
    }

    var toolTint: Color {
        switch sidebarParent {
        case .systemJunk, .smartScan, .spaceLens, .clips: .managerAccent
        case .diskHogs, .uninstaller, .fileBrowser, .captures:
            Color(light: Color(red: 0, green: 0.398, blue: 0.55), dark: .cyan)
        case .awake, .archives, .optimization:
            Color(light: Color(red: 0.67, green: 0.23, blue: 0.35), dark: .pink)
        default: Color(light: Color(red: 0.38, green: 0.29, blue: 0.65),
                       dark: Color(red: 0.79, green: 0.70, blue: 1.0))
        }
    }
}

struct ToolHeader: View {
    let item: SidebarItem
    let subtitle: String

    var body: some View {
        HStack(spacing: 11) {
            ViewThatFits(in: .horizontal) {
                Image(systemName: item.toolSymbol)
                    .symbolRenderingMode(.hierarchical)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(item.toolTint)
                    .frame(width: 38, height: 38)
                    .background {
                        let tile = RoundedRectangle(cornerRadius: 12, style: .continuous)
                        tile.fill(item.toolTint.opacity(0.105).gradient)
                            .overlay(tile.strokeBorder(item.toolTint.opacity(0.19)))
                    }
                    .accessibilityHidden(true)
                EmptyView()
            }.layoutPriority(-1)
            heading
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(item.title)
                .font(.system(size: 22, weight: .semibold, design: .rounded))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if !subtitle.isEmpty {
                Text(subtitle)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Color.managerMuted)
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.leading)
            }
        }
    }
}

private struct ToolSurface: ViewModifier {
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @AppStorage(ManagerTheme.materialKey) private var opacity = ManagerTheme.defaultMaterial
    @AppStorage("removeBackgroundColors") private var neutral = false

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 17, style: .continuous)
        let solid = reduceTransparency || contrast == .increased || neutral
        let strength = solid ? 1 : min(max(opacity, 0.25), 1)
        let dark = scheme == .dark
        let color = neutral ? Color(nsColor: .controlBackgroundColor) : Color.managerPanel
        content
            .background {
                if !solid && strength < 1 {
                    shape.fill(.ultraThinMaterial).opacity(0.28)
                }
                shape.fill(color.opacity(strength))
            }
            .overlay {
                shape.strokeBorder(solid ? Color.primary.opacity(contrast == .increased ? 0.48 : 0.13)
                                   : Color.white.opacity(dark ? 0.13 : 0.73), lineWidth: 1)
                    .allowsHitTesting(false)
            }
    }
}

extension View {
    func toolSurface() -> some View { modifier(ToolSurface()) }
}

/// State belongs to the individual control, even when a toolbar supplies the style.
struct ToolFeedback: ViewModifier {
    let radius: CGFloat
    var pressed = false
    var tint: Color = .primary
    @Environment(\.isEnabled) private var enabled
    @Environment(\.isFocused) private var focused
    @Environment(\.reduceWorkspaceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var hover = false

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let highlight = enabled && hover
        let ring = enabled && focused
        content
            .overlay {
                shape.fill(tint.opacity(enabled && pressed ? 0.14 : highlight ? 0.075 : 0))
                    .overlay(shape.strokeBorder(ring ? Color.managerAccent : tint.opacity(
                        highlight ? 0.21 : (contrast == .increased && enabled ? 0.44 : 0)), lineWidth: ring ? 2 : 1))
                    .allowsHitTesting(false)
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: highlight)
            .animation(reduceMotion ? nil : .spring(duration: 0.20, bounce: 0.18)) { layer in
                layer.scaleEffect(pressed && enabled && !reduceMotion ? 0.972 : 1)
            }
            .onHover { hover = $0 }
    }
}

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

    func makeBody(configuration: Configuration) -> some View {
        let secondary = kind == .secondary
        let radius: CGFloat = compact ? 10 : 13
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let fill = kind == .destructive ? Color(red: 0.765, green: 0.145, blue: 0.18) : .managerFill
        let neutral = scheme == .light ? Color.managerMuted.opacity(0.068) : Color.white.opacity(0.073)
        configuration.label
            .font(.system(size: compact ? 12 : 13, weight: secondary ? .medium : .semibold))
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(enabled ? (secondary ? Color.primary : .white) : Color.secondary)
            .padding(.horizontal, compact ? 10 : 14)
            .padding(.vertical, 4)
            .frame(minHeight: compact ? 28 : 34)
            .background {
                if enabled && kind == .primary {
                    shape.fill(ManagerTheme.current.actionGradient)
                        .overlay(shape.strokeBorder(.white.opacity(0.22)))
                } else {
                    shape.fill(enabled ? (secondary ? neutral : fill) : Color.primary.opacity(0.045))
                }
            }
            .overlay {
                shape.strokeBorder(Color.primary.opacity(secondary && enabled ? 0.065 : 0.035))
                    .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
            .modifier(ToolFeedback(radius: radius, pressed: configuration.isPressed,
                                   tint: secondary ? .managerAccent : .white))
    }
}

struct ToolIconStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    var destructive = false
    var compact = false

    func makeBody(configuration: Configuration) -> some View {
        let ink = destructive ? Color.red : Color.primary
        let side: CGFloat = compact ? 26 : 32
        configuration.label
            .font(.system(size: compact ? 12 : 14, weight: .medium))
            .foregroundStyle(ink.opacity(enabled ? 0.85 : 0.35))
            .frame(width: side, height: side)
            .background(ink.opacity(compact || !enabled ? 0 : 0.055),
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
            .modifier(ToolFeedback(radius: compact ? 6 : 8, pressed: configuration.isPressed,
                                   tint: destructive ? .red : .managerAccent))
    }
}

/// Search remains scoped to its pane, including when several retained pages are mounted.
struct ToolSearchField: View {
    @Environment(\.moduleIsSelected) private var isSelected
    let prompt: String
    @Binding var text: String
    @FocusState private var focused: Bool
    init(_ prompt: String, text: Binding<String>) {
        self.prompt = prompt
        _text = text
    }

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(focused ? Color.managerAccent : .managerMuted)
                .accessibilityHidden(true)
            TextField(prompt, text: $text)
                .textFieldStyle(.plain)
                .focused($focused)
                .accessibilityLabel(prompt)
                .onExitCommand { if text.isEmpty { focused = false } else { text = "" } }
            Button { text = ""; focused = true } label: {
                Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
            }
            .buttonStyle(ToolIconStyle(compact: true))
            .help(L10n.tr("清空搜索", "Clear search"))
            .accessibilityLabel(L10n.tr("清空搜索", "Clear search"))
            .opacity(text.isEmpty ? 0 : 1)
            .disabled(text.isEmpty)
            .accessibilityHidden(text.isEmpty)
        }
        .padding(.leading, 10).padding(.trailing, 5)
        .frame(minWidth: 90, minHeight: 32)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(focused ? Color.managerAccent : .primary.opacity(0.095), lineWidth: focused ? 1.5 : 1)
                .allowsHitTesting(false)
        }
        .contentShape(Rectangle())
        .onTapGesture { focused = true }
        .onChange(of: isSelected) { _, visible in
            if !visible { focused = false }
        }
    }
}

/// One control owns the whole line, including the gap after the checkmark.
struct ToolRowToggleStyle: ToggleStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 10) {
                Image(systemName: configuration.isOn ? "checkmark.square.fill" : "square")
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(configuration.isOn ? Color.white : Color.secondary, Color.managerFill)
                    .font(.system(size: 17, weight: .medium))
                    .frame(width: 18)
                    .accessibilityHidden(true)
                configuration.label
            }
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
            .background(configuration.isOn ? Color.managerAccent.opacity(0.08) : .clear,
                        in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .modifier(ToolFeedback(radius: 8, tint: .managerAccent))
        .opacity(enabled ? 1 : 0.6)
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.checkbox)
        }
    }
}
