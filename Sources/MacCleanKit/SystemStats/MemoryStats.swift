import Foundation

public struct VMStatistics: Equatable, Sendable {
    public let activeCount, inactiveCount, wireCount, freeCount, compressorPageCount: UInt64

    public init(activeCount: UInt64, inactiveCount: UInt64, wireCount: UInt64,
                freeCount: UInt64, compressorPageCount: UInt64) {
        self.activeCount = activeCount
        self.inactiveCount = inactiveCount
        self.wireCount = wireCount
        self.freeCount = freeCount
        self.compressorPageCount = compressorPageCount
    }

    fileprivate func residentBytes(pageSize: UInt64) -> UInt64 {
        // Reclaimable inactive and free pages do not contribute to this value.
        var pages = activeCount
        for count in [wireCount, compressorPageCount] {
            let sum = pages.addingReportingOverflow(count)
            pages = sum.overflow ? .max : sum.partialValue
        }
        return pages.bytesPerUnit(pageSize)
    }
}

public struct MemoryUsage: Equatable, Sendable {
    public let total, used, swapUsed: UInt64

    /// A utilization ratio for the progress meter, not a kernel pressure event.
    public var pressure: Double { Double(min(used, total)) / Double(max(total, 1)) }

    public init(physicalTotal: UInt64, vmStats: VMStatistics, pageSize: UInt64, swapUsed: UInt64 = 0) {
        self.init(total: physicalTotal, used: vmStats.residentBytes(pageSize: pageSize), swapUsed: swapUsed)
    }

    public init(total: UInt64, used: UInt64, swapUsed: UInt64 = 0) {
        self.total = total
        self.used = used
        self.swapUsed = swapUsed
    }
}
