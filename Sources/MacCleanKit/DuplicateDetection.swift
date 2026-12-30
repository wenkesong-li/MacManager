import Foundation

public enum DuplicateDetection {
    public static let maxHashableFileSize: UInt64 = 500 * 1024 * 1024

    /// Preserve discovery order without relying on a randomized dictionary
    /// iteration order. No intermediate arrays of (hash, file) pairs.
    private struct Buckets<Key: Hashable> {
        var indices: [Key: Int] = [:]
        var rows: [[FileItem]] = []

        mutating func append(_ item: FileItem, for key: Key) {
            if let position = indices[key] {
                rows[position].append(item)
            } else {
                indices[key] = rows.count
                rows.append([item])
            }
        }

        var collisions: [[FileItem]] { rows.filter { $0.count > 1 } }
    }

    public static func sizeGroups(_ files: [FileItem], includeLarge: Bool = false) -> [[FileItem]] {
        var buckets = Buckets<UInt64>()
        for item in files where includeLarge || item.size <= maxHashableFileSize {
            buckets.append(item, for: item.size)
        }
        return buckets.collisions
    }

    public static func partialGroups(_ pairs: [(key: String, item: FileItem)]) -> [[FileItem]] {
        var buckets = Buckets<String>()
        for pair in pairs { buckets.append(pair.item, for: pair.key) }
        return buckets.collisions
    }

    public static func fullGroupsAndDedupHardLinks(_ pairs: [(key: String, item: FileItem)]) -> [[FileItem]] {
        partialGroups(pairs).compactMap { files in
            let unique = dedupHardLinks(files)
            return unique.count > 1 ? unique : nil
        }
    }

    public static func dedupHardLinks(_ group: [FileItem]) -> [FileItem] {
        var tracker = HardLinkTracker()
        return group.filter { item in
            guard item.inode != 0 else { return true }
            let device = UInt64(UInt32(bitPattern: item.deviceID))
            return tracker.firstSighting(of: .init(device: device, inode: item.inode))
        }
    }

    private static let copyHints = ["backup", "/.trash/", " copy", "(copy", " 2.", " (1)", " (2)", " (3)"]

    public static func isLikelyBackupCopy(_ url: URL) -> Bool {
        looksCopied(url.path(percentEncoded: false))
    }

    private static func looksCopied(_ path: String) -> Bool {
        let lower = path.lowercased()
        return copyHints.contains { lower.contains($0) }
    }

    /// Compute each copy's rank once, including the path and its depth.
    private static func rank(_ item: FileItem) -> (Int, Int, Date, String) {
        let path = item.url.path(percentEncoded: false)
        let depth = path.split(separator: "/").count
        let created = item.creationDate ?? item.modificationDate ?? .distantFuture
        return (looksCopied(path) ? 1 : 0, depth, created, path)
    }

    public static func chooseOriginal(_ group: [FileItem]) -> FileItem {
        precondition(!group.isEmpty, "Choosing a keeper requires at least one file")
        var winner = group[0]
        var best = rank(winner)
        for item in group.dropFirst() {
            let score = rank(item)
            if score < best {
                best = score
                winner = item
            }
        }
        return winner
    }

    /// Both presentation and bulk selection use the same survivor.
    private static func split(_ files: [FileItem], references: Set<URL>? = nil) -> DuplicateDisplayGroup? {
        guard files.count > 1 else { return nil }
        if let references {
            let originals = files.filter { references.contains($0.url) }
            guard !originals.isEmpty, originals.count < files.count else { return nil }
            let keeper = chooseOriginal(originals)
            var seen = Set<URL>()
            let extras = files.filter { !references.contains($0.url) && seen.insert($0.url).inserted }
            return DuplicateDisplayGroup(original: keeper, duplicates: extras,
                                         additionalOriginals: originals.filter { $0.url != keeper.url })
        }
        let keeper = chooseOriginal(files)
        var seen: Set<URL> = [keeper.url]
        let extras = files.filter { seen.insert($0.url).inserted }
        guard !extras.isEmpty else { return nil }
        return DuplicateDisplayGroup(original: keeper, duplicates: extras)
    }

    public static func extractDeletableDuplicates(_ groups: [[FileItem]]) -> [FileItem] {
        groups.flatMap { split($0)?.duplicates ?? [] }
    }

    public static func displayGroups(_ groups: [[FileItem]], references: Set<URL>? = nil) -> [DuplicateDisplayGroup] {
        groups.compactMap { split($0, references: references) }.sorted { a, b in
            if a.wastedSpace != b.wastedSpace { return a.wastedSpace > b.wastedSpace }
            return a.original.url.path(percentEncoded: false) < b.original.url.path(percentEncoded: false)
        }
    }
}

public struct DuplicateDisplayGroup: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let original: FileItem
    public let duplicates: [FileItem]
    /// Additional matches inside the reference folder are also protected.
    public let additionalOriginals: [FileItem]
    /// Only the scanner can establish that the original may also be removed.
    /// Never probe disk permissions from a SwiftUI row or during bulk selection.
    public let canChangeOriginal: Bool

    public init(id: UUID = UUID(), original: FileItem, duplicates: [FileItem],
                canChangeOriginal: Bool = false, additionalOriginals: [FileItem] = []) {
        self.id = id
        self.original = original
        self.duplicates = duplicates
        self.additionalOriginals = additionalOriginals
        self.canChangeOriginal = canChangeOriginal && additionalOriginals.isEmpty
    }

    public var allFiles: [FileItem] { [original] + additionalOriginals + duplicates }

    /// Total copies in the set, including the kept original.
    public var copyCount: Int { duplicates.count + additionalOriginals.count + 1 }

    /// Bytes reclaimable by removing the extras (every copy is the same size).
    public var wastedSpace: UInt64 {
        let (total, overflow) = original.size.multipliedReportingOverflow(by: UInt64(duplicates.count))
        return overflow ? .max : total
    }

    public var formattedWastedSpace: String {
        FileSizeFormatter.format(wastedSpace)
    }
}
