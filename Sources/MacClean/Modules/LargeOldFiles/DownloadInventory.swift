import Darwin
import Foundation
import MacCleanKit
import UniformTypeIdentifiers

/// User-initiated, metadata-only inventory. Downloads never enter Smart Scan's
/// automatic selection and a file has exactly one bucket, even if it is old and large.
struct DownloadInventory: Sendable {
    enum Kind: CaseIterable, Sendable {
        case installer, archive, media, document, other

        static func classify(_ url: URL, type: UTType?) -> Self {
            switch url.pathExtension.lowercased() {
            case "dmg", "pkg", "mpkg", "iso", "msi", "exe", "xip": return .installer
            case "zip", "rar", "7z", "tar", "tgz", "gz", "bz2", "xz", "zst": return .archive
            case "pdf", "doc", "docx", "ppt", "pptx", "xls", "xlsx", "pages", "key",
                 "numbers", "epub", "md", "txt", "csv": return .document
            default: break
            }
            guard let type else { return .other }
            if type.conforms(to: .image) || type.conforms(to: .audiovisualContent) { return .media }
            if type.conforms(to: .text) || type.conforms(to: .pdf) { return .document }
            if type.conforms(to: .archive) { return .archive }
            return .other
        }
    }

    struct Entry: Identifiable, Sendable {
        var id: URL { file.url }
        let file: FileItem
        let kind: Kind
        let date: Date
        fileprivate let changed: timespec

        /// Recheck immediately before each trash batch, including after waiting
        /// for Finder to finish earlier batches. Never trust cached URL metadata.
        func isCurrent() -> Bool {
            guard let info = DownloadInventory.eligibleInfo(id) else { return false }
            return info.st_dev == file.deviceID && info.st_ino == file.inode
                && UInt64(clamping: info.st_size) == file.size
                && info.st_ctimespec.tv_sec == changed.tv_sec
                && info.st_ctimespec.tv_nsec == changed.tv_nsec
        }
    }

    struct Filter: Equatable, Sendable {
        enum Order: CaseIterable, Sendable { case size, oldest, name }
        var kind: Kind?
        var days = 0
        var megabytes = 0
        var query = ""
        var order = Order.size
    }

    struct Matches: Sendable {
        var entries: [Entry] = []
        var counts: [Kind: Int] = [:]
        var bytes: UInt64 = 0
        var total = 0
    }

    let entries: [Entry]
    let partial: Bool

    func matches(_ filter: Filter, now: Date = .now) async throws -> Matches {
        let query = filter.query.trimmingCharacters(in: .whitespacesAndNewlines)
        let threshold = UInt64(filter.megabytes) * 1_000_000
        let cutoff = now.addingTimeInterval(-Double(filter.days) * 86_400)
        var result = Matches()
        for entry in entries {
            try Task.checkCancellation()
            guard entry.file.size >= threshold, filter.days == 0 || entry.date < cutoff,
                  query.isEmpty || entry.file.name.localizedStandardContains(query) else { continue }
            result.counts[entry.kind, default: 0] += 1
            result.total += 1
            guard filter.kind == nil || filter.kind == entry.kind else { continue }
            result.bytes.addFileBytes(entry.file.size)
            result.entries.append(entry)
        }
        switch filter.order {
        case .size: result.entries.sort { $0.file.size > $1.file.size }
        case .oldest: result.entries.sort { $0.date < $1.date }
        case .name: result.entries.sort { $0.file.name.localizedStandardCompare($1.file.name) == .orderedAscending }
        }
        try Task.checkCancellation()
        return result
    }

    private static let incomplete: Set<String> = [
        "download", "crdownload", "part", "partial", "opdownload", "aria2", "filepart",
        "tmp", "temp", "icloud", "downloading", "bc!", "ut!", "qb!"
    ]

    // A broad scan can reach a partially downloaded folder before seeing
    // any of the individual files it contains.
    static func isIncompleteTransfer(_ url: URL) -> Bool {
        url.pathComponents.contains {
            incomplete.contains(($0 as NSString).pathExtension.lowercased())
        } || FileManager.default.fileExists(atPath: url.path(percentEncoded: false) + ".aria2")
    }

