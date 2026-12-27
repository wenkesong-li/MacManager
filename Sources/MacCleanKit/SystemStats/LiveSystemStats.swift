import Foundation

/// Share CPU and network deltas between the home page and the M icon. When
/// the standalone widget owns the icon, the app samples only while on Home.
@MainActor
package final class LiveSystemStats {
    package static let shared = LiveSystemStats()

    package struct Reading: Sendable {
        package let stats: SystemStatsCollector.SystemStats?
        package let network: NetworkSpeedMonitor.NetworkSpeed?
        package let updated: Date
    }

    private let collector = SystemStatsCollector()
    private let network = NetworkSpeedMonitor()
    private let purgeable = PurgeableSpaceProbe()
    private var nextProbe = ContinuousClock.now
    private var nextSample = ContinuousClock.now
    private var last: Reading?
    private var pending: Task<Reading, Never>?

    package func read(force: Bool = false) async -> Reading {
        if let pending { return await pending.value }
        let now = ContinuousClock.now
        if !force, now < nextSample, let last { return last }
        if force || now >= nextProbe {
            nextProbe = now.advanced(by: .seconds(15))
            // A slow storage service must not hold up CPU and network data.
            Task { [purgeable] in _ = await purgeable.refresh() }
        }
        let task = Task { [collector, network, last, purgeable] in
            async let snapshot = try? withTimeout(.seconds(2)) { await collector.collect() }
            async let speed = try? withTimeout(.seconds(2)) { await network.measure() }
            var stats = await snapshot
            if let extra = purgeable.lastKnown, let s = stats {
                stats?.diskFree = DiskUsage(total: s.diskTotal, free: s.diskFree).addingPurgeable(extra).free
            }
            let rates = await speed
            return Reading(stats: stats ?? last?.stats, network: rates ?? last?.network,
                           updated: stats == nil ? last?.updated ?? .distantPast : Date())
        }
        pending = task
        let result = await task.value
        pending = nil
        nextSample = .now.advanced(by: last == nil ? .milliseconds(900) : .milliseconds(2400))
        last = result
        return result
    }
}
