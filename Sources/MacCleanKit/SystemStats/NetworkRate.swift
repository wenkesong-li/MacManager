import Foundation

public enum NetworkRate {
    public static func bytesPerSecond(current: UInt64, previous: UInt64, elapsed: TimeInterval) -> Double {
        let difference = current.subtractingReportingOverflow(previous)
        guard !difference.overflow, elapsed.isFinite, elapsed > 0 else { return 0 }
        let rate = Double(difference.partialValue) / elapsed
        return rate.isFinite ? rate : 0
    }

    public static func format(_ bytesPerSecond: Double) -> String {
        guard bytesPerSecond.isFinite, bytesPerSecond >= 0 else { return "--" }
        switch bytesPerSecond {
        case ..<1_000: return String(format: "%.0f B/s", bytesPerSecond)
        case ..<1_000_000: return String(format: "%.0f KB/s", bytesPerSecond / 1e3)
        default: return String(format: "%.1f MB/s", bytesPerSecond / 1e6)
        }
    }
}
