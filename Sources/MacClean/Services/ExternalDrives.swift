import Foundation
import DiskArbitration
import IOKit
import MacCleanKit

/// Keep the media registry identity as well as the BSD name. A replug can
/// immediately reuse diskNsM, including while a confirmation is on screen.
struct ExternalDrive: Identifiable, Sendable, Equatable {
    let id: UInt64
    let device: String
    let whole: String
    let wholeID: UInt64
    let name: String
    let bus: String
    let format: String?
    let usesNTFSTool: Bool
    let size: UInt64
    let free: UInt64?
    let root: URL?
    let mediaWritable: Bool
    let writable: Bool

    var isNTFS: Bool { format == "NTFS" }
    var path: String { "/dev/" + device }

    static func registryID(_ name: String) -> UInt64? {
        guard let match = IOBSDNameMatching(kIOMainPortDefault, 0, name) else { return nil }
        let object = IOServiceGetMatchingService(kIOMainPortDefault, match)
        guard object != IO_OBJECT_NULL else { return nil }
        defer { IOObjectRelease(object) }
        var result: UInt64 = 0
        guard IORegistryEntryGetRegistryEntryID(object, &result) == KERN_SUCCESS else { return nil }
        return result
    }

    var connected: Bool {
        Self.registryID(device) == id && Self.registryID(whole) == wholeID
    }
}

enum DriveError: LocalizedError {
    case inventory, changed, mount, eject, open
    var errorDescription: String? {
        switch self {
        case .inventory: L10n.tr("无法读取磁盘列表，请刷新后重试。", "Couldn’t read the drive list. Refresh and try again.")
        case .changed: L10n.tr("磁盘已断开或状态已改变，请刷新后重试。", "The drive was disconnected or changed. Refresh and try again.")
        case .mount: L10n.tr("无法挂载此分区。请在磁盘工具中检查，保留数据时不要抹掉磁盘。", "Couldn’t mount this partition. Check it in Disk Utility. Do not erase the drive if you need the data.")
        case .eject: L10n.tr("无法推出。请关闭正在使用此磁盘的文件后重试。", "Couldn’t eject. Close any files on the drive and try again.")
        case .open: L10n.tr("无法打开此位置，请检查磁盘和访问权限。", "Can’t open this location. Check the drive and access permissions.")
        }
    }
}

enum ExternalDrives {
    private typealias Properties = [String: Any]
    private struct Partition: Sendable {
        let device: String
        let whole: String
    }

