import Foundation

public struct CleanHistoryItem: Equatable, Codable, Sendable, Identifiable {
    public let id: UUID
    public let originalPath: String
    public let trashPath: String
    public let bytes: UInt64
    /// Inode of the item at `trashPath` right after it was trashed. macOS
    /// reuses a Trash name once the first item is gone, so without this an old
    /// session could "restore" a different, later-trashed file into the old
    /// location. Entries without it are never restored.
    public let trashFileID: UInt64?

    // Optional for older archives. Inodes may be recycled after emptying Trash.
    public let trashBirthSeconds: Int?
    public let trashBirthNanoseconds: Int?

    public init(id: UUID, originalPath: String, trashPath: String, bytes: UInt64, trashFileID: UInt64? = nil,
                trashBirthSeconds: Int? = nil, trashBirthNanoseconds: Int? = nil) {
        self.id = id
        self.originalPath = originalPath
        self.trashPath = trashPath
        self.bytes = bytes
        self.trashFileID = trashFileID
        self.trashBirthSeconds = trashBirthSeconds
        self.trashBirthNanoseconds = trashBirthNanoseconds
    }
}

public struct CleanHistorySession: Equatable, Codable, Sendable, Identifiable {
    public let id: UUID
    public let date: Date
    public let items: [CleanHistoryItem]
    /// Items the clean trashed beyond `CleanHistoryStore.maxItemsPerSession`.
    /// They are still in the Trash but Restore can't put them back, and the
    /// UI says so instead of offering a silently partial restore.
    public let omittedCount: Int?

    public init(id: UUID, date: Date, items: [CleanHistoryItem], omittedCount: Int? = nil) {
        self.id = id
        self.date = date
        self.items = items
        self.omittedCount = omittedCount
    }

    public var isPartial: Bool { (omittedCount ?? 0) > 0 }

    public var totalBytes: UInt64 {
        items.reduce(into: UInt64.zero) { $0.addFileBytes($1.bytes) }
    }
}

public enum CleanHistoryRestoreAction: Equatable, Sendable {
    case restore(fromTrash: String, to: String)
    case skippedEmptied(originalPath: String)
    case skippedReappeared(originalPath: String)
    /// The entry failed validation: the Trash path is not inside a Trash, a
    /// different file now holds that Trash name, or the destination is not a
    /// normal place to put a file back.
    case skippedUnsafe(originalPath: String)
}

public struct CleanHistoryRestoreSummary: Equatable, Sendable {
    public var restored = 0
    public var emptied = 0
    public var reappeared = 0
    /// Unsafe entries plus moves that failed at the filesystem level.
    public var failed = 0
    /// Items that were actually put back, so the caller can drop them.
    public var restoredItemIDs: Set<UUID> = []

    public init() {}
}

public enum CleanHistoryRestore {
    public static func plan(
        item: CleanHistoryItem,
        trashExists: Bool,
        originalExists: Bool,
        isSafe: Bool
    ) -> CleanHistoryRestoreAction {
        let target = item.originalPath
        switch (trashExists, isSafe, originalExists) {
        case (false, _, _): return .skippedEmptied(originalPath: target)
        case (_, false, _): return .skippedUnsafe(originalPath: target)
        case (_, _, true): return .skippedReappeared(originalPath: target)
        default: return .restore(fromTrash: item.trashPath, to: target)
        }
    }

    public static func isInsideTrash(_ path: String, trashRoot: String, uid: UInt32) -> Bool {
        classify(path, trash: trashRoot, owner: uid) == .trashed
    }

    public static func isRestorableDestination(_ path: String, trashRoot: String, uid: UInt32) -> Bool {
        classify(path, trash: trashRoot, owner: uid) == .destination
    }

    private enum Location { case trashed, destination, invalid }

    /// Interpret path components without resolving symlinks or querying the
    /// file system. The recorder separately verifies identity before moving.
    private static func classify(_ path: String, trash: String, owner: UInt32) -> Location {
        guard path.hasPrefix("/"), !path.utf8.contains(0), trash.hasPrefix("/") else { return .invalid }
        let parts = path.dropFirst().split(separator: "/", omittingEmptySubsequences: false)
        guard !parts.isEmpty, parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }) else {
            return .invalid
        }

        let homeTrash = trash.split(separator: "/")
        guard !homeTrash.isEmpty else { return .invalid }
        if parts.starts(with: homeTrash) {
            return parts.count > homeTrash.count ? .trashed : .invalid
        }
        if parts.count >= 3, parts[0] == "Volumes", parts[2] == ".Trashes" {
            guard parts.count >= 5, parts[3] == Substring(String(owner)) else { return .invalid }
            return .trashed
        }
        return .destination
    }
}

/// Existing archives are JSON arrays. Optional fields must remain optional
/// so a session saved before partial records or file IDs can still be read.
public enum CleanHistoryStore {
    public static let maxSessions = 20
    public static let maxItemsPerSession = 5_000
    public static let maxAge: TimeInterval = 30 * 86_400

    public static func adding(
        _ session: CleanHistorySession,
        to existing: [CleanHistorySession],
        now: Date = Date()
    ) -> [CleanHistorySession] {
        var recent = pruned(existing, now: now)
        if session.date >= now.addingTimeInterval(-maxAge) {
            // Several sessions may serialize to the same second. Insert
            // the newly recorded one ahead of older entries in that case.
            let index = recent.firstIndex { $0.date <= session.date } ?? recent.endIndex
            recent.insert(session, at: index)
            if recent.count > maxSessions { recent.removeLast() }
        }
        return recent
    }

    public static func pruned(_ sessions: [CleanHistorySession], now: Date = Date()) -> [CleanHistorySession] {
        let threshold = now.addingTimeInterval(-maxAge)
        let ordered = newestFirst(sessions)
        return Array(ordered.prefix(maxSessions).prefix(while: { $0.date >= threshold }))
    }

    public static func removing(
        itemIDs: Set<UUID>,
        from sessions: [CleanHistorySession],
        sessionID: UUID? = nil
    ) -> [CleanHistorySession] {
        sessions.compactMap { session in
            if let sessionID, sessionID != session.id { return session }
            guard !session.items.isEmpty else { return nil }
            guard session.items.contains(where: { itemIDs.contains($0.id) }) else { return session }
            let kept = session.items.filter { !itemIDs.contains($0.id) }
            guard !kept.isEmpty else { return nil }
            return CleanHistorySession(id: session.id, date: session.date, items: kept,
                                       omittedCount: session.omittedCount)
        }
    }

    public static func encode(_ sessions: [CleanHistorySession]) throws -> Data {
        let json = JSONEncoder()
        json.outputFormatting = .sortedKeys
        json.dateEncodingStrategy = .iso8601
        return try json.encode(sessions)
    }

    public static func decode(_ data: Data) throws -> [CleanHistorySession] {
        let json = JSONDecoder()
        json.dateDecodingStrategy = .iso8601
        return try newestFirst(json.decode([CleanHistorySession].self, from: data))
    }

    private static func newestFirst(_ input: [CleanHistorySession]) -> [CleanHistorySession] {
        for index in input.indices.dropFirst() where input[index].date > input[index - 1].date {
            return input.sorted { $0.date > $1.date }
        }
        return input
    }
}
