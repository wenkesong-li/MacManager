import Foundation

/// A mounted volume preserves the filesystem's original capacity reports.
/// Derive percentages with the same clamping rules as the menu bar.
public struct VolumeInfo: Equatable, Identifiable, Sendable {
    public let id = UUID()
    public let name: String
    public let url: URL
    public let fileSystemType: String?
    public let totalCapacity, availableCapacity: UInt64

    public init(name: String, url: URL, totalCapacity: UInt64, availableCapacity: UInt64,
                fileSystemType: String? = nil) {
        self.url = url
        self.name = name
        self.fileSystemType = fileSystemType
        self.totalCapacity = totalCapacity
        self.availableCapacity = availableCapacity
    }

    private var usage: DiskUsage { .init(total: totalCapacity, free: availableCapacity) }
    public var usedCapacity: UInt64 { usage.used }
    public var usagePercentage: Double { usage.usedFraction }

    public static func == (lhs: Self, rhs: Self) -> Bool { lhs.url == rhs.url }
}
