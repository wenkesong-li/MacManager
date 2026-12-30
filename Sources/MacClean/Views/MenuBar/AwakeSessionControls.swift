import SwiftUI
import MacCleanKit

/// The arc follows the real deadline, including extensions. An unlimited
/// session shows elapsed time without pretending there is a countdown.
struct AwakeDial: View {
    let compact: Bool
    private let awake = KeepAwake.shared
    @Environment(\.reduceWorkspaceMotion) private var reduced
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @AppStorage("removeBackgroundColors") private var neutral = false

    var body: some View {
        if awake.active {
            TimelineView(.periodic(from: .now, by: 1)) { clock in
                dial(at: clock.date)
            }
        } else {
            dial(at: .now)
        }
    }

    private func fraction(at date: Date) -> Double {
        guard let start = awake.started, let end = awake.end, end > start else { return 1 }
        return min(1, max(0, end.timeIntervalSince(date) / end.timeIntervalSince(start)))
    }

    private func dial(at date: Date) -> some View {
        let colors = ManagerTheme.current.spectrum
        let diameter: CGFloat = compact ? 66 : 142
        let lineWidth: CGFloat = compact ? 4 : 7
        let progress = fraction(at: date)
        let title = awake.active ? (awake.end == nil ? L10n.tr("已唤醒", "Elapsed") : L10n.tr("剩余时间", "Remaining")) : L10n.tr("待启动", "Ready")
        let value = awake.active ? awake.timeLabel(date) : KeepAwake.label(awake.selectedMinutes)
        let track = AngularGradient(colors: colors + [colors[0]], center: .center)
        return HStack(spacing: compact ? 12 : 0) {
            ZStack {
                Circle().fill(Color.managerPanel.opacity(opaque ? 1 : 0.72))
                Circle().stroke(Color.managerMuted.opacity(0.14), lineWidth: lineWidth)
                Circle().trim(from: 0, to: progress)
                    .stroke(track, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .opacity(awake.active ? 1 : 0.5)
                    .rotationEffect(.degrees(-90))
                    .shadow(color: colors[1].opacity(opaque || neutral ? 0 : 0.25), radius: 6)
                    .animation(reduced ? nil : .easeOut(duration: 0.35), value: awake.end)
                if !compact {
                    let tick = (diameter - 22) * .pi / 60
                    Circle().inset(by: 11).stroke(Color.managerMuted.opacity(0.46),
                        style: StrokeStyle(lineWidth: 4, dash: [1, tick - 1]))
                }
                if awake.active && awake.end != nil {
                    Circle().fill(Color.white).frame(width: lineWidth + 1, height: lineWidth + 1)
                        .overlay(Circle().stroke(Color.managerFill, lineWidth: 1.5))
                        .offset(y: -diameter / 2).rotationEffect(.degrees(360 * progress))
                        .animation(reduced ? nil : .easeOut(duration: 0.35), value: awake.end)
                }
                VStack(spacing: 4) {
                    ManagerSymbol(awake.active ? "cup.and.saucer.fill" : "cup.and.saucer")
                        .font(.system(size: compact ? 23 : 18, weight: .medium))
                        .foregroundStyle(Color.managerAccent)
                    if !compact {
                        Text(value).font(.system(size: 19, weight: .bold, design: .rounded).monospacedDigit())
                            .lineLimit(1).minimumScaleFactor(0.65).frame(width: 108)
                        Text(title).font(.caption.weight(.medium)).foregroundStyle(Color.managerMuted)
                            .lineLimit(1).minimumScaleFactor(0.76).frame(width: 108)
                    }
                }
            }
            .frame(width: diameter, height: diameter)
            .padding(lineWidth / 2 + 2)
            if compact {
                VStack(alignment: .leading, spacing: 2) {
                    Text(awake.active ? title : L10n.tr("保持唤醒", "Keep Awake"))
                        .font(.callout.weight(.medium)).foregroundStyle(Color.managerMuted)
                    Text(value)
                        .font(.system(size: 21, weight: .bold, design: .rounded).monospacedDigit())
                        .lineLimit(2).minimumScaleFactor(0.76).fixedSize(horizontal: false, vertical: true)
                    Text(awake.active ? awake.statusLabel : L10n.tr("未启用", "Off"))
                        .font(.caption).foregroundStyle(Color.managerMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(compact ? value + " · " + awake.statusLabel : value)
    }
}

struct AwakeDuration: View {
    private let awake = KeepAwake.shared
    @Environment(\.reduceWorkspaceMotion) private var reduced
    @FocusState private var editingMinutes: Bool
    @Namespace private var marker
    @State private var draft = ""
    @State private var editing = false
    private var valid: Bool { (1...1440).contains(Int(draft) ?? 0) }
    private var custom: Bool { !KeepAwake.presets.contains(awake.selectedMinutes) }

    var body: some View {
        VStack(spacing: 7) {
            HStack {
                Label(L10n.tr("持续时间", "Duration"), managerSymbol: "timer")
                    .font(.callout.weight(.semibold)).foregroundStyle(Color.managerMuted)
                Spacer(minLength: 3)
                Button {
                    draft = String(awake.selectedMinutes == 0 ? 60 : awake.selectedMinutes)
                    editing.toggle()
                } label: {
                    Label(editing ? L10n.tr("取消", "Cancel") :
                            (custom ? KeepAwake.label(awake.selectedMinutes) : L10n.tr("自定义", "Custom")),
                          managerSymbol: editing ? "xmark" : "slider.horizontal.3")
                }
                .buttonStyle(ToolActionStyle(custom && !editing ? .primary : .secondary, compact: true))
                .accessibilityLabel(editing ? L10n.tr("取消", "Cancel") : L10n.tr("自定义分钟数", "Custom duration in minutes"))
            }
            if editing {
                ToolButtonFlow(spacing: 7) {
                    TextField("1–1440", text: $draft)
                        .focused($editingMinutes)
                        .textFieldStyle(.roundedBorder).frame(width: 74)
                        .onSubmit(apply).onExitCommand { editing = false }
                        .onAppear { editingMinutes = true }
                        .accessibilityLabel(L10n.tr("分钟", "Minutes"))
                    Stepper(L10n.tr("分钟", "Minutes"), value: Binding(
                        get: { min(1440, max(1, Int(draft) ?? 1)) }, set: { draft = String($0) }
                    ), in: 1...1440)
                    Button(L10n.tr("应用时长", "Apply"), action: apply)
                        .buttonStyle(ToolActionStyle(.primary, compact: true)).disabled(!valid)
                }
                Text(L10n.tr("请输入 1 至 1440 分钟", "Enter 1 to 1440 minutes"))
                    .font(.caption).foregroundStyle(valid ? Color.managerMuted : .orange)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
            } else {
                Grid(horizontalSpacing: 5, verticalSpacing: 5) {
                    ForEach([0, 4], id: \.self) { offset in
                        GridRow {
                            ForEach(KeepAwake.presets.dropFirst(offset).prefix(4), id: \.self) { minutes in
                                preset(minutes)
                            }
                        }
                    }
                }
                .animation(reduced ? nil : .spring(duration: 0.32, bounce: 0.12), value: awake.selectedMinutes)
            }
            if awake.active {
                Text(L10n.tr("选择时长后会从现在重新计时", "Selecting a duration restarts the timer now."))
                    .font(.caption).foregroundStyle(Color.managerMuted)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func preset(_ minutes: Int) -> some View {
        let selected = awake.selectedMinutes == minutes
        let title = minutes == 0 ? KeepAwake.label(0) : Duration.seconds(minutes * 60).formatted(
            .units(allowed: [.hours, .minutes], width: .abbreviated)
                .locale(Locale(identifier: AppLanguage.current.localeIdentifier)))
        let tile = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return Button { awake.chooseDuration(minutes) } label: {
            Group {
                if minutes == 0 { ManagerSymbol("infinity") }
                else {
                    ViewThatFits(in: .horizontal) {
                        Text(title).fixedSize()
                        Text(Duration.seconds(minutes * 60).formatted(
                            .units(allowed: [.hours, .minutes], width: .narrow,
                                   maximumUnitCount: 2)
                                .locale(Locale(identifier: AppLanguage.current.localeIdentifier))))
                            .lineLimit(1).minimumScaleFactor(0.86)
                    }
                }
            }
            .font(.system(size: 12, weight: .semibold, design: .rounded))
            .foregroundStyle(selected ? Color.white : .primary)
            .frame(maxWidth: .infinity, minHeight: 31)
            .background {
                tile.fill(Color.managerMuted.opacity(0.085))
                if selected {
                    tile.fill(ManagerTheme.current.actionGradient)
                        .overlay(tile.strokeBorder(.white.opacity(0.22)))
                        .matchedGeometryEffect(id: "minutes", in: marker)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .modifier(ToolFeedback(radius: 10, tint: selected ? .white : .managerAccent))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityLabel(title).help(title)
    }

    private func apply() {
        guard valid, let minutes = Int(draft) else { return }
        awake.chooseDuration(minutes)
        editing = false
    }
}

struct AwakeGlass: ViewModifier {
    @AppStorage("removeBackgroundColors") private var neutral = false
    @Environment(\.accessibilityReduceTransparency) private var opaque

    func body(content: Content) -> some View {
        content.background {
            if !neutral && !opaque {
                let spectrum = ManagerTheme.current.spectrum
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(RadialGradient(colors: [spectrum[0].opacity(0.23), spectrum[1].opacity(0.10), .clear],
                                         center: .topLeading, startRadius: 0, endRadius: 285))
            }
        }.toolSurface()
    }
}

struct AwakeSetting: View {
    let icon: String
    let title: String
    @Binding var value: Bool
    var compact = false

    var body: some View {
        Toggle(isOn: $value) {
            HStack(spacing: 9) {
                ManagerSymbol(icon)
                    .frame(width: compact ? 20 : 26, height: compact ? 20 : 26)
                    .foregroundStyle(value ? Color.managerAccent : .managerMuted)
                    .background(value ? Color.managerAccent.opacity(0.1) : .clear, in: RoundedRectangle(cornerRadius: 7))
                    .accessibilityHidden(true)
                Text(title).font(compact ? .callout : .body).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }.contentShape(Rectangle())
        }
        .toggleStyle(.switch).controlSize(.small)
        .frame(minHeight: compact ? 30 : 34).contentShape(Rectangle())
        .modifier(ToolFeedback(radius: 8, tint: .managerAccent))
        .accessibilityLabel(title).help(title)
        .tint(Color.managerFill)
    }
}

struct AwakeBadge: View {
    let symbol: String
    let compact: Bool
    var warning = false

    var body: some View {
        let color = warning ? Color.orange : Color.managerAccent
        let side: CGFloat = compact ? 24 : 30
        ManagerSymbol(symbol)
            .symbolRenderingMode(.hierarchical)
            .font(.system(size: compact ? 12 : 15, weight: .semibold))
            .foregroundStyle(color)
            .frame(width: side, height: side)
            .background(color.opacity(0.10), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .accessibilityHidden(true)
    }
}
