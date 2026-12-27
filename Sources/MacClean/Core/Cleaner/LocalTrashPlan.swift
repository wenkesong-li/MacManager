import Darwin
import Foundation
import MacCleanKit

/// The confirmation covers this exact tree, never a new listing of the Trash.
struct LocalTrashPlan: Sendable {
    private let root: Identity
    private let items: [Item]
    var count: Int { items.count }

    static func capture() throws -> LocalTrashPlan {
        let (fd, root) = try openRoot()
        var visited = 0
        let items = try readDirectory(taking: fd, device: root.device, depth: 0, visited: &visited)
        return LocalTrashPlan(root: root, items: items)
    }

    /// Only count complete top-level removals. A changed or locked item stays
    /// in the Trash and does not prevent cleaning unrelated confirmed items.
    func empty() throws -> Int {
        let (fd, current) = try Self.openRoot()
        defer { close(fd) }
        guard current == root else { throw Failure.changed }
        var removed = 0
        for item in items {
            try Task.checkCancellation()
            guard root.matches(in: AT_FDCWD, name: MCConstants.userTrash.path) else { throw Failure.changed }
            if try item.remove(from: fd) { removed += 1 }
        }
        return removed
    }

    private static let directoryFlags = O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC

    private static func openRoot() throws -> (Int32, Identity) {
        let url = MCConstants.userTrash
        // Exclusions cover ancestors too. Check both before confirmation and
        // again before the first unlink in case preferences have changed.
        try SafetyGuard().validatePath(url)
        var home = stat()
        guard stat(MCConstants.home.path, &home) == 0 else { throw Failure.unreadable }
        let fd = open(url.path, directoryFlags)
        guard fd >= 0 else { throw Failure.unreadable }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_uid == getuid(), info.st_dev == home.st_dev else {
            close(fd)
            throw Failure.changed
        }
        return (fd, Identity(info))
    }

    private struct Identity: Equatable, Sendable {
        let device: dev_t
        let inode: ino_t
        let type: mode_t
        let generation: UInt32
        let birthSeconds: Int
        let birthNanos: Int
        let modificationSeconds: Int
        let modificationNanos: Int
        let size: off_t

        init(_ info: stat) {
            device = info.st_dev
            inode = info.st_ino
            type = info.st_mode & S_IFMT
            generation = info.st_gen
            birthSeconds = info.st_birthtimespec.tv_sec
            birthNanos = info.st_birthtimespec.tv_nsec
            // Our own unlinks change directory times and sizes. For leaves,
            // also preserve files overwritten in place since confirmation.
            modificationSeconds = type == S_IFDIR ? 0 : info.st_mtimespec.tv_sec
            modificationNanos = type == S_IFDIR ? 0 : info.st_mtimespec.tv_nsec
            size = type == S_IFDIR ? 0 : info.st_size
        }

        func matches(in fd: Int32, name: String) -> Bool {
            var current = stat()
            return fstatat(fd, name, &current, AT_SYMLINK_NOFOLLOW) == 0 && Identity(current) == self
        }

        func openDirectory(in fd: Int32, name: String) throws -> Int32 {
            let child = openat(fd, name, directoryFlags)
            guard child >= 0 else { throw Failure.unreadable }
            var current = stat()
            guard fstat(child, &current) == 0, Identity(current) == self else {
                close(child)
                throw Failure.changed
            }
            return child
        }
    }

    private struct Item: Sendable {
        let name: String
        let identity: Identity
        let children: [Item]

        func remove(from fd: Int32) throws -> Bool {
            try Task.checkCancellation()
            let isDirectory = identity.type == S_IFDIR
            if isDirectory {
                guard let child = try? identity.openDirectory(in: fd, name: name) else { return false }
                defer { close(child) }
                var complete = true
                for item in children {
                    if try !item.remove(from: child) { complete = false }
                }
                guard complete else { return false }
            }
            // unlinkat removes a symlink itself. AT_REMOVEDIR refuses a
            // nonempty directory, including any children added after capture.
            guard identity.matches(in: fd, name: name) else { return false }
            return unlinkat(fd, name, isDirectory ? AT_REMOVEDIR : 0) == 0
        }
    }

    /// Takes ownership of fd even on failure. Retain one descriptor per
    /// directory level during enumeration, none while waiting for confirmation.
    private static func readDirectory(taking fd: Int32, device: dev_t, depth: Int,
                                      visited: inout Int) throws -> [Item] {
        guard let stream = fdopendir(fd) else {
            close(fd)
            throw Failure.unreadable
        }
        defer { closedir(stream) }
        guard depth <= 128 else { throw Failure.limit }
        var items: [Item] = []
        while true {
            try Task.checkCancellation()
            errno = 0
            guard let entry = readdir(stream) else {
                guard errno == 0 else { throw Failure.unreadable }
                return items
            }
            let length = Int(entry.pointee.d_namlen)
            let name = withUnsafeBytes(of: &entry.pointee.d_name) {
                String(bytes: $0.prefix(length), encoding: .utf8)
            }
            guard let name, !name.isEmpty, !name.contains("/"), !name.contains("\0") else {
                throw Failure.unreadable
            }
            if name == "." || name == ".." || (depth == 0 && LocalTrashReader.metadata.contains(name)) { continue }
            visited += 1
            guard visited <= MCConstants.maxTotalItemsPerCleanOperation else { throw Failure.limit }
            var info = stat()
            guard fstatat(dirfd(stream), name, &info, AT_SYMLINK_NOFOLLOW) == 0 else { throw Failure.unreadable }
            guard info.st_dev == device else { throw Failure.changed }
            let identity = Identity(info)
            var children: [Item] = []
            if identity.type == S_IFDIR {
                let child = try identity.openDirectory(in: dirfd(stream), name: name)
                children = try readDirectory(taking: child, device: device, depth: depth + 1, visited: &visited)
            }
            items.append(Item(name: name, identity: identity, children: children))
        }
    }

    private enum Failure: LocalizedError {
        case unreadable, changed, limit

        var errorDescription: String? {
            switch self {
            case .unreadable:
                L10n.tr("无法完整读取本机废纸篓，请检查完全磁盘访问权限后重试。",
                        "Cannot read all items in the local Trash. Check Full Disk Access and try again.")
            case .changed:
                L10n.tr("废纸篓位置或内容已变动，请在访达中检查后重试。",
                        "The Trash location or contents changed. Review them in Finder and try again.")
            case .limit:
                L10n.tr("废纸篓项目过多或文件夹嵌套过深，请分批清理。",
                        "The Trash contains too many items or deeply nested folders. Clean in smaller batches.")
            }
        }
    }
}
