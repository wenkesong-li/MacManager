import MacCleanKit
import SwiftUI

enum MonitorMetric { case cpu, memory, power }

struct SensorStrip: View {
    let stats: SystemStatsCollector.SystemStats?

    var body: some View {
        HStack(spacing: 13) {
            sensor("display", "GPU", stats?.gpuUsage.map {
                $0.formatted(.percent.precision(.fractionLength(0)).locale(AppLanguage.displayLocale))
            })
            Divider().frame(height: 13)
            sensor("thermometer.medium", L10n.tr("CPU 温度", "CPU temperature"), stats?.temperatureText)
            Divider().frame(height: 13)
            sensor("fanblades", L10n.tr("风扇转速", "Fan speed"), stats?.fanSpeedText,
                   detail: stats?.fanDetails)
            Spacer(minLength: 0)
            ThermalBadge(state: stats?.thermals.thermalState)
        }
        .font(Font.callout.monospacedDigit())
    }

    private func sensor(_ symbol: String, _ label: String, _ value: String?, detail: String? = nil) -> some View {
        let text = detail ?? value ?? L10n.tr("传感器不可用", "Sensor unavailable")
        return HStack(spacing: 5) {
            ManagerSymbol(symbol).foregroundStyle(Color.managerAccent)
            Text(label).foregroundStyle(.secondary).lineLimit(1)
            Text(verbatim: value ?? "—").fontWeight(.semibold).lineLimit(1)
                .minimumScaleFactor(0.78).layoutPriority(1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label).accessibilityValue(text)
        .help(label + " · " + text)
    }
}
