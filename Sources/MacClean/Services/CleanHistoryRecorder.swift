import Foundation
import MacCleanKit

/// Persists whole-clean sessions so the user can Restore in one click.
public enum CleanHistoryRecorder {
    /// Override in tests. Under XCTest it defaults to a temp file so the
    /// suite's real trash cleans never land in the developer's own history.
    nonisolated(unsafe) public static var fileURL: URL = NSClassFromString("XCTestCase") != nil
        ? FileManager.default.temporaryDirectory
            .appending(path: "macmanager-test-clean-history-\(ProcessInfo.processInfo.processIdentifier).json")
        : MCConstants.cleanHistoryFile
    /// Override in tests; the user's Trash in production.
    nonisolated(unsafe) public static var trashRoot: URL = MCConstants.userTrash

    /// Serializes load-modify-save so two cleans finishing together can't
    /// drop each other's session.
    private static let lock = NSLock()

    public static func load() -> [CleanHistorySession] {
        lock.withLock { unlockedLoad() }
    }

    private static func unlockedLoad(now: Date = Date()) -> [CleanHistorySession] {
        guard let data = try? Data(contentsOf: fileURL),
              let sessions = try? CleanHistoryStore.decode(data)
        else { return [] }
        return CleanHistoryStore.pruned(sessions, now: now)
    }

    public static func record(
        trashedItems: [CleaningEngine.TrashedItem],
        now: Date = Date()
    ) {
        guard !trashedItems.isEmpty else { return }
        let kept = trashedItems.prefix(CleanHistoryStore.maxItemsPerSession)
        let omitted = trashedItems.count - kept.count
        let session = CleanHistorySession(
            id: UUID(),
            date: now,
            items: kept.map {
                let trashPath = HistoryFileRestore.path($0.trashURL.path(percentEncoded: false))
                var info = stat()
                let known = lstat(trashPath, &info) == 0
                return CleanHistoryItem(
                    id: UUID(),
                    originalPath: HistoryFileRestore.path($0.originalURL.path(percentEncoded: false)),
                    trashPath: trashPath,
                    bytes: $0.bytes,
                    trashFileID: known ? UInt64(info.st_ino) : nil,
                    trashBirthSeconds: known ? info.st_birthtimespec.tv_sec : nil,
                    trashBirthNanoseconds: known ? info.st_birthtimespec.tv_nsec : nil
                )
            },
            omittedCount: omitted > 0 ? omitted : nil
        )
        lock.withLock {
            unlockedSave(CleanHistoryStore.adding(session, to: unlockedLoad(now: now), now: now))
        }
    }

    public static func save(_ sessions: [CleanHistorySession]) {
        lock.withLock { unlockedSave(sessions) }
    }

    /// Forgets every session. Files already in the Trash are not touched.
    public static func clear() {
        lock.withLock { try? FileManager.default.removeItem(at: fileURL) }
    }

    /// Writes owner-only (0600, the file lists cleaned paths) and atomically:
    /// the data goes to a temp file created with those permissions, which is
    /// then renamed over the old history.
    private static func unlockedSave(_ sessions: [CleanHistorySession]) {
        let url = fileURL
        let dir = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        guard let data = try? CleanHistoryStore.encode(sessions) else { return }
        let tmp = dir.appending(path: ".\(url.lastPathComponent).\(UUID().uuidString).tmp")
            .path(percentEncoded: false)
        let fd = open(tmp, O_WRONLY | O_CREAT | O_EXCL, 0o600)
        guard fd >= 0 else { return }
        let written = data.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
        close(fd)
        if written != data.count || rename(tmp, url.path(percentEncoded: false)) != 0 {
            unlink(tmp)
        }
    }

    /// The session can be a subset chosen in the details sheet. Don't accept a
    /// stale sheet after a history clear, or any entry that changed on disk.
    @discardableResult
    public static func restore(_ session: CleanHistorySession) -> CleanHistoryRestoreSummary {
        let current = load().first { $0.id == session.id }
        let saved = Dictionary(grouping: current?.items ?? [], by: \.id)
        var summary = CleanHistoryRestoreSummary()
        for item in session.items {
            guard saved[item.id] == [item] else {
                summary.failed += 1
                continue
            }
            switch HistoryFileRestore.check(item, move: true) {
            case .missing: summary.emptied += 1
            case .occupied: summary.reappeared += 1
            case .unverified, .available: summary.failed += 1
            case .restored:
                summary.restored += 1
                summary.restoredItemIDs.insert(item.id)
            }
        }

        if !summary.restoredItemIDs.isEmpty {
            lock.withLock {
                unlockedSave(CleanHistoryStore.removing(
                    itemIDs: summary.restoredItemIDs, from: unlockedLoad(), sessionID: session.id
                ))
            }
        }
        return summary
    }

    /// Inode of the item at `path` without following a final symlink, or nil
    /// when nothing is there.
    static func fileID(atPath path: String) -> UInt64? {
        var info = stat()
        guard lstat(path, &info) == 0 else { return nil }
        return UInt64(info.st_ino)
    }
}
