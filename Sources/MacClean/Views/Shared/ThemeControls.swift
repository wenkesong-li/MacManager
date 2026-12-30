import SwiftUI
import MacCleanKit

private struct WorkspaceEffectsKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    var workspaceEffects: Bool {
        get { self[WorkspaceEffectsKey.self] }
        set { self[WorkspaceEffectsKey.self] = newValue }
    }
    var reduceWorkspaceMotion: Bool { accessibilityReduceMotion || !workspaceEffects }
}

/// The mark stays fixed between themes. A single sweep catches the edge of
/// the glass on a theme change. Hover lifts the badge without moving the rail.
struct ThemeMark: View {
    let theme: ManagerTheme
    let size: CGFloat
    @Environment(\.reduceWorkspaceMotion) private var reduced
    @State private var hovered = false

    var body: some View {
        ManagerMark(size: size)
            .overlay {
                if !reduced {
                    LinearGradient(colors: [.clear, .white.opacity(0.38), .clear],
                                   startPoint: .leading, endPoint: .trailing)
                        .frame(width: size * 0.48, height: size * 1.6)
                        .rotationEffect(.degrees(22))
                        .keyframeAnimator(initialValue: -size, trigger: theme) { layer, x in
                            layer.offset(x: x)
                        } keyframes: { _ in
                            MoveKeyframe(-size)
                            CubicKeyframe(size, duration: 0.68)
                        }
                        .frame(width: size, height: size)
                        .mask(ManagerMark(size: size))
                        .allowsHitTesting(false)
                }
            }
            .scaleEffect(hovered && !reduced ? 1.06 : 1)
            .shadow(color: .black.opacity(0.17), radius: size * 0.09, y: 2)
            .animation(reduced ? nil : .spring(duration: 0.27), value: hovered)
            .onHover { hovered = $0 }
            .accessibilityHidden(true)
    }
}

/// Show the navigation arrangement before applying it, including in the
/// compact picker. Static previews never start a second live overview.
private struct WorkspacePreview: View {
    let theme: ManagerTheme
    var body: some View {
        Canvas { context, bounds in
            context.scaleBy(x: bounds.width / 88, y: bounds.height / 54)
            func block(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ color: Color) {
                let box = CGRect(x: x, y: y, width: w, height: h)
                let radius = min(w, h) * 0.23
                context.fill(Path(roundedRect: box, cornerRadius: radius), with: .color(color))
            }
            let top = theme == .dawn
            let rail: CGFloat = theme == .glacier ? 24 : 12
            let x: CGFloat = top ? 5 : rail + 5
            let y: CGFloat = top ? 15 : 5
            let w = 83 - x
            let ink = theme.muted
            block(0, 0, top ? 88 : rail, top ? 10 : 54, ink.opacity(0.12))
            for i in 0..<4 {
                let color = i == 0 ? theme.accent : ink.opacity(0.46)
                if top {
                    block(6 + CGFloat(i) * 20, 3, 15, 4, color)
                } else {
                    block(4, 7 + CGFloat(i) * 11, rail - 8, 5, color)
                }
            }
            block(x, y, w, 35 - y, theme.accent.opacity(0.12))
            let mid = CGPoint(x: x + w * 0.70, y: (y + 35) / 2)
            let radius: CGFloat = top ? 6 : 10
            let shape = Path(ellipseIn: CGRect(x: mid.x - radius, y: mid.y - radius,
                                               width: radius * 2, height: radius * 2))
            context.stroke(shape, with: .linearGradient(Gradient(colors: theme.spectrum),
                startPoint: .init(x: mid.x - radius, y: mid.y - radius),
                endPoint: .init(x: mid.x + radius, y: mid.y + radius)), lineWidth: 4)
            block(x + 5, mid.y - 5, w * 0.32, 3, ink.opacity(0.78))
            block(x + 5, mid.y + 2, w * 0.21, 3, theme.accent.opacity(0.84))
            let card = (w - 6) / 3
            for i in 0..<3 {
                block(x + CGFloat(i) * (card + 3), 39, card, 10, ink.opacity(0.16))
            }
        }
        .background(theme.panel)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(theme.accent.opacity(0.28)) }
        .accessibilityHidden(true)
    }
}

