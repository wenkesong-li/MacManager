import Darwin
import Foundation
import MacCleanKit

/// The sheet and the actual move run the same checks. Nothing is created
/// during inspection, even if the original directory has disappeared.
enum HistoryFileRestore {
    enum Status: Sendable {
        case available, occupied, missing, unverified, restored
    }

    // Older records may carry a single trailing directory marker, including
    // the Trash URL. Preserve all other components for strict path validation.
    static func path(_ raw: String) -> String {
        raw.count > 1 && raw.hasSuffix("/") ? String(raw.dropLast()) : raw
    }

    private static let flags = O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC

    static func check(_ item: CleanHistoryItem, move: Bool = false) -> Status {
        let source = path(item.trashPath)
        let target = path(item.originalPath)
        let root = CleanHistoryRecorder.trashRoot.path(percentEncoded: false)
        guard CleanHistoryRestore.isInsideTrash(source, trashRoot: root, uid: getuid()),
              CleanHistoryRestore.isRestorableDestination(target, trashRoot: root, uid: getuid()),
              let inode = item.trashFileID else { return .unverified }

        let from = source as NSString
        let sourceFD = open(physical(from.deletingLastPathComponent), flags)
        guard sourceFD >= 0 else { return .unverified }
        defer { close(sourceFD) }
        let name = from.lastPathComponent
        var info = stat()
        guard fstatat(sourceFD, name, &info, AT_SYMLINK_NOFOLLOW) == 0 else {
            return errno == ENOENT ? .missing : .unverified
        }
        func matches(_ current: stat) -> Bool {
            (current.st_mode & S_IFMT == S_IFREG || current.st_mode & S_IFMT == S_IFDIR)
                && UInt64(current.st_ino) == inode
                && (item.trashBirthSeconds == nil || item.trashBirthSeconds == current.st_birthtimespec.tv_sec)
                && (item.trashBirthNanoseconds == nil || item.trashBirthNanoseconds == current.st_birthtimespec.tv_nsec)
        }
        guard matches(info),
              (try? SafetyGuard().validatePath(URL(filePath: target, directoryHint: .notDirectory),
                                               excludedFolders: [])) != nil else { return .unverified }

        let to = target as NSString
        var directory = physical(to.deletingLastPathComponent)
        var missing: [String] = []
        var parentFD = open(directory, flags)
        // Find a real ancestor on this same volume. Never create a directory
        // in place of an offline drive, or follow a parent symlink.
        while parentFD < 0 {
            guard errno == ENOENT, directory != "/", directory != "/Volumes",
                  (directory as NSString).deletingLastPathComponent != "/Volumes" else { return .unverified }
            missing.append((directory as NSString).lastPathComponent)
            directory = (directory as NSString).deletingLastPathComponent
            parentFD = open(directory, flags)
        }
        defer { close(parentFD) }
        var parent = stat()
        guard fstat(parentFD, &parent) == 0, parent.st_dev == info.st_dev else { return .unverified }
        if !missing.isEmpty && !move { return .available }
        for component in missing.reversed() {
            guard mkdirat(parentFD, component, 0o700) == 0 || errno == EEXIST else { return .unverified }
            let child = openat(parentFD, component, flags)
            guard child >= 0 else { return .unverified }
            close(parentFD)
            parentFD = child
        }

        let leaf = to.lastPathComponent
        var current = stat()
        if fstatat(parentFD, leaf, &current, AT_SYMLINK_NOFOLLOW) == 0 { return .occupied }
        guard errno == ENOENT else { return .unverified }
        guard move else { return .available }
        // Recheck after creating parents. An exclusive rename also refuses a
        // new file or empty directory that appeared since the confirmation.
        guard fstatat(sourceFD, name, &current, AT_SYMLINK_NOFOLLOW) == 0, matches(current) else { return .unverified }
        guard renameatx_np(sourceFD, name, parentFD, leaf, UInt32(RENAME_EXCL)) == 0 else {
            return errno == EEXIST ? .occupied : .unverified
        }
        guard fstatat(parentFD, leaf, &current, AT_SYMLINK_NOFOLLOW) == 0, matches(current) else { return .unverified }
        return .restored
    }

    /// Allow macOS's own /var and /tmp aliases without allowing arbitrary links.
    private static func physical(_ path: String) -> String {
        for prefix in ["/var", "/tmp", "/etc"] where path == prefix || path.hasPrefix(prefix + "/") {
            return "/private" + path
        }
        return path
    }
}
