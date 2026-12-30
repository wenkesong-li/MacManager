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

    public var body: some View {
        TaskActivity(label, detail: detail, progress: progress)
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
