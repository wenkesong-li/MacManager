import AppKit
import Darwin
import MacCleanKit
import Observation
import os

/// Local, bounded incident history. No window titles, filenames or clipboard data.
struct HealthIncident: Codable, Identifiable, Sendable {
    enum Kind: String, Codable { case stall, recovered, load, blocked, restarting, crash, unavailable }
    var id = UUID()
    var date = Date()
    let kind: Kind
    let seconds: Int
    let cpu: Int
    let memoryMB: Int
    let page: String?
}

@MainActor @Observable
final class RuntimeHealth {
    static let shared = RuntimeHealth()
    private(set) var events = HealthJournal.read()
    var autoRecover = UserDefaults.standard.bool(forKey: "health.autoRecover") {
        didSet {
            UserDefaults.standard.set(autoRecover, forKey: "health.autoRecover")
            configure()
        }
    }
    var timeout = [30, 60, 120].contains(UserDefaults.standard.integer(forKey: "health.timeout"))
        ? UserDefaults.standard.integer(forKey: "health.timeout") : 60 {
        didSet {
            UserDefaults.standard.set(timeout, forKey: "health.timeout")
            configure()
        }
    }

    func start() {
        HealthSampler.shared.start()
        configure()
    }

    private func configure() {
        HealthSampler.shared.configure(enabled: autoRecover, timeout: timeout)
    }

    func clear() { HealthSampler.shared.clear() }
    func reload() { events = HealthJournal.read() }

    // Register a single one-shot observation when safe. Invalidate the cached
    // approval immediately if protected work starts between two heartbeats.
    private let observing = OSAllocatedUnfairLock(initialState: false)
    func heartbeat() -> HealthBeat {
        let page = NSApp.keyWindow is ServiceConfirmation
            ? SidebarItem.devControl.deepLinkID : ManagerStatus.shared.focusedState?.workspace.selected.deepLinkID
        guard autoRecover else { return HealthBeat(page: page) }
        let blocked = NSApp.modalWindow != nil || NSApp.windows.contains { $0.attachedSheet != nil }
            || CaptureEditor.shared.hasOpenEditors || protectedWork
        if !blocked, !observing.withLock({ $0 }) {
            observing.withLock { $0 = true }
            withObservationTracking {
                _ = protectedWork
            } onChange: { [observing] in
                observing.withLock { $0 = false }
                HealthSampler.shared.suspendRecovery()
            }
        }
        return HealthBeat(blocked: blocked, page: page)
    }

    private var protectedWork: Bool {
        let viewer = ImageViewer.shared
        return FileWorkspace.shared.busy || LocalTrashStatus.shared.busy
            || ScreenRecorder.shared.phase != .idle || CaptureManager.shared.busy
            || viewer.working || viewer.edited || viewer.markup != nil
            || LocalDeveloperServices.shared.hasManagedWork || DeveloperControl.shared.busy
            || LidSession.shared.busy || ManagedUpgradeCenter.shared.busy
            || SelfUpdateController.shared.blocksRecovery
    }
}

private enum HealthJournal {
    static let key = "health.incidents.v1"
    static func read() -> [HealthIncident] {
        guard let data = UserDefaults.standard.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([HealthIncident].self, from: data)) ?? []
    }
    static func add(_ event: HealthIncident) {
        let entries = [event] + read().prefix(19)
        if let data = try? JSONEncoder().encode(entries) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}

struct HealthBeat: Sendable {
    var blocked = true
    var page: String?
}

/// The timer must be independent of the main run loop. Only one outstanding
/// heartbeat is allowed so a blockage cannot cause a backlog of UI work.
final class HealthSampler: @unchecked Sendable {
    static let shared = HealthSampler()
    private let queue = DispatchQueue(label: "MacManager.Health", qos: .utility)
    private let restartSafe = OSAllocatedUnfairLock(initialState: false)
    private let stopping = OSAllocatedUnfairLock(initialState: false)
    private var timer: DispatchSourceTimer?
    private var observer: RecoveryObserver?
    private var pending: TimeInterval?
    private var lastBeat = HealthBeat()
    private var timeout = 60
    private var reported = false
    private var restartConsidered = false
    private var previous: (cpu: UInt64, time: TimeInterval)?
    private var cpu = 0
    private var memoryMB = 0
    private var window: [(time: TimeInterval, ticks: UInt64, memoryMB: Int)] = []
    private var heavyReported = false
    private var lastTick: TimeInterval?

