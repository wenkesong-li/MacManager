import Foundation

/// Counts use the system's file-size scale and the user's locale. Prevent a
/// large logical file size from trapping during conversion to signed bytes.
public enum FileSizeFormatter {
    public static func format(_ bytes: UInt64) -> String {
        format(Int64(clamping: bytes))
    }

    public static func format(_ bytes: Int64) -> String {
        style.format(bytes)
    }

    private static var style: ByteCountFormatStyle {
        ByteCountFormatStyle(style: .file, spellsOutZero: false, locale: AppLanguage.displayLocale)
    }

    public static func shortFormat(_ bytes: UInt64) -> (value: String, unit: String) {
        let count = Int64(clamping: bytes)
        let label = style.attributed.format(count)
        var number = ""
        var unit = ""
        for run in label.runs {
            let value = String(label[run.range].characters)
            if case .unit = run.byteCount { unit += value }
            if case .value = run.byteCount { number += value }
        }
        return number.isEmpty ? (String(label.characters), "") : (number, unit)
    }
}
