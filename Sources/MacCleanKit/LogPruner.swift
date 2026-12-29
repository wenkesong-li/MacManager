import Foundation

public enum LogPruner {
    public static func pruning(_ logText: String, olderThan cutoff: Date) -> String {
        replacement(for: logText, before: cutoff) ?? logText
    }

    /// Only copy text when at least one record expires. Keep contiguous
    /// spans in their original encoding, including whitespace and line endings.
    static func replacement(for source: String, before cutoff: Date) -> String? {
        let stamp = ISO8601DateFormatter()
        var previous: Substring?
        var expired = false
        var pending = source.startIndex
        var output = ""

        var start = source.startIndex
        while start < source.endIndex {
            let end = source[start...].firstIndex(where: \.isNewline) ?? source.endIndex
            let line = source[start..<end]
            start = end == source.endIndex ? end : source.index(after: end)
            // Logs use a leading ISO-8601 field followed by a space.
            // Preserve unknown or malformed lines, including blank ones.
            guard let space = line.firstIndex(of: " ") else { continue }
            let prefix = line[..<space]
            guard prefix.count >= 20, prefix.count <= 25,
                  prefix.last == "Z" || prefix.last?.isNumber == true else { continue }
            if prefix != previous {
                previous = prefix
                expired = stamp.date(from: String(prefix)).map { $0 < cutoff } ?? false
            }
            guard expired else { continue }
            output.append(contentsOf: source[pending..<line.startIndex])
            pending = start
        }
        guard pending != source.startIndex else { return nil }
        output.append(contentsOf: source[pending...])
        if source.last?.isNewline == false, output.last?.isNewline == true {
            output.removeLast()
        }
        return output
    }
}
