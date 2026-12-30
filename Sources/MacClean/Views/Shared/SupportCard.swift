import SwiftUI
import MacCleanKit

/// Optional cleanup tip linking to the Mac Manager guide.
struct SupportCard: View {
    private enum Phase { case hidden, asking }

    // Starts as a real view, not EmptyView: SwiftUI never fires onAppear on
    // a view that renders nothing, which kept the card from ever showing.
    @State private var phase: Phase = .asking
    @State private var revealed = false
    @State private var iconBounce = 0
    @Environment(\.reduceWorkspaceMotion) private var reduceMotion

    var body: some View {
        Group {
            switch phase {
            case .hidden:
                EmptyView()
            case .asking:
                askCard
                    .opacity(revealed ? 1 : 0)
                    .offset(y: revealed ? 0 : 5)
                    .allowsHitTesting(revealed)
                    .accessibilityHidden(!revealed)
                    .task(id: reduceMotion) { await reveal() }
                    .transition(.opacity.combined(with: .scale(scale: 0.97)))
            }
        }
    }

    // MARK: - Ask

    private var askCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    Circle()
                        .fill(Color.indigo.opacity(0.22))
                        .frame(width: 38, height: 38)
                    ManagerSymbol("book.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.primary.opacity(0.85))
                        .symbolEffect(.bounce, value: iconBounce)
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(ProjectStrings.guide)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.primary)
                    Text(ProjectStrings.cleanTip)
                        .font(.system(size: 12.5))
                        .foregroundStyle(.primary.opacity(0.68))
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            ToolButtonFlow(spacing: 12) {
                primaryActions
                optOutButton
            }
            .padding(.leading, 12)
        }
        .padding(16)
        .frame(maxWidth: 460, alignment: .leading)
        .toolSurface()
    }

    @ViewBuilder private var primaryActions: some View {
        Button(action: openGuide) {
            Label(ProjectStrings.guide, managerSymbol: "arrow.up.right")
        }
        .buttonStyle(ToolActionStyle(.primary, compact: true))
        .help(MCConstants.localizedGuideURL.absoluteString)

        Button(L10n.tr("以后再说", "Maybe later", "Может, позже"), action: dismiss)
            .buttonStyle(ToolActionStyle(.secondary, compact: true))
    }

    private var optOutButton: some View {
        Button(L10n.tr("不再提示", "Don't ask again", "Больше не спрашивать"), action: optOut)
            .buttonStyle(.plain)
            .font(.callout).foregroundStyle(Color.managerMuted)
            .padding(.horizontal, 6).frame(minHeight: 28)
            .modifier(ToolFeedback(radius: 8, tint: .managerAccent))
    }

    // MARK: - Actions

    private func reveal() async {
        // Let the checkmark and the freed size land first; the card follows.
        // Its space is reserved from the start so the Done button never jumps.
        guard !revealed else { return }
        if reduceMotion {
            revealed = true
            return
        }
        do {
            try await Task.sleep(for: .milliseconds(180))
            withAnimation(.smooth(duration: 0.22)) { revealed = true }
            try await Task.sleep(for: .milliseconds(230))
            iconBounce += 1
        } catch { return }
    }

    private func openGuide() {
        if NSWorkspace.shared.open(MCConstants.localizedGuideURL) { optOut() }
    }

    private func dismiss() {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) { phase = .hidden }
    }

    private func optOut() {
        SupportPrompt.optOut()
        dismiss()
    }
}
