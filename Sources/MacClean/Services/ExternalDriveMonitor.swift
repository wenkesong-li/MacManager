import AppKit
import DiskArbitration
import MacCleanKit
import Observation
#if canImport(FSKit)
import FSKit
#endif

enum NTFSPlugin: Equatable {
    case unavailable, missing, disabled, enabled, unknown

    static let appID = "com.ntfstool.aile"
    static let storeURL = URL(string: "macappstore://apps.apple.com/app/id1510209857")!

    @MainActor static func status() async -> Self {
        #if canImport(FSKit)
        if #available(macOS 26, *) {
            let installed = NSWorkspace.shared.urlForApplication(withBundleIdentifier: appID) != nil
            do {
                let modules = try await FSClient.shared.installedExtensions
                if let module = modules.first(where: { $0.bundleIdentifier == appID + ".fskit" }) {
                    return module.isEnabled ? .enabled : .disabled
                }
                return installed ? .unknown : .missing
            } catch {
                return installed ? .unknown : .missing
            }
        }
        #endif
        return .unavailable
    }
}

// Disk Arbitration includes partitions which never acquired a mount point.
// No timers or background scans while the sheet is closed.
private func externalMediaChanged() {
    Task { @MainActor in ExternalDriveMonitor.shared.scheduleRefresh() }
}

@Observable @MainActor
final class ExternalDriveMonitor {
    static let shared = ExternalDriveMonitor()
    private(set) var volumes: [ExternalDrive] = []
    private(set) var plugin: NTFSPlugin = .unknown
    private(set) var refreshing = false
    private(set) var workingID: UInt64?
    var error: String?
    var notice: String?

    @ObservationIgnored private var listeners = 0
    @ObservationIgnored private var session: DASession?
    @ObservationIgnored private var pending: Task<Void, Never>?
    @ObservationIgnored private var reloadNeeded = false
    var busy: Bool { workingID != nil }

    func start() {
        listeners += 1
        guard listeners == 1 else { return }
        if let s = DASessionCreate(nil) {
            // Some removable media omit DeviceInternal entirely. Treat events
            // only as invalidations. The inventory restricts results to external disks.
            DARegisterDiskAppearedCallback(s, nil, { _, _ in externalMediaChanged() }, nil)
            DARegisterDiskDisappearedCallback(s, nil, { _, _ in externalMediaChanged() }, nil)
            let keys = [kDADiskDescriptionVolumePathKey, kDADiskDescriptionVolumeKindKey,
                        kDADiskDescriptionVolumeNameKey] as CFArray
            DARegisterDiskDescriptionChangedCallback(s, nil, keys,
                { _, _, _ in externalMediaChanged() }, nil)
            DASessionSetDispatchQueue(s, .main)
            session = s
        }
        notice = nil
        refresh()
    }

    func stop() {
        listeners = max(0, listeners - 1)
        guard listeners == 0 else { return }
        if let session { DASessionSetDispatchQueue(session, nil) }
        session = nil
        pending?.cancel()
        volumes = []
        reloadNeeded = false
    }

    func scheduleRefresh() {
        guard listeners > 0 else { return }
        pending?.cancel()
        pending = Task {
            do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
            refresh()
        }
    }

    func refresh() {
        guard listeners > 0 else { return }
        if busy || refreshing { reloadNeeded = true; return }
        refreshing = true
        reloadNeeded = false
        Task {
            async let driver = NTFSPlugin.status()
            do {
                let drives = try await ExternalDrives.list()
                if listeners > 0 { volumes = drives }
                if error == DriveError.inventory.localizedDescription { error = nil }
            } catch {
                volumes = []
                self.error = error.localizedDescription
            }
            let reported = await driver
            // FSClient may omit extensions owned by another host app. A
            // volume probed by ntfstool is positive evidence in that case.
            plugin = volumes.contains(where: { $0.usesNTFSTool }) ? .enabled : reported
            refreshing = false
            if reloadNeeded { scheduleRefresh() }
        }
    }

    func perform(_ drive: ExternalDrive, action: @escaping @MainActor (ExternalDrive) async throws -> Void) {
        guard !busy else { return }
        workingID = drive.id
        error = nil
        notice = nil
        Task {
            defer {
                workingID = nil
                refresh()
            }
            do {
                let token = try await AppOperationActivity.shared.begin()
                defer { AppOperationActivity.shared.end(token) }
                try await action(drive)
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}