    private static func valid(_ name: String) -> Bool {
        name.range(of: #"^disk[0-9]+(s[0-9]+)*$"#, options: .regularExpression) != nil
    }

    private static func properties(_ args: [String]) async throws -> Properties {
        let result = await BoundedProcess.run("/usr/sbin/diskutil", args, timeout: .seconds(8))
        try Task.checkCancellation()
        guard result.succeeded,
              let record = try? PropertyListSerialization.propertyList(from: result.stdoutData, format: nil) as? Properties
        else { throw DriveError.inventory }
        return record
    }

    /// "Microsoft Basic Data" and MBR type 07 can contain exFAT, NTFS or
    /// encrypted data. Use the file system probe, never the partition hint.
    // diskutil can describe an FSKit NTFS volume as exFAT. The kernel
    // mount table identifies the live driver. Also verify the mount source
    // before using a path that could have been reclaimed by a different disk.
    private static func mountedType(at root: URL, device: String) throws -> String {
        var fs = statfs()
        guard statfs(root.path, &fs) == 0 else { throw DriveError.changed }
        func string<T>(_ field: T) -> String {
            withUnsafeBytes(of: field) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        }
        guard string(fs.f_mntfromname) == "/dev/" + device else { throw DriveError.changed }
        return string(fs.f_fstypename).lowercased()
    }

    private static func probedKind(_ device: String) -> String? {
        guard let session = DASessionCreate(nil),
              let disk = DADiskCreateFromBSDName(nil, session, device),
              let description = DADiskCopyDescription(disk) as? [String: Any] else { return nil }
        return (description[kDADiskDescriptionVolumeKindKey as String] as? String)?.lowercased()
    }

    private static func format(_ info: Properties, driver: String) -> String? {
        if driver.contains("ntfs") { return "NTFS" }
        if driver == "exfat" { return "exFAT" }
        let type = (info["FilesystemType"] as? String ?? "").lowercased()
        let label = info["FilesystemName"] as? String ?? ""
        if type.contains("ntfs") || label.uppercased().contains("NTFS") { return "NTFS" }
        switch type {
        case "exfat": return "exFAT"
        case "msdos", "fat", "fat32":
            let desc = label + (info["FilesystemUserVisibleName"] as? String ?? "")
            return desc.contains("32") ? "FAT32" : desc.contains("16") ? "FAT16" : "FAT"
        case "apfs": return "APFS"
        case "hfs": return "HFS+"
        default: return label.isEmpty ? nil : label
        }
    }

    private static func partitions() async throws -> [Partition] {
        let list = try await properties(["list", "-plist", "external"])
        guard let disks = list["AllDisksAndPartitions"] as? [Properties] else { throw DriveError.inventory }
        var candidates: [Partition] = []
        for disk in disks {
            guard let whole = disk["DeviceIdentifier"] as? String, valid(whole),
                  disk["OSInternal"] as? Bool != true else { continue }
            let partitions = disk["Partitions"] as? [Properties] ?? []
            for part in partitions.isEmpty ? [disk] : partitions {
                guard let id = part["DeviceIdentifier"] as? String, valid(id),
                      part["OSInternal"] as? Bool != true else { continue }
                let content = part["Content"] as? String ?? ""
                guard !["EFI", "Microsoft Reserved", "Apple_Boot", "Apple_APFS", "Apple_APFS_Container",
                        "Apple_APFS_ISC", "Apple_APFS_Recovery"].contains(content),
                      !content.hasSuffix("_partition_scheme") else { continue }
                candidates.append(Partition(device: id, whole: whole))
            }
            // An APFS container gets a synthesized BSD disk. Eject only its
            // physical parent, and never guess a parent for multi-store sets.
            if let stores = disk["APFSPhysicalStores"] as? [Properties], stores.count == 1,
               let store = stores[0]["DeviceIdentifier"] as? String,
               let parent = disks.first(where: { disk in
                   (disk["Partitions"] as? [Properties])?.contains { $0["DeviceIdentifier"] as? String == store } == true
               })?["DeviceIdentifier"] as? String, valid(parent) {
                for volume in disk["APFSVolumes"] as? [Properties] ?? [] {
                    guard let id = volume["DeviceIdentifier"] as? String, valid(id),
                          let path = volume["MountPoint"] as? String, path.hasPrefix("/Volumes/") else { continue }
                    candidates.append(Partition(device: id, whole: parent))
                }
            }
        }
        return candidates
    }

    static func list() async throws -> [ExternalDrive] {
        let candidates = try await partitions()
        var result: [ExternalDrive] = []
        // Bound process concurrency even on a disk with many partitions.
        for start in stride(from: 0, to: candidates.count, by: 4) {
            try Task.checkCancellation()
            let batch = candidates[start...].prefix(4)
            await withTaskGroup(of: ExternalDrive?.self) { group in
                for part in batch { group.addTask { try? await inspect(part) } }
                for await drive in group { if let drive { result.append(drive) } }
            }
        }
        try Task.checkCancellation()
        return result.sorted { $0.device.localizedStandardCompare($1.device) == .orderedAscending }
    }

    private static func inspect(_ part: Partition) async throws -> ExternalDrive? {
        guard let token = ExternalDrive.registryID(part.device),
              let wholeID = ExternalDrive.registryID(part.whole) else { return nil }
        let info = try await properties(["info", "-plist", "/dev/" + part.device])
        guard info["Internal"] as? Bool == false, info["OSInternalMedia"] as? Bool != true,
              info["DeviceIdentifier"] as? String == part.device,
              ExternalDrive.registryID(part.device) == token else { return nil }
        let path = info["MountPoint"] as? String ?? ""
        guard path.isEmpty || path.hasPrefix("/Volumes/") else { return nil }
        let url = path.isEmpty ? nil : URL(fileURLWithPath: path, isDirectory: true)
        // Even without a mount, Disk Arbitration retains the probed FSKit
        // short name. VolumeType and partition hints can be misleading.
        let driver = try url.map { try mountedType(at: $0, device: part.device) } ?? probedKind(part.device) ?? ""
        let format = format(info, driver: driver)
        let bus = info["BusProtocol"] as? String ?? ""
        // Include Windows filesystem images, but never present a mounted
        // app installer or a network share as a USB device.
        if bus == "Disk Image", !["NTFS", "exFAT", "FAT", "FAT16", "FAT32"].contains(format ?? "") { return nil }
        let attrs = try? url?.resourceValues(forKeys: [.volumeIsReadOnlyKey, .volumeTotalCapacityKey, .volumeAvailableCapacityKey])
        let media = info["WritableMedia"] as? Bool == true
        let name = (info["VolumeName"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return ExternalDrive(id: token, device: part.device, whole: part.whole, wholeID: wholeID,
            name: name.isEmpty ? (url?.lastPathComponent ?? part.device) : name, bus: bus, format: format,
            usesNTFSTool: ["ntfstool", "ntfstooloss", "ntfspro"].contains(driver),
            size: attrs?.volumeTotalCapacity.map { UInt64(clamping: $0) } ?? (info["Size"] as? UInt64 ?? 0),
            free: attrs?.volumeAvailableCapacity.map { UInt64(clamping: $0) }, root: url, mediaWritable: media,
            writable: media && info["WritableVolume"] as? Bool == true && attrs?.volumeIsReadOnly == false)
    }

    static func current(_ drive: ExternalDrive) async throws -> ExternalDrive {
        guard drive.connected,
              let live = try await inspect(Partition(device: drive.device, whole: drive.whole)),
              live.id == drive.id, live.wholeID == drive.wholeID, live.format == drive.format,
              live.root == drive.root, live.writable == drive.writable else { throw DriveError.changed }
        return live
    }

    static func mount(_ drive: ExternalDrive, readOnly: Bool) async throws {
        let live = try await current(drive)
        guard live.root == nil, live.format != nil, live.connected else { throw DriveError.changed }
        let args = readOnly ? ["mount", "readOnly", live.path] : ["mount", live.path]
        let result = await BoundedProcess.run("/usr/sbin/diskutil", args, timeout: .seconds(25))
        guard result.succeeded, live.connected,
              let mounted = try await inspect(Partition(device: live.device, whole: live.whole)),
              mounted.root != nil else { throw DriveError.mount }
    }

    static func eject(_ drive: ExternalDrive) async throws {
        let live = try await current(drive)
        let info = try await properties(["info", "-plist", "/dev/" + live.whole])
        guard info["WholeDisk"] as? Bool == true, info["Internal"] as? Bool == false,
              info["DeviceIdentifier"] as? String == live.whole, live.connected else { throw DriveError.changed }
        let result = await BoundedProcess.run("/usr/sbin/diskutil", ["eject", "/dev/" + live.whole], timeout: .seconds(30))
        guard result.succeeded else { throw DriveError.eject }
    }
}
