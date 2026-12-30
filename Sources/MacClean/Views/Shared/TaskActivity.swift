import MacCleanKit
import SwiftUI

// The deck retains inactive pages. An independent panel can also host a task
// without participating in module selection or accepting module shortcuts.
struct TaskMotion: DynamicProperty {
    @Environment(\.reduceWorkspaceMotion) private var reduced
    @Environment(\.scenePhase) private var scene
    @Environment(\.taskPageVisible) private var visible

    var active: Bool { !reduced && visible && scene == .active }
}

private enum TaskPageVisibility: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    var taskPageVisible: Bool {
        get { self[TaskPageVisibility.self] }
        set { self[TaskPageVisibility.self] = newValue }
    }
}

extension View {
    // Animate the new content in place. No second, outgoing set of controls,
    // no changes to identity, keyboard focus, popovers or the task's lifetime.
    func taskStage(_ stage: some Equatable & Sendable) -> some View {
        modifier(TaskEntrance(stage: stage))
    }
}

private struct TaskEntrance<Stage: Equatable & Sendable>: ViewModifier {
    let stage: Stage
    var motion = TaskMotion()

    func body(content: Content) -> some View {
        let enabled = motion.active
        return content.keyframeAnimator(initialValue: 1.0, trigger: stage) { view, amount in
            view.opacity(enabled ? 0.55 + 0.45 * amount : 1)
                .offset(y: enabled ? 4 * (1 - amount) : 0)
        } keyframes: { _ in
            MoveKeyframe(0.0)
            CubicKeyframe(1.0, duration: 0.2)
        }
    }
}

struct TaskSpinner: View {
    let size: CGFloat
    private var motion = TaskMotion()

    init(size: CGFloat = 17) { self.size = size }

    var body: some View {
        ZStack {
            if motion.active {
                let line = max(1.7, size * 0.12)
                Circle().stroke(Color.managerAccent.opacity(0.18), lineWidth: line)
                TimelineView(.animation(minimumInterval: 1 / 30)) { tick in
                    let t = tick.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1)
                    Circle().trim(from: 0, to: 0.67)
                        .stroke(Color.managerAccent, style: StrokeStyle(lineWidth: line, lineCap: .round))
                        .rotationEffect(.degrees(360 * t))
                }
            } else {
                Image(systemName: "hourglass").font(.system(size: size * 0.82, weight: .medium))
                    .foregroundStyle(Color.managerAccent)
            }
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.tr("处理中…", "Working…"))
    }
}

private extension Double {
    var taskFraction: Double? { isFinite ? max(0, min(1, self)) : nil }
    var taskPercentage: String {
        formatted(.percent.precision(.fractionLength(0)).rounded(rule: .down))
    }
}

/// Unknown duration is a travelling segment, never a made-up percentage.
/// Only the small light overlay redraws while the rest of the panel stays idle.
struct TaskTrack: View {
    let progress: Double?
    init(progress: Double?) { self.progress = progress?.taskFraction }
    private var motion = TaskMotion()
    @Environment(\.layoutDirection) private var direction
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let value = progress
        Capsule()
            .fill(Color.managerMuted.opacity(contrast == .increased ? 0.32 : 0.16))
            .overlay(alignment: .leading) {
                GeometryReader { bounds in
                    let width = bounds.size.width
                    if let value {
                        Capsule().fill(ManagerTheme.current.actionGradient)
                            .frame(width: width * value)
                            .animation(motion.active ? .easeOut(duration: 0.16) : nil, value: value)
                    } else if motion.active {
                        TimelineView(.animation(minimumInterval: 1 / 30)) { tick in
                            let t = tick.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 2.2)
                            let phase = (1 - cos(t * .pi / 1.1)) * 0.5
                            let length = 0.23 + phase * (1 - phase) * 0.65
                            let travel = (direction == .rightToLeft ? 1 - phase : phase) * (1 - length)
                            Capsule().fill(ManagerTheme.current.actionGradient)
                                .frame(width: length * width)
                                .offset(x: travel * width)
                                .frame(width: width, alignment: .leading)
                        }
                        // Keep physical travel coordinates independent of SwiftUI's RTL alignment.
                        .environment(\.layoutDirection, .leftToRight)
                    } else {
                        Path { path in
                            path.move(to: CGPoint(x: 0, y: 3.5))
                            path.addLine(to: CGPoint(x: width, y: 3.5))
                        }
                        .stroke(Color.managerAccent, style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [3, 6]))
                    }
                }
            }
            .frame(height: 7)
            .clipShape(Capsule())
            .accessibilityElement(children: .ignore)
            .accessibilityValue(value?.taskPercentage ?? L10n.tr("处理中…", "Working…"))
    }
}

