import SwiftUI
import AppKit
import OSLog
import MacCleanKit

/// The shared M status item supplies live readings continuously. Health alerts,
/// connected devices and recommendations only run in the optional login helper.
@MainActor
@Observable
final class MenuStatsModel {
    static let shared = MenuStatsModel()

    private(set) var stats: SystemStatsCollector.SystemStats?
    private(set) var networkSpeed: NetworkSpeedMonitor.NetworkSpeed?
    private(set) var devices: ConnectedDevices?
    private(set) var protection: SharedAppState.ProtectionStatus?
    private(set) var tips: [TipsEngine.Tip] = []

    private let devicesCollector = ConnectedDevicesCollector()
    private let tipsEngine = TipsEngine()
    private let healthMonitor = HealthMonitor()
    private var diagnostics: Task<Void, Never>?
    private var tickCount = 0

    private static let log = Logger(subsystem: MCConstants.menuBundleIdentifier, category: "SystemStats")

    private init() {}

    func dismissTip(id: String) {
        SharedAppState.dismissTip(id: id)
        tips.removeAll { $0.id == id }
    }

    func update(stats: SystemStatsCollector.SystemStats?, networkSpeed: NetworkSpeedMonitor.NetworkSpeed?) {
        self.stats = stats
        self.networkSpeed = networkSpeed
        protection = SharedAppState.protectionStatus
        guard diagnostics == nil else { return }
        let checkDevices = tickCount % 10 == 0
        tickCount += 1
        diagnostics = Task {
            defer { diagnostics = nil }
            if let stats { await healthMonitor.evaluate(stats: stats) }
            guard checkDevices else { return }
            if let devices = await timed("devices", budget: .seconds(3), { await self.devicesCollector.collect() }) {
                self.devices = devices
            }
            if let tips = await timed("tips", budget: .seconds(3), { await self.tipsEngine.generateTips() }) {
                self.tips = tips
            }
        }
    }

    /// Run one collector step under a timeout, returning nil if it overruns its
    /// budget so the loop keeps going. Slow / timed-out steps are logged so a
    /// hang can be pinned to a specific collector from a user's Console.
    private func timed<T: Sendable>(
        _ label: String,
        budget: Duration,
        _ op: @escaping @Sendable () async -> T
    ) async -> T? {
        let start = ContinuousClock.now
        do {
            let value = try await withTimeout(budget) { await op() }
            let elapsed = ContinuousClock.now - start
            if elapsed > .milliseconds(500) {
                Self.log.warning("stats step '\(label, privacy: .public)' slow: \(elapsed.description, privacy: .public)")
            }
            return value
        } catch {
            Self.log.error("stats step '\(label, privacy: .public)' exceeded its budget; skipping this tick")
            return nil
        }
    }
}
