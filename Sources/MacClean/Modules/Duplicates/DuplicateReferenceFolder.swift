import Darwin
import Foundation
import MacCleanKit

/// A local comparison source. Its identity is captured once per scan. A
/// missing or replaced folder must never fall back to unrestricted cleanup.
struct DuplicateReferenceFolder: Sendable {
    static var title: String { L10n.tr("参考文件夹", "Reference folder") }
    static var guidance: String {
        L10n.tr("仅列出与参考文件夹内容相同的外部副本。参考文件夹及其子文件夹只读。",
                "Only matching copies outside the reference folder are listed. The reference folder and its subfolders are read-only.")
    }

    enum Problem: LocalizedError {
        case unavailable, coversScope

        var errorDescription: String? {
            switch self {
            case .unavailable:
                L10n.tr("请选择可读取、未被排除的本地参考文件夹。",
                        "Choose a readable local reference folder that is not excluded.")
            case .coversScope:
                L10n.tr("参考文件夹不能包含整个扫描范围。",
                        "The reference folder cannot cover the entire scan scope.")
            }
        }
    }

    let root: URL
    private let path: String
    private let device: dev_t
    private let inode: ino_t

    // A file importer may append directory separators. Passing "link/" to
    // lstat follows the link, unlike "link", and can hide a replaced root.
    private static func directoryPath(_ url: URL) -> String {
        var value = url.path(percentEncoded: false)
        while value.hasSuffix("/") && value != "/" { value.removeLast() }
        return value
    }

    init(_ selected: URL, scope: URL, excluded: [String]) throws {
        guard selected.isFileURL, selected.host == nil || selected.host == "" || selected.host == "localhost"
        else { throw Problem.unavailable }
        let original = Self.directoryPath(selected)
        let root = selected.standardizedFileURL.resolvingSymlinksInPath()
        let path = Self.directoryPath(root)
        var info = stat()
        guard !excluded.contains(where: { PathExclusion.isInside(original, root: $0)
            || PathExclusion.isInside(path.lowercased(), root: $0.lowercased()) }),
              lstat(original, &info) == 0, info.st_mode & S_IFMT == S_IFDIR,
              info.st_flags & UInt32(SF_DATALESS) == 0,
              let values = try? root.resourceValues(forKeys: [.volumeIsLocalKey, .isPackageKey]),
              values.volumeIsLocal == true, values.isPackage == false,
              access(path, R_OK | X_OK) == 0 else { throw Problem.unavailable }
        let scopePath = Self.directoryPath(scope.resolvingSymlinksInPath())
        guard !PathExclusion.isInside(scopePath.lowercased(), root: path.lowercased()) else {
            throw Problem.coversScope
        }
        // An access() check alone can succeed when macOS denies enumeration.
        let fd = open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { throw Problem.unavailable }
        defer { close(fd) }
        var opened = stat()
        guard fstat(fd, &opened) == 0, opened.st_dev == info.st_dev, opened.st_ino == info.st_ino
        else { throw Problem.unavailable }
        self.root = root
        self.path = path
        device = info.st_dev
        inode = info.st_ino
    }

    func isCurrent(excluded: [String]) -> Bool {
        var info = stat()
        return !excluded.contains { PathExclusion.isInside(path.lowercased(), root: $0.lowercased()) }
            && lstat(path, &info) == 0 && info.st_mode & S_IFMT == S_IFDIR
            && info.st_dev == device && info.st_ino == inode && access(path, R_OK | X_OK) == 0
    }

    func contains(_ file: URL) -> Bool {
        PathExclusion.isInside(file.path(percentEncoded: false).lowercased(), root: path.lowercased())
    }

    /// This walk accepts read-only files and directories (unlike Downloads),
    /// skips packages, links and cloud placeholders and reports partial access.
    func inventory(excluded: [String], matchingSizes: Set<UInt64>) throws -> (files: [FileItem], partial: Bool) {
        try Task.checkCancellation()
        guard !matchingSizes.isEmpty else { return ([], false) }
        let keys = Set(TargetedScanner.defaultResourceKeys + [.isRegularFileKey, .isAliasFileKey])
        var partial = false
        var deniedRoot = false
        guard let cursor = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: Array(keys),
            options: [.skipsHiddenFiles, .skipsPackageDescendants],
            errorHandler: { url, _ in
                if url.standardizedFileURL.path == root.path { deniedRoot = true }
                partial = true
                return !deniedRoot
            }
        ) else { throw Problem.unavailable }
        let exclusions = excluded.map { $0.lowercased() }
        var files: [FileItem] = []
        while let url = cursor.nextObject() as? URL {
            try Task.checkCancellation()
            let filePath = url.path(percentEncoded: false)
            if exclusions.contains(where: { PathExclusion.isInside(filePath.lowercased(), root: $0) }) {
                if url.hasDirectoryPath { cursor.skipDescendants() }
                continue
            }
            var info = stat()
            guard lstat(filePath, &info) == 0, let values = try? url.resourceValues(forKeys: keys) else {
                partial = true
                if url.hasDirectoryPath { cursor.skipDescendants() }
                continue
            }
            guard info.st_dev == device, info.st_flags & UInt32(SF_DATALESS) == 0,
                  values.isSymbolicLink == false, values.isAliasFile != true, values.isPackage != true else {
                if info.st_mode & S_IFMT == S_IFDIR { cursor.skipDescendants() }
                continue
            }
            guard values.isRegularFile == true, matchingSizes.contains(UInt64(clamping: info.st_size)) else { continue }
            guard access(filePath, R_OK) == 0 else { partial = true; continue }
            files.append(TargetedScanner.makeItem(url, values))
        }
        try Task.checkCancellation()
        guard !deniedRoot, isCurrent(excluded: excluded) else { throw Problem.unavailable }
        return (files, partial)
    }
}