    private var now: TimeInterval { Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) / 1e9 }
    private var operating: Bool {
        AppOperationActivity.shared.isBusy || AppOperationActivity.shared.isPreparingUpdate
    }

    func start() {
        queue.async { [self] in
            guard timer == nil else { return }
            let source = DispatchSource.makeTimerSource(queue: queue)
            source.schedule(deadline: .now() + 1, repeating: 1, leeway: .milliseconds(160))
            source.setEventHandler { [weak self] in self?.tick() }
            timer = source
            source.resume()
        }
    }

    func suspendRecovery() {
        restartSafe.withLock { $0 = false }
        queue.async { [self] in observer?.setArmed(false) }
    }

    func configure(enabled: Bool, timeout: Int) {
        if !enabled { suspendRecovery() }
        queue.async { [self] in
            self.timeout = timeout
            if !enabled {
                observer?.stop()
                observer = nil
            } else if observer == nil {
                observer = RecoveryObserver()
                if observer == nil { record(.unavailable) }
            }
        }
    }

    func stop() {
        stopping.withLock { $0 = true }
        queue.sync {
            timer?.cancel()
            timer = nil
            observer?.stop()
            observer = nil
        }
    }

    func clear() {
        queue.async {
            UserDefaults.standard.removeObject(forKey: HealthJournal.key)
            Task { @MainActor in RuntimeHealth.shared.reload() }
        }
    }

    private func record(_ kind: HealthIncident.Kind, seconds: Int = 0, averageCPU: Int? = nil) {
        HealthJournal.add(HealthIncident(kind: kind, seconds: seconds, cpu: averageCPU ?? cpu,
                                         memoryMB: memoryMB, page: lastBeat.page))
        Task { @MainActor in RuntimeHealth.shared.reload() }
    }

    private func tick() {
        guard !stopping.withLock({ $0 }) else { return }
        let time = now
        // The machine may have been suspended or the process paused in a debugger.
        if let lastTick, time - lastTick > 4 {
            if pending != nil { pending = time }
            window.removeAll(keepingCapacity: true)
            heavyReported = false
            previous = nil
        }
        lastTick = time
        if observer != nil && operating { observer?.setArmed(false) }
        sampleResources(at: time)
        if let pending {
            let elapsed = Int(time - pending)
            if elapsed >= 5 && !reported {
                reported = true
                record(.stall, seconds: elapsed)
            }
            if elapsed >= timeout && !restartConsidered, let observer {
                restartConsidered = true
                guard canRestart, observer.requestRestart(), canRestart else {
                    observer.setArmed(false)
                    record(.blocked, seconds: elapsed)
                    return
                }
                record(.restarting, seconds: elapsed)
                // The relauncher waits for our actual exit. Never signal another PID.
                UserDefaults.standard.synchronize()
                Darwin._exit(75)
            }
            return
        }

        pending = time
        DispatchQueue.main.async { [self] in
            // A main-thread reply that races a restart acknowledgement
            // cancels recovery even before this queue can consume the reply.
            restartSafe.withLock { $0 = false }
            let beat = RuntimeHealth.shared.heartbeat()
            queue.async { [self] in
                if let pending, reported { record(.recovered, seconds: Int(now - pending)) }
                pending = nil
                lastBeat = beat
                reported = false
                restartConsidered = false
                if let observer {
                    let safe = !beat.blocked && !operating
                    restartSafe.withLock { $0 = safe }
                    observer.setArmed(safe)
                }
            }
        }
    }

    private var canRestart: Bool {
        !lastBeat.blocked && restartSafe.withLock { $0 } && !operating && !stopping.withLock { $0 }
    }

    private func sampleResources(at time: TimeInterval) {
        var info = rusage_info_v2()
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(getpid(), RUSAGE_INFO_V2, $0)
            }
        }
        guard result == 0 else {
            previous = nil
            window.removeAll(keepingCapacity: true)
            return
        }
        let total = info.ri_user_time &+ info.ri_system_time
        memoryMB = Int(info.ri_phys_footprint / 1_048_576)
        if let previous, total >= previous.cpu, time > previous.time {
            cpu = Int(ProcessCPUClock.percent(ticks: total - previous.cpu,
                                              elapsedNanoseconds: (time - previous.time) * 1e9).rounded())
        } else {
            window.removeAll(keepingCapacity: true)
            heavyReported = false
        }
        previous = (total, time)
        // A busy layout loop can average half a core without hitting 80%
        // every second. Use an elapsed-time window and hysteresis for this app.
        window.append((time, total, memoryMB))
        while window.count > 1 && time - window[1].time >= 10 { window.removeFirst() }
        guard let first = window.first, time - first.time >= 10 else { return }
        let average = ProcessCPUClock.percent(ticks: total - first.ticks,
                                              elapsedNanoseconds: (time - first.time) * 1e9)
        if average >= 50 || window.allSatisfy({ $0.memoryMB >= 2048 }) {
            guard !heavyReported else { return }
            heavyReported = true
            record(.load, seconds: Int(time - first.time), averageCPU: Int(average.rounded()))
        } else if average < 35 && memoryMB < 1800 {
            heavyReported = false
        }
    }
}

/// Opt-in child of this exact executable. It only reopens its own bundle,
/// never receives an arbitrary executable or target PID, and never kills an app.
private final class RecoveryObserver {
    static let argument = "--observe-health-parent"
    private static let lastKey = "health.lastRecovery"
    private let process = Process()
    private let pipe = Pipe()
    private let acknowledgements = Pipe()
    private var armed = false

