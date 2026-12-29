import MacCleanKit
import SwiftUI

/// The disk gauge stays legible while the illustration follows the pointer.
/// A drag never navigates, even if it finishes at the starting point.
struct InteractiveDisk: View {
    let theme: ManagerTheme
    let open: () -> Void

    @Environment(\.reduceWorkspaceMotion) private var reduced
    @Environment(\.moduleIsSelected) private var selected
    @Environment(\.scenePhase) private var phase
    @Environment(\.controlActiveState) private var window
    @FocusState private var focused: Bool
    @State private var pointer: CGPoint?
    @State private var previous: CGPoint?
    @State private var stars: [Int] = []
    @State private var round = 0
    @State private var twist: Double = 0
    @GestureState private var dragging = false

    private var motion: Bool { !reduced && selected && phase == .active && window != .inactive }
    private var hint: String {
        motion ? L10n.tr("拖动收集星星，单击查看空间分布", "Drag to collect stars. Click for disk usage.")
               : SidebarItem.spaceLens.title
    }

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let radius = max(1, min(size.width, size.height) / 2)
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let tilt = tilt(at: center, radius: radius)
            ZStack {
                HomeThemeArtwork(theme: theme)
                    .rotationEffect(.degrees(twist))
                    .rotation3DEffect(.degrees(-tilt.height), axis: (1, 0, 0), perspective: 0.45)
                    .rotation3DEffect(.degrees(tilt.width), axis: (0, 1, 0), perspective: 0.45)
                    .scaleEffect(dragging && motion ? 0.95 : pointer == nil ? 1 : 1.025)
                    .animation(motion ? .spring(duration: 0.26, bounce: 0.15) : nil, value: tilt)
                    .animation(motion ? .spring(duration: 0.32) : nil, value: dragging)
                if motion, pointer != nil || dragging {
                    constellation(center: center, radius: radius)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
            .frame(width: size.width, height: size.height)
            .contentShape(Rectangle())
            .onContinuousHover { event in
                guard motion, !dragging else { return }
                switch event {
                case .active(let point): pointer = point
                case .ended: pointer = nil
                }
            }
            .gesture(drag(around: center, radius: radius).exclusively(before: TapGesture().onEnded { open() }))
            .onChange(of: dragging) { _, active in
                if !active { finish() }
            }
        }
        .onChange(of: motion) { _, active in if !active { finish() } }
        .onDisappear { finish() }
        .help(hint)
        .focusable(interactions: .activate)
        .focused($focused)
        .focusEffectDisabled()
        .overlay {
            if focused && !dragging && pointer == nil {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(theme.accent.opacity(0.6), lineWidth: 1.5)
                    .allowsHitTesting(false)
            }
        }
        .onKeyPress(.return) { open(); return .handled }
        .onKeyPress(.space) { open(); return .handled }
        .accessibilityRepresentation {
            Button(SidebarItem.spaceLens.title, action: open)
        }
    }

    private func tilt(at center: CGPoint, radius: CGFloat) -> CGSize {
        guard let pointer, motion else { return .zero }
        let maxAngle: CGFloat = dragging ? 21 : 9
        return CGSize(width: max(-1, min(1, (pointer.x - center.x) / radius)) * maxAngle,
                      height: max(-1, min(1, (pointer.y - center.y) / radius)) * maxAngle)
    }

    private func targets(around center: CGPoint, radius: CGFloat) -> [CGPoint] {
        (0..<3).map { index in
            let angle = CGFloat(index) * (.pi * 2 / 3) + CGFloat(round % 8) * .pi / 4 - .pi / 2
            return CGPoint(x: center.x + radius * 0.78 * cos(angle),
                           y: center.y + radius * 0.78 * sin(angle))
        }
    }

    private func drag(around center: CGPoint, radius: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 5, coordinateSpace: .local)
            .updating($dragging) { _, active, _ in active = true }
            .onChanged { input in
                guard motion else { return }
                let point = input.location
                let start = previous ?? input.startLocation
                previous = point
                pointer = point
                let dx = point.x - start.x, dy = point.y - start.y
                let spin = ((start.x - center.x) * dy - (start.y - center.y) * dx) / (radius * radius)
                let rotation = spin * 68 + dx / radius * 12
                twist = max(-360, min(360, twist + Double(rotation) * (theme == .polar ? 1 : 0.25)))

                // Hit-test the whole segment, including fast swipes between events.
                for (i, target) in targets(around: center, radius: radius).enumerated() where !stars.contains(i) {
                    let dot = (target.x - start.x) * dx + (target.y - start.y) * dy
                    let t = min(1, max(0, dot / max(1, dx * dx + dy * dy)))
                    if hypot(start.x + t * dx - target.x, start.y + t * dy - target.y) < max(13, radius * 0.15) {
                        stars.append(i)
                    }
                }
            }
    }

    private func finish() {
        previous = nil
        if stars.count == 3 { round = (round + 1) % 8 }
        stars = []
        pointer = nil
        withAnimation(motion ? .spring(duration: 0.68, bounce: 0.28) : nil) { twist = 0 }
    }

    private func constellation(center: CGPoint, radius: CGFloat) -> some View {
        let targets = targets(around: center, radius: radius)
        let complete = stars.count == targets.count
        return ZStack {
            Circle()
                .stroke(theme.accent.opacity(0.45), style: StrokeStyle(lineWidth: 1, dash: [2, 5]))
                .frame(width: radius * 1.56, height: radius * 1.56)
                .position(center)
            ForEach(targets.indices, id: \.self) { index in
                let lit = stars.contains(index)
                Image(systemName: lit ? "star.fill" : "sparkle")
                    .font(.system(size: lit ? 15 : 12, weight: .bold))
                    .foregroundStyle(lit ? Color.yellow : .white)
                    .frame(width: 23, height: 23)
                    .background(.black.opacity(lit ? 0.55 : 0.36), in: Circle())
                    .shadow(color: lit ? .orange : theme.accent, radius: 5)
                    .scaleEffect(lit ? 1.2 : 1)
                    .animation(.spring(duration: 0.4, bounce: 0.52), value: lit)
                    .position(targets[index])
            }
            if complete {
                StarBurst(tint: theme.accent)
                    .frame(width: radius * 2, height: radius * 2).position(center)
            }
        }
    }
}

private struct StarBurst: View {
    let tint: Color
    @State private var expanded = false

    var body: some View {
        GeometryReader { geometry in
            let radius = geometry.size.width / 2
            ZStack {
                ForEach(0..<24, id: \.self) { i in
                    Capsule().fill(i.isMultiple(of: 3) ? Color.yellow : tint)
                        .frame(width: 2.5, height: i.isMultiple(of: 2) ? 11 : 6)
                        .offset(y: -radius * (expanded ? 0.99 : 0.61))
                        .rotationEffect(.degrees(Double(i) * 15))
                }
            }
            .position(x: radius, y: radius)
            .opacity(expanded ? 0 : 1)
            .onAppear { withAnimation(.easeOut(duration: 0.72)) { expanded = true } }
        }
    }
}