struct TaskActivity: View {
    let label: String
    let detail: String?
    let progress: Double?
    private var motion = TaskMotion()

    init(_ label: String, detail: String? = nil, progress: Double? = nil) {
        self.label = label
        self.detail = detail
        self.progress = progress?.taskFraction
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(verbatim: label)
                    .font(.headline).fixedSize(horizontal: false, vertical: true)
                    .contentTransition(motion.active ? .opacity : .identity)
                    .animation(motion.active ? .easeOut(duration: 0.16) : nil, value: label)
                if let progress {
                    Spacer(minLength: 0)
                    // Batches can finish faster than a rolling-digit transition.
                    // Keep the number in sync with the item count as the bar eases.
                    Text(progress.taskPercentage)
                        .font(.system(size: 24, weight: .semibold, design: .rounded))
                        .monospacedDigit().fixedSize().foregroundStyle(Color.managerAccent)
                        .transaction { $0.animation = nil }
                }
            }
            TaskTrack(progress: progress)
            if let detail, !detail.isEmpty {
                Text(verbatim: detail)
                    .font(.callout.monospacedDigit()).foregroundStyle(Color.managerMuted)
                    .lineLimit(3).truncationMode(.middle).help(detail)
            }
        }
        .frame(maxWidth: 450, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue([progress?.taskPercentage, detail].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
    }
}

struct TaskResultMark: View {
    let systemName: String
    let tint: Color
    let size: CGFloat
    init(systemName: String, tint: Color, size: CGFloat = 44) {
        self.systemName = systemName
        self.tint = tint
        self.size = size
    }
    @State private var arrived = false
    private var motion = TaskMotion()

    var body: some View {
        let reveal = arrived || !motion.active
        ZStack {
            Circle().fill(tint.opacity(0.11))
            Circle().trim(from: 0, to: reveal ? 1 : 0)
                .stroke(tint.opacity(0.45), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
            ManagerSymbol(systemName)
                .font(.system(size: size * 0.53, weight: .semibold))
                .foregroundStyle(tint)
                .scaleEffect(reveal ? 1 : 0.66)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
        .animation(motion.active ? .smooth(duration: 0.32) : nil, value: arrived)
        .onAppear { arrived = true }
    }
}

/// A single cancel request can take time to drain in-flight filesystem work.
/// Keep the live counters visible until the worker reports its outcome.
struct OperationPanel: View {
    let item: SidebarItem
    let title: String
    let phase: String
    var detail: String? = nil
    var progress: Double? = nil
    var cancelTitle = L10n.tr("取消", "Cancel", "Отмена")
    var cancel: (() -> Void)? = nil
    @Environment(\.taskPageVisible) private var pageVisible
    @Environment(\.moduleIsSelected) private var selected
    @State private var stopping = false

    var body: some View {
        GeometryReader { proxy in
            let compact = proxy.size.width < 535
            let layout = compact ? AnyLayout(VStackLayout(spacing: 16)) : AnyLayout(HStackLayout(spacing: 24))
            FitOrScroll {
                layout {
                    ScanArtwork(item: item)
                        .frame(width: compact ? 128 : 158, height: compact ? 104 : 142)
                        .environment(\.taskPageVisible, pageVisible && !stopping)
                    VStack(alignment: .leading, spacing: 16) {
                        Text(title).font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
                        TaskActivity(stopping ? L10n.tr("正在停止…", "Stopping…") : phase,
                                     detail: detail, progress: progress)
                        if let cancel {
                            Button {
                                guard !stopping else { return }
                                stopping = true
                                cancel()
                            } label: {
                                Label(cancelTitle, systemImage: "stop.fill")
                            }
                            .buttonStyle(ToolActionStyle(.secondary))
                            .keyboardShortcut(selected && pageVisible ? .cancelAction : nil)
                            .disabled(stopping)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(22)
                .toolSurface()
                .frame(maxWidth: 640)
                .padding(16)
            }
        }
    }
}

/// Give loading and ready inventories the same footprint, including in narrow detail panes.
struct CatalogActivity: View {
    let label: String
    let detail: String?
    let progress: Double?

    init(_ label: String, detail: String? = nil, progress: Double? = nil) {
        self.label = label
        self.detail = detail
        self.progress = progress
    }

    var body: some View {
        TaskActivity(label, detail: detail, progress: progress)
            .frame(maxWidth: 380)
            .padding(18)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
