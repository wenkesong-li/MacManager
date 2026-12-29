import SwiftUI
import MacCleanKit

public struct ProgressGauge: View {
    let progress: Double
    let label: String
    let detail: String?
    let theme: ModuleTheme

    public init(progress: Double, label: String, detail: String? = nil, theme: ModuleTheme = .smartScan) {
        self.progress = progress
        self.label = label
        self.detail = detail
        self.theme = theme
    }

    @Environment(\.reduceWorkspaceMotion) private var reduceMotion

    public var body: some View {
        let value = progress.isFinite ? min(1, max(0, progress)) : 0
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(label)
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Text(value.formatted(.percent.precision(.fractionLength(0)).rounded(rule: .down)))
                    .font(.system(size: 26, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(Color.managerAccent)
            }
            Capsule()
                .fill(Color.managerMuted.opacity(0.14))
                .frame(height: 8)
                .overlay(alignment: .leading) {
                    GeometryReader { bounds in
                        Capsule().fill(LinearGradient(colors: [.indigo, Color.managerAccent, .cyan],
                                                       startPoint: .leading, endPoint: .trailing))
                            .frame(width: bounds.size.width * value)
                            .shadow(color: .blue.opacity(0.22), radius: 4)
                            .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: value)
                    }
                }
            if let detail, !detail.isEmpty {
                Text(detail)
                    .font(.callout).foregroundStyle(Color.managerMuted)
                    .lineLimit(3).truncationMode(.middle).help(detail)
            }
        }
        .frame(maxWidth: 450)
        .accessibilityElement(children: .combine)
    }
}

public struct SizeDisplay: View {
    let size: UInt64
    let label: String

    public init(size: UInt64, label: String = L10n.tr("待清理", "to clean up", "к очистке")) {
        self.size = size
        self.label = label
    }

    public var body: some View {
        let parts = FileSizeFormatter.shortFormat(size)
        VStack(spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(parts.value)
                    .font(.system(size: 42, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(Color.managerAccent)
                Text(parts.unit)
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(Color.managerMuted)
            }
            Text(label)
                .font(.system(size: 14))
                .foregroundStyle(Color.managerMuted)
        }
    }
}
