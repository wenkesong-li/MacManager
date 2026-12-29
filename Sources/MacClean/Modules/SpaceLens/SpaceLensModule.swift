import Foundation
import MacCleanKit

public struct SpaceLensModule: ScanModule {
    public let id = "space_lens"
    public var name: String { L10n.tr("空间透视", "Space Lens", "Карта диска") }
    public let category = ModuleCategory.files
    public let includedInSmartScan = false

    public init() {}

    // Folder sizes are visualized on demand and never become cleanup targets.
    public func scan() async -> [ScanResult] { [] }
}

public extension VolumeInfo {
    static func mountedVolumes() -> [VolumeInfo] {
        let keys: Set<URLResourceKey> = [
            .volumeNameKey, .volumeLocalizedFormatDescriptionKey, .volumeTotalCapacityKey,
            .volumeAvailableCapacityKey, .volumeAvailableCapacityForImportantUsageKey
        ]
        let roots = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: Array(keys), options: .skipHiddenVolumes
        ) ?? []
        var seen = Set<URL>()
        var volumes = [VolumeInfo]()
        for root in roots where seen.insert(root.standardizedFileURL).inserted {
            guard let details = try? root.resourceValues(forKeys: keys) else { continue }
            // Non-APFS volumes may only provide raw free bytes. Some drivers
            // return a negative sentinel for a capacity they cannot measure.
            let total = UInt64(clamping: details.volumeTotalCapacity ?? 0)
            let available: UInt64
            if let reclaimable = details.volumeAvailableCapacityForImportantUsage, reclaimable >= 0 {
                available = UInt64(reclaimable)
            } else {
                available = UInt64(clamping: details.volumeAvailableCapacity ?? 0)
            }
            volumes.append(VolumeInfo(
                name: details.volumeName ?? root.lastPathComponent, url: root,
                totalCapacity: total, availableCapacity: total > 0 ? min(total, available) : available,
                fileSystemType: details.volumeLocalizedFormatDescription
            ))
        }
        return volumes
    }
}
