import Foundation
import GRDB
import MacCleanKit
import os

public final class AppDatabase: Sendable {
    public static let shared = AppDatabase()

    /// Publish a connection only after the schema is usable. A failed open or
    /// migration leaves the next operation free to retry the same file.
    private enum Connection {
        case pending(DatabasePool?)
        case ready(DatabasePool)
    }
    private let connection: OSAllocatedUnfairLock<Connection>

    private init() {
        connection = OSAllocatedUnfairLock(initialState: .pending(nil))
    }

    init(dbPool: DatabasePool) {
        connection = OSAllocatedUnfairLock(initialState: .pending(dbPool))
    }

    private static func openCache() throws -> DatabasePool {
        let folder = MCConstants.userAppSupport.appending(path: "MacManager", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: "cache.sqlite", directoryHint: .notDirectory)
        return try DatabasePool(path: file.path(percentEncoded: false))
    }

    private func pool() throws -> DatabasePool {
        try connection.withLock { current in
            switch current {
            case .ready(let pool):
                return pool
            case .pending(let injected):
                let pool = try injected ?? Self.openCache()
                try Self.installSchema(in: pool)
                current = .ready(pool)
                return pool
            }
        }
    }

    func migrate() throws { _ = try pool() }

    // Keep the original migration identifier and column defaults intact for
    // users who already have a v1 database.
    private static func installSchema(in dbPool: DatabasePool) throws {
        var migrator = DatabaseMigrator()

        migrator.registerMigration("v1_create_tables") { db in
            try db.create(table: "scans") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("rootPath", .text).notNull()
                t.column("moduleID", .text).notNull()
                t.column("startedAt", .datetime).notNull()
                t.column("completedAt", .datetime)
                t.column("totalSize", .integer).defaults(to: 0)
                t.column("fileCount", .integer).defaults(to: 0)
                t.column("fsEventID", .integer).defaults(to: 0)
            }

            try db.create(table: "cachedFiles") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("scanID", .integer).notNull()
                    .references("scans", onDelete: .cascade)
                t.column("path", .text).notNull()
                t.column("name", .text).notNull()
                t.column("parentPath", .text).notNull()
                t.column("size", .integer).notNull()
                t.column("allocatedSize", .integer).notNull()
                t.column("modificationDate", .datetime)
                t.column("isDirectory", .boolean).notNull()
                t.column("contentType", .text)
                t.column("category", .text)
                t.column("partialHash", .text)
                t.column("fullHash", .text)
                t.column("inode", .integer).defaults(to: 0)
                t.column("deviceID", .integer).defaults(to: 0)
            }

            try db.create(index: "idx_cachedFiles_path", on: "cachedFiles", columns: ["path"])
            try db.create(index: "idx_cachedFiles_parentPath", on: "cachedFiles", columns: ["parentPath"])
            try db.create(index: "idx_cachedFiles_size", on: "cachedFiles", columns: ["size"])
            try db.create(index: "idx_cachedFiles_scanID", on: "cachedFiles", columns: ["scanID"])

