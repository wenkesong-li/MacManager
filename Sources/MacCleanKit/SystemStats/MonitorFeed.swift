import SwiftUI

package struct MonitorReadings: Sendable {
    package typealias Row = ProcessStatsCollector.ProcessStats
    package let stats: SystemStatsCollector.SystemStats?
    package let network: NetworkSpeedMonitor.NetworkSpeed?
    package let processes: [Row]
    package let sampling: Bool

    package var topCPU: Row? {
        processes.lazy.filter { $0.isApp && $0.cpuPercent != nil }
            .max { ($0.cpuPercent ?? 0) < ($1.cpuPercent ?? 0) }
    }

    package var powerRanking: [Row] { ProcessStatsCollector.energyRanking(processes) }

    package static var powerHint: String {
        L10n.tr("显示最近采样区间的估算 CPU 功耗。应用包含可识别的子进程，不代表整机耗电。",
                "Estimated CPU power over the last sample. Apps include identifiable subprocesses. This does not represent total device power.")
    }

    package static func watts(_ value: Double?) -> String {
        guard let value, value.isFinite, value >= 0 else { return "—" }
        let digits = value >= 1 ? 2 : (value < 0.01 ? 1 : 0)
        if value > 0 && value < 0.0001 {
            return "<" + 0.1.formatted(.number.locale(AppLanguage.displayLocale)) + " mW"
        }
        let number = value >= 1 ? value : value * 1000
        return number.formatted(.number.precision(.fractionLength(0...digits)).locale(AppLanguage.displayLocale))
            + (value >= 1 ? " W" : " mW")
    }
}

/// Drive all visible monitors from one timer. A paused or obscured view stops
/// consuming updates, even if another window still has an active subscription.
@MainActor
package final class MonitorFeed {
    package static let shared = MonitorFeed()
    private var subscribers: [UUID: AsyncStream<MonitorReadings>.Continuation] = [:]
    private var poll: Task<Void, Never>?
    private var latest: (time: ContinuousClock.Instant, reading: MonitorReadings)?

    package func updates() -> AsyncStream<MonitorReadings> {
        let id = UUID()
        let (stream, continuation) = AsyncStream<MonitorReadings>.makeStream(bufferingPolicy: .bufferingNewest(1))
        subscribers[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { @MainActor in self?.disconnect(id) }
        }
        if let latest, ContinuousClock.now - latest.time < .seconds(8) {
            continuation.yield(latest.reading)
        }
        if poll == nil {
            poll = Task {
                while !Task.isCancelled {
                    async let rows = ProcessStatsCollector.shared.getProcessStats()
                    let reading = await LiveSystemStats.shared.read()
                    let processes = await rows
                    guard !Task.isCancelled else { return }
                    // CPU deltas disappear on the first reading after sleep, too.
                    // Missing energy alone may just mean unsupported counters.
                    let warmingUp = !processes.isEmpty && !processes.contains { $0.cpuPercent != nil }
                    let fresh = Date().timeIntervalSince(reading.updated) < 8
                    let sample = MonitorReadings(stats: fresh ? reading.stats : nil,
                                                 network: fresh ? reading.network : nil,
                                                 processes: processes, sampling: warmingUp)
                    latest = (.now, sample)
                    for subscriber in subscribers.values { subscriber.yield(sample) }
                    do { try await Task.sleep(for: .milliseconds(warmingUp ? 1150 : 2600)) }
                    catch { return }
                }
            }
        }
        return stream
    }

    private func disconnect(_ id: UUID) {
        subscribers[id] = nil
        guard subscribers.isEmpty else { return }
        poll?.cancel()
        poll = nil
        latest = nil
    }
}

package struct ThermalBadge: View {
    private let state: ProcessInfo.ThermalState?

    package init(state: ProcessInfo.ThermalState?) {
        self.state = state
    }

    private var label: String {
        switch state {
        case .nominal: L10n.tr("正常", "Nominal")
        case .fair: L10n.tr("温热", "Warm")
        case .serious: L10n.tr("较热", "Hot")
        case .critical: L10n.tr("过热", "Critical")
        default: "—"
        }
    }
    private var tint: Color {
        switch state {
        case .nominal: .green
        case .fair: .yellow
        case .serious: .orange
        case .critical: .red
        default: .secondary
        }
    }

    package var body: some View {
        HStack(spacing: 5) {
            Circle().fill(tint).frame(width: 6, height: 6)
            Text(label).lineLimit(1).font(.caption.weight(.medium))
        }
        .padding(.vertical, 4).padding(.horizontal, 8)
        .background(tint.opacity(0.12), in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.tr("散热状态", "Thermal state"))
        .accessibilityValue(label)
        .help(L10n.tr("散热状态", "Thermal state") + " · " + label)
    }
}