    init?() {
        guard let executable = Bundle.main.executableURL, Bundle.main.bundleURL.pathExtension == "app" else { return nil }
        process.executableURL = executable
        process.arguments = [Self.argument]
        process.standardInput = pipe
        process.standardOutput = acknowledgements
        process.standardError = FileHandle.nullDevice
        guard fcntl(pipe.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1) != -1 else { return nil }
        do { try process.run() } catch { return nil }
    }

    private static var allowed: Bool {
        let last = UserDefaults.standard.double(forKey: lastKey)
        return Date().timeIntervalSince1970 - last >= 900
    }

    func setArmed(_ value: Bool) {
        guard value != armed else { return }
        armed = value && send(1)
        if !value { _ = send(0) }
    }

    func requestRestart() -> Bool {
        // Do not exit on the strength of a pipe write alone. Only a child
        // that validated our path, settings and request can acknowledge it.
        guard armed, Self.allowed, send(2) else { return false }
        var fd = pollfd(fd: acknowledgements.fileHandleForReading.fileDescriptor,
                        events: Int16(POLLIN), revents: 0)
        var receipt: UInt8 = 0
        return poll(&fd, 1, 1_000) == 1 && Darwin.read(fd.fd, &receipt, 1) == 1
            && receipt == 2 && process.isRunning
    }

    func stop() {
        _ = send(3)
        try? pipe.fileHandleForWriting.close()
    }

    private func send(_ byte: UInt8) -> Bool {
        guard process.isRunning else { return false }
        do { try pipe.fileHandleForWriting.write(contentsOf: Data([byte])); return true }
        catch { return false }
    }

    static func observe() {
        let parent = getppid()
        var buffer = [CChar](repeating: 0, count: 4096)
        guard parent > 1, let exe = Bundle.main.executableURL,
              proc_pidpath(parent, &buffer, UInt32(buffer.count)) > 0,
              URL(fileURLWithPath: String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)).resolvingSymlinksInPath()
                == exe.resolvingSymlinksInPath() else { return }
        var state: UInt8 = 0
        while true {
            var byte: UInt8 = 0
            let n = Darwin.read(STDIN_FILENO, &byte, 1)
            if n == -1 && errno == EINTR { continue }
            if n == 0 { break }
            guard n == 1, byte <= 2 else { return }
            if byte == 2 {
                guard state == 1, allowed, UserDefaults.standard.bool(forKey: "health.autoRecover"),
                      FileManager.default.isExecutableFile(atPath: exe.path),
                      Darwin.write(STDOUT_FILENO, &byte, 1) == 1 else { return }
            }
            state = byte
        }
        guard state != 0, allowed else { return }
        for _ in 0..<50 where getppid() == parent { usleep(100_000) }
        guard getppid() != parent else { return }
        // Force Quit, a normal process exit and logout are not crash evidence.
        if state == 1 {
            guard confirmedCrash(of: parent, executable: exe) else { return }
            HealthJournal.add(HealthIncident(kind: .crash, seconds: 0, cpu: 0, memoryMB: 0, page: nil))
        }
        guard UserDefaults.standard.bool(forKey: "health.autoRecover"), allowed,
              FileManager.default.isExecutableFile(atPath: exe.path) else { return }
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: lastKey)
        UserDefaults.standard.synchronize()
        let open = Process()
        open.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        open.arguments = ["-g", Bundle.main.bundleURL.path]
        try? open.run()
    }

    private static func confirmedCrash(of pid: pid_t, executable: URL) -> Bool {
        let folder = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/DiagnosticReports", isDirectory: true)
        let since = Date().addingTimeInterval(-10)
        for _ in 0..<12 {
            sleep(1)
            let reports = (try? FileManager.default.contentsOfDirectory(at: folder,
                includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey])) ?? []
            for file in reports where file.lastPathComponent.hasPrefix(executable.lastPathComponent + "-") && file.pathExtension == "ips" {
                guard let meta = try? file.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]),
                      let date = meta.contentModificationDate, date >= since, (meta.fileSize ?? 0) < 8_000_000,
                      let data = try? Data(contentsOf: file), let line = data.firstIndex(of: 10),
                      let report = try? JSONSerialization.jsonObject(with: data.suffix(from: line + 1)) as? [String: Any],
                      report["pid"] as? Int == Int(pid), report["procPath"] as? String == executable.path,
                      let exception = report["exception"] as? [String: Any], let type = exception["type"] as? String,
                      ["EXC_BAD_ACCESS", "EXC_BAD_INSTRUCTION", "EXC_ARITHMETIC", "EXC_BREAKPOINT",
                       "EXC_CRASH", "EXC_GUARD"].contains(type),
                      !["SIGKILL", "SIGTERM"].contains(exception["signal"] as? String ?? "") else { continue }
                return true
            }
        }
        return false
    }
}

extension RuntimeHealth {
    static func runObserverIfNeeded() -> Bool {
        guard CommandLine.arguments.dropFirst().first == RecoveryObserver.argument else { return false }
        RecoveryObserver.observe()
        return true
    }
}