            try db.create(table: "installedApps") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("bundleIdentifier", .text).notNull().unique()
                t.column("name", .text).notNull()
                t.column("path", .text).notNull()
                t.column("version", .text)
                t.column("size", .integer).defaults(to: 0)
                t.column("lastOpened", .datetime)
                t.column("isAppleApp", .boolean).defaults(to: false)
                t.column("lastScanned", .datetime)
            }

            try db.create(index: "idx_installedApps_bundleID", on: "installedApps", columns: ["bundleIdentifier"])
        }

        try migrator.migrate(dbPool)
    }

    public func createScan(rootPath: String, moduleID: String) throws -> Int64 {
        try pool().write { database in
            try database.execute(
                sql: "INSERT INTO scans(rootPath, moduleID, startedAt) VALUES (?, ?, ?)",
                arguments: [rootPath, moduleID, Date()]
            )
            return database.lastInsertedRowID
        }
    }

    public func completeScan(id: Int64, totalSize: UInt64, fileCount: Int, fsEventID: UInt64) throws {
        let size = try Self.checkedSize(totalSize)
        try pool().write { database in
            try database.execute(
                sql: """
                    UPDATE scans SET totalSize = ?, fileCount = ?, fsEventID = ?, completedAt = ?
                    WHERE id = ?
                    """,
                arguments: [size, fileCount, Int64(bitPattern: fsEventID), Date(), id]
            )
        }
    }

    public func lastScan(moduleID: String) throws -> (id: Int64, fsEventID: UInt64)? {
        try pool().read { database in
            let sql = """
                SELECT id, COALESCE(fsEventID, 0) AS event
                FROM scans WHERE moduleID = ? AND completedAt IS NOT NULL
                ORDER BY completedAt DESC, id DESC LIMIT 1
                """
            guard let row = try Row.fetchOne(database, sql: sql, arguments: [moduleID]) else { return nil }
            let id = try row.decode(Int64.self, forColumn: "id")
            return (id, UInt64(bitPattern: try row.decode(Int64.self, forColumn: "event")))
        }
    }

    public func clearOldScans(keepLast: Int = 3) throws {
        guard keepLast >= 0 else { return }
        try pool().write { database in
            try database.execute(
                sql: """
                    DELETE FROM scans WHERE id IN (
                        SELECT id FROM scans ORDER BY startedAt DESC, id DESC LIMIT -1 OFFSET ?
                    )
                    """,
                arguments: [keepLast]
            )
        }
    }

    private enum CacheError: Error { case sizeOutOfRange }

    private static func checkedSize(_ bytes: UInt64) throws -> Int64 {
        guard let exact = Int64(exactly: bytes) else { throw CacheError.sizeOutOfRange }
        return exact
    }

    public func cacheFiles(_ files: [CachedFileRecord], scanID: Int64) throws {
        guard !files.isEmpty else { return }
        try pool().write { database in
            let insert = try database.makeStatement(sql: """
                INSERT INTO cachedFiles (
                    scanID, path, name, parentPath, size, allocatedSize, modificationDate, isDirectory,
                    contentType, category, partialHash, fullHash, inode, deviceID
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """)
            for file in files {
                try insert.execute(arguments: [
                    scanID, file.path, file.name, file.parentPath,
                    Self.checkedSize(file.size), Self.checkedSize(file.allocatedSize),
                    file.modificationDate, file.isDirectory, file.contentType, file.category,
                    file.partialHash, file.fullHash, Int64(bitPattern: file.inode), file.deviceID
                ])
            }
        }
    }

    public func getCachedFiles(scanID: Int64) throws -> [CachedFileRecord] {
        try files(for: scanID, category: nil)
    }

    public func getCachedFilesByCategory(scanID: Int64, category: String) throws -> [CachedFileRecord] {
        try files(for: scanID, category: category)
    }

    private func files(for scanID: Int64, category: String?) throws -> [CachedFileRecord] {
        try pool().read { database in
            var query = "SELECT * FROM cachedFiles WHERE scanID = ?"
            var arguments: StatementArguments = [scanID]
            if let category {
                query += " AND category = ? ORDER BY size DESC, id"
                arguments += [category]
            } else {
                query += " ORDER BY id"
            }
            let cursor = try Row.fetchCursor(database, sql: query, arguments: arguments)
            var records: [CachedFileRecord] = []
            while let row = try cursor.next() {
                records.append(try CachedFileRecord(row: row))
            }
            return records
        }
    }

    public func invalidatePaths(_ paths: [String], scanID: Int64) throws {
        var roots = Set<String>()
        for var path in paths where !path.isEmpty {
            while path != "/" && path.hasSuffix("/") { path.removeLast() }
            roots.insert(path)
        }
        guard !roots.isEmpty else { return }
        try pool().write { database in
            // Compare an exact path or a literal directory prefix. A user's
            // '%' and '_' characters must never behave as SQL wildcards.
            let remove = try database.makeStatement(sql: """
                DELETE FROM cachedFiles WHERE scanID = ? AND (path = ? OR instr(path, ?) = 1)
                """)
            for root in roots {
                let prefix = root == "/" ? root : root + "/"
                try remove.execute(arguments: [scanID, root, prefix])
            }
        }
    }

    public func cacheApp(_ app: AppInfo) throws {
        let bytes = try Self.checkedSize(app.size)
        try pool().write { database in
            try database.execute(
                sql: """
                    INSERT INTO installedApps (
                        bundleIdentifier, name, path, version, size, lastOpened, isAppleApp, lastScanned
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                    ON CONFLICT(bundleIdentifier) DO UPDATE SET
                        name = excluded.name, path = excluded.path, version = excluded.version,
                        size = excluded.size, lastOpened = excluded.lastOpened,
                        isAppleApp = excluded.isAppleApp, lastScanned = excluded.lastScanned
                    """,
                arguments: [
                    app.bundleIdentifier, app.name, app.path.path(percentEncoded: false),
                    app.version, bytes, app.lastOpened, app.isAppleApp, Date()
                ]
            )
        }
    }
}

public struct CachedFileRecord: Sendable {
    public let path: String
    public let name: String
    public let parentPath: String
    public let size: UInt64
    public let allocatedSize: UInt64
    public let modificationDate: Date?
    public let isDirectory: Bool
    public let contentType: String?
    public let category: String?
    public let partialHash: String?
    public let fullHash: String?
    public let inode: UInt64
    public let deviceID: Int32

    public init(
        path: String, name: String, parentPath: String,
        size: UInt64, allocatedSize: UInt64,
        modificationDate: Date? = nil, isDirectory: Bool = false,
        contentType: String? = nil, category: String? = nil,
        partialHash: String? = nil, fullHash: String? = nil,
        inode: UInt64 = 0, deviceID: Int32 = 0
    ) {
        self.path = path
        self.name = name
        self.parentPath = parentPath
        self.size = size
        self.allocatedSize = allocatedSize
        self.modificationDate = modificationDate
        self.isDirectory = isDirectory
        self.contentType = contentType
        self.category = category
        self.partialHash = partialHash
        self.fullHash = fullHash
        self.inode = inode
        self.deviceID = deviceID
    }

    init(row: Row) throws {
        path = try row.decode(forColumn: "path")
        name = try row.decode(forColumn: "name")
        parentPath = try row.decode(forColumn: "parentPath")
        size = try row.decode(forColumn: "size")
        allocatedSize = try row.decode(forColumn: "allocatedSize")
        modificationDate = try row.decode(forColumn: "modificationDate")
        isDirectory = try row.decode(forColumn: "isDirectory")
        contentType = try row.decode(forColumn: "contentType")
        category = try row.decode(forColumn: "category")
        partialHash = try row.decode(forColumn: "partialHash")
        fullHash = try row.decode(forColumn: "fullHash")
        inode = UInt64(bitPattern: try row.decode(Int64?.self, forColumn: "inode") ?? 0)
        deviceID = try row.decode(Int32?.self, forColumn: "deviceID") ?? 0
    }

    public func toFileItem() -> FileItem {
        FileItem(url: URL(filePath: path), name: name, size: size, allocatedSize: allocatedSize,
                 isDirectory: isDirectory, modificationDate: modificationDate, inode: inode, deviceID: deviceID)
    }
}
