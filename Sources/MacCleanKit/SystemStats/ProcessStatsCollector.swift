import AppKit
import Darwin
import Foundation

// Both libproc counters are expressed in Mach absolute time, not nanoseconds.
// Convert only the delta to avoid overflow and loss of precision on long uptimes.
package enum ProcessCPUClock {
    private static let nanosecondsPerTick: Double = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return Double(info.numer) / Double(info.denom)
    }()

    package static func percent(ticks: UInt64, elapsedNanoseconds: Double) -> Double {
        Double(ticks) * nanosecondsPerTick * 100 / elapsedNanoseconds
    }
}

/// One sampler for all visible resource windows. CPU is per core, and memory
/// is resident bytes per process (shared pages can occur in several rows).
package actor ProcessStatsCollector {
    static let shared = ProcessStatsCollector()

    package struct ProcessStats: Identifiable, Sendable {
        package let id: Int32
        let started: UInt64
        package let name: String
        package let cpuPercent: Double?
        package let memoryBytes: UInt64
        package let bundleIdentifier: String?
        package let appURL: URL?
        package let isApp: Bool
        package let canQuit: Bool
        package let sustainedLoad: Bool
        /// Mean CPU power over the last sampling interval. Never battery draw.
        package let powerWatts: Double?
        package fileprivate(set) var appPowerWatts: Double?
        package fileprivate(set) var appPowerProcessCount = 0
    }

    private struct Energy {
        let start: UInt64
        let nanojoules: UInt64

        static func read(_ pid: pid_t) -> Energy? {
            var usage = rusage_info_v6()
            let result = withUnsafeMutablePointer(to: &usage) { pointer in
                pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                    proc_pid_rusage(pid, RUSAGE_INFO_V6, $0)
                }
            }
            // A system without energy counters can return success and zeros.
            // An unchanged *positive* cumulative counter is a real idle sample.
            guard result == 0, usage.ri_proc_start_abstime > 0, usage.ri_energy_nj > 0 else { return nil }
            return Energy(start: usage.ri_proc_start_abstime, nanojoules: usage.ri_energy_nj)
        }

        func watts(since old: Energy?, elapsedNanoseconds: UInt64) -> Double? {
            guard let old, old.start == start, nanojoules >= old.nanojoules, elapsedNanoseconds > 0 else { return nil }
            // nJ/ns = W. ri_penergy_nj is already part of the total.
            return Double(nanojoules - old.nanojoules) / Double(elapsedNanoseconds)
        }
    }

    private struct Baseline {
        let parent: Int32
        let uid: uid_t
        let energy: Energy?
        let started: UInt64
        let time: UInt64
        let busy: UInt64
        let cpuSince: UInt64?
        let memorySince: UInt64?
    }

    private var previous: [Int32: Baseline] = [:]
    private var cached: [ProcessStats] = []
    private var lastSample: ContinuousClock.Instant?

    func getProcessStats() -> [ProcessStats] {
        // Unlike uptime, ContinuousClock advances during system sleep.
        let current = ContinuousClock.now
        if let lastSample {
            let age = current - lastSample
            if age < .seconds(1), !cached.isEmpty { return cached }
            if age > .seconds(8) { previous.removeAll(keepingCapacity: true) }
        }
        let now = DispatchTime.now().uptimeNanoseconds

        var applications: [Int32: NSRunningApplication] = [:]
        for app in NSWorkspace.shared.runningApplications where !app.isTerminated {
            applications[app.processIdentifier] = app
        }
        let capacity = max(512, Int(proc_listallpids(nil, 0)) + 128)
        var pids = [pid_t](repeating: 0, count: capacity)
        let count = Int(proc_listallpids(&pids, Int32(capacity * MemoryLayout<pid_t>.stride)))
        var next: [Int32: Baseline] = [:]
        var rows: [ProcessStats] = []
        let maxCPU = Double(ProcessInfo.processInfo.activeProcessorCount) * 100
        for pid in pids.prefix(max(0, count)) where pid > 0 && next[pid] == nil {
            guard var info = Self.info(pid) else { continue }
            let started = Self.startTime(info.pbsd)
            let busy = info.ptinfo.pti_total_system &+ info.ptinfo.pti_total_user
            let bytes = info.ptinfo.pti_resident_size
            let energy = Energy.read(pid)
            var powerWatts: Double?
            var cpu: Double?
            var cpuSince: UInt64?
            var memorySince: UInt64? = bytes >= 2_000_000_000 ? now : nil
            // Throw away stale deltas after suspension, PID reuse, or counters
            // moving backwards. Never subtract UInt64 counters unchecked.
            if let old = previous[pid], old.started == started, busy >= old.busy,
               now > old.time, now - old.time <= 8_000_000_000 {
                let load = min(maxCPU, ProcessCPUClock.percent(ticks: busy - old.busy, elapsedNanoseconds: Double(now - old.time)))
                cpu = load
                powerWatts = energy?.watts(since: old.energy, elapsedNanoseconds: now - old.time)
                if load >= 80 { cpuSince = old.cpuSince ?? old.time }
                if memorySince != nil { memorySince = old.memorySince ?? now }
            }
            next[pid] = Baseline(
                parent: Int32(bitPattern: info.pbsd.pbi_ppid), uid: info.pbsd.pbi_uid, energy: energy,
                started: started, time: now, busy: busy, cpuSince: cpuSince, memorySince: memorySince
            )
            let sustained = now - (cpuSince ?? now) >= 10_000_000_000 || now - (memorySince ?? now) >= 10_000_000_000
            let app = applications[pid]
            let name: String = app?.localizedName ?? withUnsafeBytes(of: &info.pbsd.pbi_name) { buffer -> String in
                String(decoding: buffer.prefix { $0 != 0 }, as: UTF8.self)
            }
            let regular = app?.activationPolicy == .regular
            rows.append(ProcessStats(
                id: pid, started: started, name: name.isEmpty ? "PID \(pid)" : name,
                cpuPercent: cpu, memoryBytes: bytes, bundleIdentifier: app?.bundleIdentifier,
                appURL: regular ? app?.bundleURL : nil, isApp: regular,
                canQuit: regular && Self.canQuit(app, info.pbsd), sustainedLoad: sustained, powerWatts: powerWatts
            ))
        }
        Self.groupPower(&rows, samples: next)
        previous = next
        lastSample = current
        cached = rows
        return rows
    }

    static func energyRanking(_ rows: [ProcessStats]) -> [ProcessStats] {
        rows.filter { $0.isApp && $0.appPowerWatts != nil }.sorted { left, right in
            if left.appPowerWatts != right.appPowerWatts {
                return (left.appPowerWatts ?? 0) > (right.appPowerWatts ?? 0)
            }
            if left.name != right.name { return left.name < right.name }
            return left.id < right.id
        }
    }

    /// Only fold an application’s own helper executables into its total.
    /// A parent PID alone would wrongly bill shells, editors or browsers for
    /// unrelated applications they launch. Keep per-PID values untouched.
    private static func groupPower(_ rows: inout [ProcessStats], samples: [pid_t: Baseline]) {
        var apps = [pid_t: Int]()
        for index in rows.indices where rows[index].isApp {
            apps[rows[index].id] = index
            if let watts = rows[index].powerWatts {
                rows[index].appPowerWatts = watts
                rows[index].appPowerProcessCount = 1
            }
        }
        guard !apps.isEmpty else { return }
        var path = [UInt8](repeating: 0, count: 4 * Int(MAXPATHLEN))
        for index in rows.indices where !rows[index].isApp {
            let pid = rows[index].id
            guard let watts = rows[index].powerWatts, var child = samples[pid] else { continue }
            // Bound the traversal even for an inconsistent or cyclic process snapshot.
            for _ in 0..<16 {
                guard child.parent > 1, let parent = samples[child.parent],
                      parent.uid == child.uid, parent.started <= child.started else { break }
                guard let owner = apps[child.parent] else {
                    child = parent
                    continue
                }
                guard let current = rows[owner].appPowerWatts,
                      let bundle = rows[owner].appURL, bundle.pathExtension == "app" else { break }
                let length = proc_pidpath(pid, &path, UInt32(path.count))
                guard length > 0, path.prefix(Int(length)).starts(with: (bundle.path + "/Contents/").utf8) else { break }
                rows[owner].appPowerWatts = current + watts
                rows[owner].appPowerProcessCount += 1
                break
            }
        }
    }

    private static func info(_ pid: pid_t) -> proc_taskallinfo? {
        var result = proc_taskallinfo()
        let size = Int32(MemoryLayout<proc_taskallinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTASKALLINFO, 0, &result, size) == size,
              result.pbsd.pbi_pid == UInt32(pid) else { return nil }
        return result
    }

    private static func startTime(_ bsd: proc_bsdinfo) -> UInt64 {
        bsd.pbi_start_tvsec * 1_000_000 + bsd.pbi_start_tvusec
    }

    private static func canQuit(_ app: NSRunningApplication?, _ bsd: proc_bsdinfo) -> Bool {
        guard let app, !app.isTerminated, app.activationPolicy == .regular,
              app.processIdentifier > 1, app.processIdentifier != getpid(),
              bsd.pbi_uid == getuid(), bsd.pbi_ruid == getuid(), startTime(bsd) > 0,
              let url = app.bundleURL, url.pathExtension == "app",
              !url.path.hasPrefix("/System/Library/"),
              let id = app.bundleIdentifier, !id.isEmpty,
              !id.hasPrefix(MCConstants.bundleIdentifier + "."),
              ResourceHogsPolicy.canQuit(bundleIdentifier: id) else { return false }
        return true
    }

    /// Resolve the original application again at the moment of confirmation.
    @MainActor package static func validatedQuitTarget(for row: ProcessStats) -> NSRunningApplication? {
        guard row.canQuit, let app = NSRunningApplication(processIdentifier: row.id),
              app.bundleIdentifier == row.bundleIdentifier, app.bundleURL == row.appURL,
              let current = info(row.id), startTime(current.pbsd) == row.started,
              canQuit(app, current.pbsd) else { return nil }
        return app
    }
}
