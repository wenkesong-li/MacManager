import Darwin
import Foundation
import IOKit
import IOKit.ps
import os

/// Called only from the daemon's serial queue. No paths, programs or arguments
/// come from clients. SleepDisabled persists across boots and power changes.
enum LidPower {
    private static let marker = "/private/var/db/com.wenkesongli.MacManager.LidHelper.active"
    private static let legacy = "/private/var/db/com.wenkesongli.MacManager.lid"

    private static func property(_ name: String) -> Bool? {
        let domain = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard domain != 0 else { return nil }
        defer { IOObjectRelease(domain) }
        return IORegistryEntryCreateCFProperty(domain, name as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? Bool
    }

    static var disabled: Bool? { property("SleepDisabled") }

    static var safePower: Bool {
        guard property("AppleClamshellState") != nil,
              ProcessInfo.processInfo.thermalState != .critical,
              let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let source = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() else { return false }
        return source as String == kIOPSACPowerValue
    }

    private static func absent(_ path: String) -> Bool {
        var info = stat()
        return lstat(path, &info) == -1 && errno == ENOENT
    }

    static var owned: Bool {
        var info = stat()
        return lstat(marker, &info) == 0 && info.st_uid == 0 &&
            (info.st_mode & S_IFMT) == S_IFDIR && info.st_mode & 0o077 == 0
    }

    private enum Operation { case read, enable, restore }
    private static let draining = OSAllocatedUnfairLock<Process?>(initialState: nil)

    private static func pmset(_ operation: Operation) -> String? {
        // Never confirm a rollback while a timed-out writer can still run.
        guard draining.withLock({ previous in
            if previous?.isRunning == true { return false }
            previous = nil
            return true
        }) else { return nil }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        process.environment = ["PATH": "/usr/bin:/bin", "LC_ALL": "C"]
        process.arguments = switch operation {
        case .read: ["-g"]
        case .enable: ["-a", "disablesleep", "1"]
        case .restore: ["-a", "disablesleep", "0"]
        }
        let pipe = operation == .read ? Pipe() : nil
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = (pipe as Any?) ?? FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let finished = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in finished.signal() }
        do { try process.run() } catch { return nil }
        guard finished.wait(timeout: .now() + 3) == .success else {
            if process.isRunning { process.terminate() }
            if finished.wait(timeout: .now() + 1) == .timedOut {
                draining.withLock { $0 = process }
            }
            return nil
        }
        guard process.terminationStatus == 0 else { return nil }
        guard let pipe else { return "" }
        guard let data = try? pipe.fileHandleForReading.readToEnd() else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    private static func setting() -> Bool? {
        guard let output = pmset(.read), output.contains("Currently in use:") else { return nil }
        for line in output.split(separator: "\n") {
            let fields = line.split(whereSeparator: \.isWhitespace)
            guard fields.first == "SleepDisabled" else { continue }
            guard fields.count == 2, fields[1] == "0" || fields[1] == "1" else { return nil }
            return fields[1] == "1"
        }
        // pmset omits unset keys. Require a readable settings dictionary and
        // an explicit kernel false before accepting the default.
        guard output.contains("System-wide power settings:"), disabled == false else { return nil }
        return false
    }

    private static func confirmed(_ value: Bool) -> Bool {
        setting() == value && disabled == value
    }

    private static func settle(_ value: Bool) -> Bool {
        for _ in 0..<10 {
            if disabled == value { break }
            usleep(100_000)
        }
        return confirmed(value)
    }

    static func start() -> Bool {
        guard geteuid() == 0, safePower, absent(legacy), confirmed(false),
              mkdir(marker, 0o700) == 0, owned else { return false }
        // Close the preflight race without taking over an external session.
        guard absent(legacy), safePower, confirmed(false) else {
            rmdir(marker)
            return false
        }
        guard pmset(.enable) != nil, settle(true), safePower else {
            _ = restore()
            return false
        }
        return true
    }

    // A guarded correction outside a lease can only ENABLE normal sleep.
    // It must never take over an existing lease or legacy rollback.
    static func allowSleep() -> Bool {
        guard geteuid() == 0, absent(marker), absent(legacy),
              property("AppleClamshellState") != nil, confirmed(true) else { return false }
        return pmset(.restore) != nil && settle(false)
    }

    static func reassertLease() -> Bool {
        guard geteuid() == 0, owned, absent(legacy), safePower, confirmed(false) else { return false }
        return pmset(.enable) != nil && settle(true) && safePower
    }

    static func restore() -> Bool {
        guard geteuid() == 0 else { return false }
        if absent(marker) { return true }
        guard owned, absent(legacy), let current = setting() else { return false }
        if current {
            guard pmset(.restore) != nil, settle(false) else { return false }
        } else if disabled != false {
            return false
        }
        // A failed restore leaves the marker in place for the next launch.
        return rmdir(marker) == 0
    }
}