    static func eligibleInfo(_ url: URL) -> stat? {
        var info = stat()
        let path = url.path(percentEncoded: false)
        guard lstat(path, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_flags & UInt32(SF_DATALESS | UF_HIDDEN | UF_IMMUTABLE | SF_IMMUTABLE) == 0,
              info.st_nlink == 1, !isIncompleteTransfer(url) else { return nil }
        return info
    }

    static func scan(root: URL = MCConstants.downloads,
                     exclusions: [String] = FolderExclusionPreferences.paths) async throws -> Self {
        let base = root.path
        guard !exclusions.contains(where: { PathExclusion.isInside(base, root: $0) }) else {
            throw SafetyGuard.SafetyError.userExcluded(base)
        }
        // TCC can allow access(2) but deny opening the directory. An empty
        // enumerator in that case doesn't mean Downloads is empty.
        let fd = open(base, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else {
            if errno == ENOENT { throw CocoaError(.fileReadNoSuchFile) }
            throw CocoaError(.fileReadNoPermission)
        }
        var directory = stat()
        let readable = fstat(fd, &directory) == 0 && access(base, X_OK) == 0
        close(fd)
        guard readable else { throw CocoaError(.fileReadNoPermission) }
        let keys: Set<URLResourceKey> = [
            .isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey, .isPackageKey,
            .contentTypeKey, .addedToDirectoryDateKey, .isAliasFileKey
        ]
        var partial = false
        guard let cursor = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: Array(keys),
            options: [.skipsHiddenFiles, .skipsPackageDescendants],
            errorHandler: { _, _ in partial = true; return true }
        ) else { throw CocoaError(.fileReadNoPermission) }
        var entries = [Entry]()
        while let url = cursor.nextObject() as? URL {
            try Task.checkCancellation()
            let path = url.path(percentEncoded: false)
            if exclusions.contains(where: { PathExclusion.isInside(path, root: $0) })
                || incomplete.contains(url.pathExtension.lowercased()) {
                // On a regular file skipDescendants can prune the *next*
                // directory instead, losing unrelated completed downloads.
                if url.hasDirectoryPath { cursor.skipDescendants() }
                continue
            }
            guard let values = try? url.resourceValues(forKeys: keys) else {
                partial = true
                if url.hasDirectoryPath { cursor.skipDescendants() }
                continue
            }
            guard values.isSymbolicLink != true, values.isPackage != true, values.isAliasFile != true else {
                if values.isDirectory == true { cursor.skipDescendants() }
                continue
            }
            if values.isDirectory == true {
                var info = stat()
                if lstat(path, &info) != 0 {
                    if errno == EACCES || errno == EPERM { partial = true }
                    cursor.skipDescendants()
                } else if info.st_dev != directory.st_dev || info.st_flags & UInt32(SF_DATALESS) != 0 {
                    cursor.skipDescendants()
                }
                continue
            }
            guard values.isRegularFile == true, let info = eligibleInfo(url),
                  info.st_dev == directory.st_dev,
                  CleanFilter.isActionable(url, excludedFolders: exclusions) else { continue }
            let modified = Date(timeIntervalSince1970: Double(info.st_mtimespec.tv_sec)
                                + Double(info.st_mtimespec.tv_nsec) / 1_000_000_000)
            let added = values.addedToDirectoryDate ?? Date(timeIntervalSince1970: Double(info.st_birthtimespec.tv_sec))
            let file = FileItem(url: url, name: url.lastPathComponent, size: UInt64(clamping: info.st_size),
                                allocatedSize: UInt64(clamping: info.st_blocks) * 512, isDirectory: false,
                                contentType: values.contentType, modificationDate: modified,
                                inode: info.st_ino, deviceID: info.st_dev)
            entries.append(Entry(file: file, kind: Kind.classify(url, type: values.contentType),
                                 date: max(added, modified), changed: info.st_ctimespec))
        }
        try Task.checkCancellation()
        return Self(entries: entries, partial: partial)
    }
}
