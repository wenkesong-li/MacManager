import Foundation

/// Shared by the app and its standalone monitor. A missing preference always
/// shows the M alone. Retain the old single-metric and preset values on disk.
public enum MenuReadout {
    public static let hoverKey = "menuBarHoverStatus"
    public static let standard = MenuBarMetric.iconOnly.rawValue
    package static let previousKey = "menuBarPreviousMetrics"
    package static let changed = Notification.Name("com.wenkesongli.MacManager.menuReadoutChanged")
    private static let memoryAndDisk = "memoryAndDisk"
    private static let overview = "cpuMemoryAndDisk"

    package enum Indicator: String, CaseIterable, Identifiable, Sendable {
        case cpu = "cpuUsage"
        case memory = "memoryUsage"
        case disk = "diskFree"
        case gpu = "gpuUsage"
        case network = "networkSpeed"
        case battery = "batteryLevel"
        case temperature
        case cpuTemperature
        case fanSpeed

        package var id: String { rawValue }
        package var title: String {
            switch self {
            case .cpuTemperature: L10n.tr("CPU 温度", "CPU temperature")
            case .fanSpeed: L10n.tr("风扇转速", "Fan speed")
            case .cpu: L10n.tr("CPU 使用率", "CPU usage")
            case .battery: L10n.tr("电池电量", "Battery level")
            default: MenuBarMetric.resolve(rawValue).localizedName
            }
        }

        fileprivate func text(_ stats: SystemStatsCollector.SystemStats,
                              _ network: NetworkSpeedMonitor.NetworkSpeed?) -> String? {
            switch self {
            case .cpu:
                return "CPU " + stats.cpuUsage.formatted(.percent.precision(.fractionLength(0)))
            case .cpuTemperature:
                return stats.temperatureText.map { "CPU " + $0 } ?? "CPU —"
            case .fanSpeed:
                return stats.fanSpeedText ?? "— RPM"
            case .battery:
                guard let level = stats.batteryLevel else { return nil }
                return L10n.tr("电量 ", "BAT ") + level.formatted(.percent.precision(.fractionLength(0)))
            case .disk where stats.diskTotal == 0:
                return "--"
            default:
                return MenuBarMetric(rawValue: rawValue)?.formattedValue(
                    diskFree: stats.diskFree, gpuUsage: stats.gpuUsage, memoryUsage: stats.memoryPressure,
                    batteryTemperature: stats.batteryTemperature, downloadBytesPerSecond: network?.bytesInPerSecond,
                    uploadBytesPerSecond: network?.bytesOutPerSecond)
            }
        }
    }

    package static func selection(_ value: String) -> Set<Indicator> {
        switch value {
        case standard: []
        case memoryAndDisk: [.memory, .disk]
        case overview: [.cpu, .memory, .disk]
        default: Set(value.split(separator: ",").compactMap { Indicator(rawValue: String($0)) })
        }
    }

    package static func encode(_ indicators: Set<Indicator>) -> String {
        if indicators.isEmpty { return standard }
        if indicators == [.memory, .disk] { return memoryAndDisk }
        if indicators == [.cpu, .memory, .disk] { return overview }
        return Indicator.allCases.filter(indicators.contains).map(\.rawValue).joined(separator: ",")
    }

    static func text(_ choice: String, stats: SystemStatsCollector.SystemStats,
                     network: NetworkSpeedMonitor.NetworkSpeed?) -> String? {
        let enabled = selection(choice)
        guard !enabled.isEmpty else { return nil }
        let parts = Indicator.allCases.filter(enabled.contains).compactMap { $0.text(stats, network) }
        return parts.isEmpty ? nil : parts.joined(separator: "  ·  ")
    }
}

package extension SystemStatsCollector.SystemStats {
    var temperatureText: String? {
        cpuTemperature.map { $0.formatted(.number.precision(.fractionLength(0)).locale(AppLanguage.displayLocale)) + " °C" }
    }

    var fanSpeedText: String? {
        guard let fastest = fanRPM.max() else { return nil }
        return String(fastest) + " " + L10n.tr("转/分", "RPM")
    }

    var fanDetails: String? {
        guard !fanRPM.isEmpty else { return nil }
        return fanRPM.map(String.init).joined(separator: " / ") + " " + L10n.tr("转/分", "RPM")
    }

    var processorCaption: String? {
        let gpu = gpuUsage.map { "GPU " + $0.formatted(.percent.precision(.fractionLength(0)).locale(AppLanguage.displayLocale)) }
        let values = [gpu, temperatureText].compactMap { $0 }
        return values.isEmpty ? nil : values.joined(separator: " · ")
    }
}
