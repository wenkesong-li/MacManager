import Foundation
import os

/// Dispatch the potentially blocking capacity probe outside the cooperative
/// executor. At most one read may be waiting on the storage service.
public final class PurgeableSpaceProbe: Sendable {
    private let cache = OSAllocatedUnfairLock(initialState: (bytes: UInt64?.none, loading: false))
    private let measure: @Sendable () -> UInt64?

    public init(read: @escaping @Sendable () -> UInt64? = PurgeableSpaceProbe.readStartupVolume) {
        measure = read
    }

    public var lastKnown: UInt64? { cache.withLock { $0.bytes } }

    public func refresh() async -> UInt64? {
        let snapshot = cache.withLock { state in
            let prior = state
            state.loading = true
            return prior
        }
        guard !snapshot.loading else { return snapshot.bytes }
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async { [cache, measure] in
                let value = measure()
                let latest = cache.withLock { state in
                    state = (value ?? state.bytes, false)
                    return state.bytes
                }
                continuation.resume(returning: latest)
            }
        }
    }

    @Sendable public static func readStartupVolume() -> UInt64? {
        let disk = URL(filePath: "/", directoryHint: .isDirectory)
        let details = try? disk.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        guard let bytes = details?.volumeAvailableCapacityForImportantUsage, bytes > 0,
              let device = DiskUsage.startup() else { return nil }
        return DiskUsage.purgeableBytes(availableForImportantUsage: UInt64(bytes), statfsFree: device.free)
    }
}
