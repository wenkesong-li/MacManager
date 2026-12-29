import Darwin

extension UInt64 {
    /// A malformed block count must not wrap into an apparently small size.
    func bytesPerUnit(_ scale: UInt64) -> UInt64 {
        let product = multipliedReportingOverflow(by: scale)
        return product.overflow ? .max : product.partialValue
    }
}

public struct DiskUsage: Equatable, Sendable {
    public let total, free: UInt64

    public init(total: UInt64, free: UInt64) {
        self.total = total
        self.free = min(total, free)
    }

    public var used: UInt64 { total - free }
    public var usedFraction: Double { Double(used) / Double(max(total, 1)) }

    public static func fromStatfs(blocks: UInt64, availableBlocks: UInt64, blockSize: UInt64) -> DiskUsage {
        DiskUsage(total: blocks.bytesPerUnit(blockSize), free: availableBlocks.bytesPerUnit(blockSize))
    }

    static func startup() -> DiskUsage? {
        var record = statfs()
        guard statfs("/", &record) == 0, record.f_bsize > 0 else { return nil }
        return fromStatfs(blocks: UInt64(clamping: record.f_blocks),
                          availableBlocks: UInt64(clamping: record.f_bavail),
                          blockSize: UInt64(record.f_bsize))
    }

    public static func purgeableBytes(availableForImportantUsage: UInt64, statfsFree: UInt64) -> UInt64 {
        availableForImportantUsage - min(statfsFree, availableForImportantUsage)
    }

    public func addingPurgeable(_ purgeable: UInt64) -> DiskUsage {
        DiskUsage(total: total, free: free + min(used, purgeable))
    }
}
