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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            switch phase {
            case .hidden:
                EmptyView()
            case .asking:
                askCard
                    .opacity(revealed ? 1 : 0)
                    .offset(y: revealed ? 0 : 14)
                    .onAppear(perform: reveal)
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
                    Image(systemName: "book.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.primary.opacity(0.85))
                        .symbolEffect(.bounce, value: iconBounce)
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

            // Long translations (Russian) push "Don't ask again" onto its own line.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 14) {
                    primaryActions
                    Spacer(minLength: 8)
                    optOutButton
                }
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 14) { primaryActions }
                    optOutButton
                }
            }
            .padding(.leading, 50)
        }
        .padding(16)
        .frame(maxWidth: 460, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.primary.opacity(0.06)))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.indigo.opacity(0.45), lineWidth: 1)
        )
    }

    @ViewBuilder private var primaryActions: some View {
        Button(action: openGuide) {
            Label("GitHub", systemImage: "arrow.up.right")
        }
        .buttonStyle(.borderedProminent)
        .tint(.indigo)
        .help(MCConstants.guideURL.absoluteString)

        Button(L10n.tr("以后再说", "Maybe later", "Может, позже"), action: dismiss)
            .buttonStyle(.plain)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.primary.opacity(0.6))
            .fixedSize()
    }

    private var optOutButton: some View {
        Button(L10n.tr("不再提示", "Don't ask again", "Больше не спрашивать"), action: optOut)
            .buttonStyle(.plain)
            .font(.system(size: 11))
            .foregroundStyle(.primary.opacity(0.5))
            .fixedSize()
    }

    // MARK: - Actions

    private func reveal() {
        // Let the checkmark and the freed size land first; the card follows.
        // Its space is reserved from the start so the Done button never jumps.
        guard !revealed else { return }
        if reduceMotion {
            revealed = true
            return
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(900))
            withAnimation(.spring(response: 0.55, dampingFraction: 0.82)) { revealed = true }
            try? await Task.sleep(for: .milliseconds(450))
            iconBounce += 1
        }
    }

    private func openGuide() {
        if NSWorkspace.shared.open(MCConstants.guideURL) { optOut() }
    }

    private func dismiss() {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) { phase = .hidden }
    }

    private func optOut() {
        SupportPrompt.optOut()
        dismiss()
    }
}