private extension ManagerTheme {
    var navigationLabel: String {
        switch self {
        case .glacier: L10n.tr("文字侧栏", "Sidebar")
        case .polar: L10n.tr("图标侧栏", "Icon rail")
        case .dawn: L10n.tr("顶部导航", "Top bar")
        }
    }
}

/// Both the toolbar popover and Settings bind directly to the same preferences.
struct ThemeControls: View {
    var compact = false
    @AppStorage(ManagerTheme.key) private var theme: ManagerTheme = .polar
    @AppStorage(AppearanceManager.defaultsKey) private var appearance: AppearanceMode = .dark
    @AppStorage(ManagerTheme.materialKey) private var opacity = ManagerTheme.defaultMaterial
    @AppStorage("removeBackgroundColors") private var neutral = false
    @Environment(\.accessibilityReduceTransparency) private var solid
    @Environment(\.colorSchemeContrast) private var contrast
    @AppStorage("workspaceEffects") private var motion = true
    @Environment(\.accessibilityReduceMotion) private var systemReduced
    @Environment(\.reduceWorkspaceMotion) private var reduced

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: compact ? 8 : 12) {
                ForEach(ManagerTheme.allCases) { item in choice(item) }
            }
            HStack(spacing: 8) {
                ForEach(AppearanceMode.allCases) { mode in
                    let selected = appearance == mode
                    Button {
                        appearance = mode
                        AppearanceManager.apply(mode)
                    } label: {
                        HStack(spacing: 5) {
                            ManagerSymbol(mode == .system ? "circle.lefthalf.filled" :
                                  mode == .dark ? "moon.fill" : "sun.max.fill").accessibilityHidden(true)
                            Text(mode.label).multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .font(.system(size: 13, weight: selected ? .semibold : .medium))
                        .foregroundStyle(selected ? .white : Color.primary)
                        .padding(.horizontal, 6).padding(.vertical, 5)
                        .frame(maxWidth: .infinity, minHeight: 32)
                        .background(selected ? theme.fill : Color.primary.opacity(0.055), in: Capsule())
                        .contentShape(Rectangle())
                        .modifier(ToolFeedback(radius: 18, tint: selected ? .white : theme.accent))
                    }
                    .buttonStyle(.plain).accessibilityLabel(mode.label)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .animation(reduced ? nil : .easeInOut(duration: 0.18), value: appearance)
            if solid || contrast == .increased {
                Label(L10n.tr("根据系统辅助功能设置，面板使用不透明背景。",
                              "Opaque panels are enabled by your accessibility settings."),
                      managerSymbol: "accessibility").font(.callout).foregroundStyle(.secondary)
            } else {
                HStack(spacing: 10) {
                    Text(L10n.tr("玻璃不透明度", "Glass opacity")).font(.callout).fixedSize(horizontal: false, vertical: true)
                    Slider(value: $opacity, in: 0.25...1, step: 0.01)
                        .frame(minWidth: 80)
                        .accessibilityLabel(L10n.tr("玻璃不透明度", "Glass opacity"))
                        .accessibilityValue(opacity.formatted(.percent.precision(.fractionLength(0))))
                    Text(opacity, format: .percent.precision(.fractionLength(0)))
                        .font(.callout.monospacedDigit()).fixedSize().frame(minWidth: 36)
                    Button { opacity = ManagerTheme.defaultMaterial } label: {
                        ManagerSymbol("arrow.counterclockwise")
                    }.buttonStyle(ToolIconStyle(compact: true))
                        .help(L10n.tr("恢复默认不透明度", "Reset opacity"))
                        .accessibilityLabel(L10n.tr("恢复默认不透明度", "Reset opacity"))
                }
                .disabled(neutral)
                .foregroundStyle(neutral ? Color.secondary : Color.primary)
            }
            ToolButtonFlow(spacing: 14) {
                if compact {
                    Toggle(L10n.tr("使用中性背景", "Neutral background"), isOn: $neutral)
                }
                if systemReduced {
                    Label(L10n.tr("已减少动态效果", "Motion reduced by macOS"), managerSymbol: "accessibility")
                        .foregroundStyle(.secondary)
                } else {
                    Toggle(L10n.tr("界面动效", "Interface animations"), isOn: $motion)
                }
            }
            .toggleStyle(.switch).controlSize(.small)
        }
    }

    private func choice(_ item: ManagerTheme) -> some View {
        let active = theme == item
        let shape = RoundedRectangle(cornerRadius: compact ? 13 : 16, style: .continuous)
        return Button {
            theme = item
        } label: {
            VStack(spacing: 7) {
                WorkspacePreview(theme: item)
                    .frame(width: compact ? 60 : 88, height: compact ? 37 : 54)
                    .scaleEffect(active && !reduced ? 1.04 : 1)
                    .animation(reduced ? nil : .spring(duration: 0.26), value: active)
                Text(item.title).font(.system(size: 14, weight: .semibold))
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                if !compact {
                    Text(item.navigationLabel).font(.callout)
                        .foregroundStyle(item.muted)
                        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity).padding(.vertical, 13)
            .background(LinearGradient(colors: [item.canvas, item.panel, item.highlights[1].opacity(0.25)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing), in: shape)
            .overlay { shape.strokeBorder(active ? item.accent : .primary.opacity(0.12), lineWidth: active ? 2 : 1) }
            .overlay(alignment: .topTrailing) {
                if active {
                    Image(systemName: "checkmark.circle.fill").symbolRenderingMode(.palette)
                        .foregroundStyle(.white, item.fill).padding(5)
                        .transition(reduced ? .identity : .scale.combined(with: .opacity))
                }
            }
            .animation(reduced ? nil : .smooth(duration: 0.24), value: active)
            .contentShape(shape)
            .modifier(ToolFeedback(radius: 14, tint: item.accent))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.title)
        .accessibilityHint(item.navigationLabel)
        .accessibilityAddTraits(active ? .isSelected : [])
        .help(item.title + " · " + item.navigationLabel)
    }
}

struct ThemeSwitcher: View {
    @AppStorage(ManagerTheme.key) private var theme: ManagerTheme = .polar
    @AppStorage(AppearanceManager.defaultsKey) private var appearance: AppearanceMode = .dark
    @Environment(\.colorScheme) private var scheme
    @State private var expanded = false

    var body: some View {
        let title = L10n.tr("切换主题", "Switch theme")
        let next: AppearanceMode = scheme == .dark ? .light : .dark
        HStack(spacing: 2) {
            Button { expanded.toggle() } label: {
                ManagerSymbol("paintpalette").foregroundStyle(theme.accent)
            }
            .buttonStyle(ToolIconStyle(compact: true))
            .help(title + " · " + theme.title)
            .accessibilityLabel(title)
            .accessibilityValue(theme.title)
            .popover(isPresented: $expanded, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text(L10n.tr("主题与外观", "Theme and appearance")).font(.headline)
                        Spacer()
                        Button { expanded = false } label: { ManagerSymbol("xmark") }
                            .buttonStyle(ToolIconStyle(compact: true))
                            .keyboardShortcut(.cancelAction)
                            .accessibilityLabel(L10n.tr("关闭", "Close"))
                    }
                    ThemeControls(compact: true)
                }
                .padding(18).frame(width: 370).tint(theme.accent)
            }
            Button {
                appearance = next
                AppearanceManager.apply(next)
            } label: {
                ManagerSymbol(scheme == .dark ? "sun.max" : "moon.stars")
            }
            .buttonStyle(ToolIconStyle(compact: true))
            .accessibilityLabel(L10n.tr("切换至", "Switch to ") + next.label)
            .help(L10n.tr("切换至", "Switch to ") + next.label)
            .contextMenu {
                ForEach(AppearanceMode.allCases) { mode in
                    Button {
                        appearance = mode
                        AppearanceManager.apply(mode)
                    } label: {
                        if mode == appearance { Label(mode.label, systemImage: "checkmark") }
                        else { Text(mode.label) }
                    }
                }
            }
        }
    }
}
