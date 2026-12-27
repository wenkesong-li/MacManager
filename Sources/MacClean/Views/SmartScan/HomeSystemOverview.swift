import MacCleanKit
import SwiftUI

struct HomeSystemOverview: View {
    let reading: LiveSystemStats.Reading?
    let diskName: String
    private var stats: SystemStatsCollector.SystemStats? { reading?.stats }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 8) {
                HomeGauge(title: "CPU", symbol: "cpu", value: stats?.cpuUsage, tint: .blue,
                          caption: gpu, detail: uptime)
                HomeGauge(title: L10n.tr("内存", "Memory", "Память"), symbol: "memorychip",
                          value: stats?.memoryPressure, tint: .purple, caption: memory, detail: swap)
                HomeGauge(title: L10n.tr("磁盘", "Disk", "Диск"), symbol: "internaldrive",
                          value: disk?.usedFraction, tint: .teal, caption: freeSpace, detail: capacity)
                    .help(diskHelp)
            }
            .padding(.horizontal, 12).padding(.vertical, 20)
            Divider().opacity(0.65).padding(.horizontal, 20)
            HStack(spacing: 12) {
                transfer("arrow.down.circle.fill", .blue, L10n.tr("下载", "Download"), reading?.network?.formattedIn)
                Spacer(minLength: 0)
                transfer("arrow.up.circle.fill", .teal, L10n.tr("上传", "Upload"), reading?.network?.formattedOut)
                Spacer(minLength: 0)
                if let battery = stats?.batteryLevel {
                    let charging = stats?.batteryIsCharging == true
                    HStack(spacing: 6) {
                        Image(systemName: batteryIcon(battery, charging: charging))
                            .foregroundStyle(battery <= 0.2 && !charging ? Color.orange : Color.green)
                        Text(charging ? L10n.tr("充电中", "Charging") : L10n.tr("电池", "Battery"))
                            .foregroundStyle(.secondary)
                        Text(battery, format: .percent.precision(.fractionLength(0))).fontWeight(.semibold)
                    }
                    .help(stats?.batteryTemperature.map { String(format: "%.1f °C", $0) } ?? L10n.tr("电池", "Battery"))
                } else {
                    Label(L10n.tr("网络速度", "Network speed"), systemImage: "network").foregroundStyle(.secondary)
                }
            }
            .font(.system(size: 12)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
            .padding(.horizontal, 22).padding(.vertical, 15)
        }
        .toolSurface()
    }

    private func transfer(_ symbol: String, _ tint: Color, _ label: String, _ value: String?) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).foregroundStyle(tint).font(.system(size: 15))
            Text(label).foregroundStyle(.secondary)
            Text(value ?? "—").fontWeight(.semibold)
        }
    }

    private func batteryIcon(_ value: Double, charging: Bool) -> String {
        if charging { return "battery.100.bolt" }
        return "battery.\(Int((value * 4).rounded()) * 25)"
    }

    private var gpu: String {
        if let usage = stats?.gpuUsage {
            return "GPU " + usage.formatted(.percent.precision(.fractionLength(0)))
        }
        let count = ProcessInfo.processInfo.activeProcessorCount
        return L10n.tr("\(count) 个逻辑核心", "\(count) logical cores")
    }

    private var uptime: String {
        guard let stats else { return "—" }
        let hours = Int(stats.uptime) / 3600
        let minutes = Int(stats.uptime) / 60 % 60
        if hours >= 24 { return L10n.tr("已运行 \(hours / 24) 天 \(hours % 24) 小时", "Up \(hours / 24)d \(hours % 24)h") }
        return L10n.tr("已运行 \(hours) 小时 \(minutes) 分钟", "Up \(hours)h \(minutes)m")
    }

    private var memory: String {
        guard let stats, stats.memoryTotal > 0 else { return "—" }
        return "\(FileSizeFormatter.format(stats.memoryUsed)) / \(FileSizeFormatter.format(stats.memoryTotal))"
    }

    private var swap: String {
        guard let stats else { return "—" }
        let size = FileSizeFormatter.format(stats.swapUsed)
        return L10n.tr("交换空间 \(size)", "Swap \(size)")
    }

    private var disk: DiskUsage? {
        guard let stats, stats.diskTotal > 0 else { return nil }
        return DiskUsage(total: stats.diskTotal, free: stats.diskFree)
    }

    private var freeSpace: String {
        guard let disk else { return "—" }
        let free = FileSizeFormatter.format(disk.free)
        return L10n.tr("\(free) 可用", "\(free) free", "Свободно: \(free)")
    }

    private var capacity: String {
        guard let disk else { return "—" }
        let total = FileSizeFormatter.format(disk.total)
        return L10n.tr("总容量 \(total)", "\(total) total")
    }

    private var diskHelp: String {
        guard let disk else { return diskName }
        return diskName + "\n" + L10n.tr("已用", "Used", "Занято") + " " + FileSizeFormatter.format(disk.used)
    }
}

private struct HomeGauge: View {
    let title: String
    let symbol: String
    let value: Double?
    let tint: Color
    let caption: String
    let detail: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                let fraction = min(1, max(0, value ?? 0))
                let color = fraction > 0.9 ? Color.orange : tint
                let stroke = StrokeStyle(lineWidth: 9, lineCap: .round)
                Circle().stroke(color.opacity(0.13), style: stroke)
                Circle().trim(from: 0, to: fraction)
                    .stroke(AngularGradient(colors: [color.opacity(0.64), color, color],
                                            center: .center, startAngle: .zero, endAngle: .degrees(360)), style: stroke)
                    .rotationEffect(.degrees(-90))
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.35), value: fraction)
                VStack(spacing: 4) {
                    Image(systemName: symbol).font(.system(size: 16, weight: .medium)).foregroundStyle(color)
                    Text(value == nil ? "—" : fraction.formatted(.percent.precision(.fractionLength(0))))
                        .font(.system(size: 23, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                }
            }
            .frame(width: 104, height: 104).padding(5)
            Text(title).font(.system(size: 15, weight: .semibold)).padding(.top, 10)
            Text(caption).font(.system(size: 12, weight: .medium)).padding(.top, 5)
            Text(detail).font(.caption).foregroundStyle(.secondary).padding(.top, 4)
        }
        .lineLimit(1).minimumScaleFactor(0.75)
        .frame(minWidth: 0, maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}
