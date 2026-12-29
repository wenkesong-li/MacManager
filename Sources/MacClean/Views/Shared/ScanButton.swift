import SwiftUI
import MacCleanKit

public struct ScanButton: View {
    let title: String
    let subtitle: String?
    let theme: ModuleTheme
    let isScanning: Bool
    let progress: Double
    let systemImage: String
    let action: () -> Void
    @State private var hovered = false
    @Environment(\.reduceWorkspaceMotion) private var reduceMotion

    public init(
        title: String = L10n.tr("扫描", "Scan", "Сканировать"),
        subtitle: String? = nil,
        theme: ModuleTheme = .smartScan,
        isScanning: Bool = false,
        progress: Double = 0,
        systemImage: String = "viewfinder",
        action: @escaping () -> Void
    ) {
        self.title = title
        self.subtitle = subtitle
        self.theme = theme
        self.isScanning = isScanning
        self.progress = progress
        self.systemImage = systemImage
        self.action = action
    }

    public var body: some View {
        if isScanning {
            ProgressGauge(progress: progress, label: title, detail: subtitle, theme: theme)
                .accessibilityLabel(title)
        } else {
            Button(action: action) {
                HStack(spacing: 7) {
                    Image(systemName: systemImage)
                        .font(.system(size: 14, weight: .semibold))
                        .scaleEffect(hovered && !reduceMotion ? 1.12 : 1)
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: hovered)
                        .accessibilityHidden(true)
                    Text(title).font(.system(size: 13, weight: .semibold))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 4).frame(minHeight: 26)
            }
            .buttonStyle(ToolActionStyle(.primary, compact: true))
            .onHover { hovered = $0 }
            .accessibilityHint(subtitle ?? "")
        }
    }
}

public struct ScanProgressRing: View {
    let progress: Double
    let phase: String
    let detail: String?
    let theme: ModuleTheme

    public init(progress: Double, phase: String, detail: String? = nil, theme: ModuleTheme = .smartScan) {
        self.progress = progress
        self.phase = phase
        self.detail = detail
        self.theme = theme
    }

    public var body: some View {
        ProgressGauge(progress: progress, label: phase, detail: detail, theme: theme)
    }
}
