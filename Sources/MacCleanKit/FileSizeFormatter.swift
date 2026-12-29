import Foundation

/// Counts use the system's file-size scale and the user's locale. Prevent a
/// large logical file size from trapping during conversion to signed bytes.
public enum FileSizeFormatter {
    public static func format(_ bytes: UInt64) -> String {
        format(Int64(clamping: bytes))
    }

    public static func format(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    public static func shortFormat(_ bytes: UInt64) -> (value: String, unit: String) {
        let count = Int64(clamping: bytes)
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.includesUnit = false
        let number = formatter.string(fromByteCount: count)
        formatter.includesUnit = true
        formatter.includesCount = false
        return (number, formatter.string(fromByteCount: count))
    }
}
