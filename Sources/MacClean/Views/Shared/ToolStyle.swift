import SwiftUI
import MacCleanKit

extension Color {
    static var managerAccent: Color { ManagerTheme.current.accent }
    static var managerFill: Color { ManagerTheme.current.fill }
    static var managerPanel: Color { ManagerTheme.current.panel }
    static var managerCanvas: Color { ManagerTheme.current.canvas }
    static var managerMuted: Color { ManagerTheme.current.muted }
    static var toolWarning: Color {
        Color(light: Color(red: 0.58, green: 0.26, blue: 0.04),
              dark: Color(red: 1, green: 0.76, blue: 0.43))
    }
    static var toolDanger: Color {
        Color(light: Color(red: 0.69, green: 0.085, blue: 0.16),
              dark: Color(red: 1, green: 0.57, blue: 0.62))
    }
}

extension SidebarItem {
    var toolSymbol: String { icon }

    var toolTint: Color {
        Color(light: symbolColor(dark: false), dark: symbolColor(dark: true))
    }
}

struct ToolHeader: View {
    let item: SidebarItem
    let subtitle: String

    var body: some View {
        HStack(spacing: 12) {
            ViewThatFits(in: .horizontal) {
                ToolGlyph(item: item, size: 40)
                EmptyView()
            }.layoutPriority(-1)
            heading
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(item.title)
                .font(.system(size: 21, weight: .bold, design: .rounded))
                .lineLimit(2).minimumScaleFactor(0.88)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .help(item.title)
            if !subtitle.isEmpty {
                Text(subtitle)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Color.managerMuted)
                    .lineSpacing(1.5)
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
        let edge = solid
            ? [Color.primary.opacity(contrast == .increased ? 0.50 : 0.15)]
            : [Color.white.opacity(dark ? 0.21 : 0.94), Color.white.opacity(dark ? 0.09 : 0.64),
               dark ? Color.white.opacity(0.12) : Color.managerMuted.opacity(0.15)]
        content
            .background {
                if !solid && strength < 1 {
                    shape.fill(.ultraThinMaterial).opacity(0.24)
                }
                shape.fill(color.opacity(strength))
                if !solid && strength < 1 {
                    shape.fill(LinearGradient(colors: [.white.opacity(dark ? 0.043 : 0.23), .clear],
                                              startPoint: .top, endPoint: .bottom))
                }
            }
            .overlay {
                shape.strokeBorder(LinearGradient(colors: edge, startPoint: .topLeading,
                                                   endPoint: .bottomTrailing), lineWidth: 1)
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
        let border = enabled && contrast == .increased ? 0.5 : (highlight ? 0.24 : 0)
        let ring = enabled && focused
        let edge = ring ? Color.managerAccent : tint.opacity(border)
        content
            .overlay {
                shape.fill(tint.opacity(enabled && pressed ? 0.13 : highlight ? 0.08 : 0))
                    .overlay(shape.strokeBorder(edge, lineWidth: ring ? 2 : 1))
                    .allowsHitTesting(false)
            }
            .overlay {
                if ring {
                    shape.stroke(Color.managerPanel, lineWidth: 1).padding(-1)
                        .allowsHitTesting(false)
                }
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: highlight)
            .animation(reduceMotion ? nil : .spring(duration: 0.20, bounce: 0.18)) { layer in
                layer.scaleEffect(pressed && enabled && !reduceMotion ? 0.972 : 1)
            }
            .onHover { hover = $0 }
            .onDisappear { hover = false }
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
        let danger = kind == .destructive || configuration.role == .destructive
        let secondary = kind == .secondary && !danger
        let radius: CGFloat = compact ? 8 : 10
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let fill = danger ? Color(red: 0.765, green: 0.145, blue: 0.18) : .managerFill
        let neutral = scheme == .light ? Color.managerPanel.opacity(0.64) : Color.white.opacity(0.085)
        configuration.label
            .font(.system(size: compact ? 12 : 13, weight: secondary ? .medium : .semibold))
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(enabled ? (secondary ? Color.primary : .white) : Color.managerMuted.opacity(0.76))
            .padding(.horizontal, compact ? 10 : 14)
            .padding(.vertical, 4)
            .frame(minHeight: compact ? 29 : 35)
            .background {
                if enabled && kind == .primary && !danger {
                    shape.fill(ManagerTheme.current.actionGradient)
                        .overlay(shape.strokeBorder(.white.opacity(0.22)))
                } else {
                    shape.fill(enabled ? (secondary ? neutral : fill) : Color.primary.opacity(0.045))
                }
            }
            .overlay {
                shape.strokeBorder(Color.primary.opacity(secondary && enabled ? 0.115 : 0.045))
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
        let danger = destructive || configuration.role == .destructive
        let ink = danger ? Color.toolDanger : Color.primary
        let side: CGFloat = compact ? 26 : 32
        configuration.label
            .font(.system(size: compact ? 12 : 14, weight: .medium))
            .foregroundStyle(ink.opacity(enabled ? 0.90 : 0.46))
            .frame(width: side, height: side)
            .background(ink.opacity(compact || !enabled ? 0 : 0.065),
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
            .modifier(ToolFeedback(radius: compact ? 6 : 8, pressed: configuration.isPressed,
                                   tint: danger ? .red : .managerAccent))
    }
}

/// Search remains scoped to its pane, including when several retained pages are mounted.
struct ToolSearchField: View {
    @Environment(\.moduleIsSelected) private var isSelected
    @Environment(\.colorSchemeContrast) private var contrast
    let prompt: String
    @Binding var text: String
    @FocusState private var focused: Bool
    init(_ prompt: String, text: Binding<String>) {
        self.prompt = prompt
        _text = text
    }

    var body: some View {
        HStack(spacing: 6) {
            ManagerSymbol("magnifyingglass")
                .foregroundStyle(focused ? Color.managerAccent : .managerMuted)
                .accessibilityHidden(true)
            TextField(prompt, text: $text)
                .textFieldStyle(.plain)
                .focused($focused)
                .accessibilityLabel(prompt)
                .onExitCommand { if text.isEmpty { focused = false } else { text = "" } }
            Button { text = ""; focused = true } label: {
                ManagerSymbol("xmark.circle.fill").foregroundStyle(.secondary)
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
        .background(Color.managerPanel.opacity(focused ? 0.84 : 0.52), in: RoundedRectangle(cornerRadius: 9))
        .overlay {
            RoundedRectangle(cornerRadius: 9)
                .strokeBorder(focused ? Color.managerAccent : Color.primary.opacity(contrast == .increased ? 0.50 : 0.14),
                              lineWidth: focused ? 2 : 1)
                .allowsHitTesting(false)
        }
        .contentShape(Rectangle())
        .onTapGesture { if isSelected { focused = true } }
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
                    .foregroundStyle(configuration.isOn ? Color.white : Color.managerMuted, Color.managerFill)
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

/// Keep search and empty states in the same language as the active workspace.
struct ToolEmptyState: View {
    let title: String
    let symbol: String
    let detail: Text?

    init(_ title: String, symbol: String, description: Text? = nil) {
        self.title = title
        self.symbol = symbol
        self.detail = description
    }

    static func search(text: String) -> ToolEmptyState {
        let title = L10n.tr("没有匹配项", "No matches", "Нет совпадений")
        let tip = L10n.tr("请更改关键词或范围。", "Try changing the search or filter.")
        return ToolEmptyState(title, symbol: "magnifyingglass",
                              description: Text(verbatim: text.isEmpty ? tip : "“\(text)”\n\(tip)"))
    }

    var body: some View {
        ContentUnavailableView {
            Label(title, managerSymbol: symbol)
        } description: {
            if let detail { detail }
        }
    }
}
