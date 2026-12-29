import AppKit
import Foundation
import GRDB
import MacCleanKit

enum AppPermissionsListing: Equatable, Sendable {
    case loaded
    case needsFullDiskAccess
    case unavailable
}

struct AppPermissionsSnapshot: Equatable, Sendable {
    var grants: [AppPermissionGrant]
    var listing: AppPermissionsListing
}

struct AppPermissionsClient: Sendable {
    var userDatabaseURL: URL
    var systemDatabaseURL: URL
    var readRows: @Sendable (URL) throws -> [TCCAccessRow]
    var openURL: @Sendable (URL) -> Void

    static func live() -> AppPermissionsClient {
        let location = "Library/Application Support/com.apple.TCC/TCC.db"
        return Self(
            userDatabaseURL: URL.homeDirectory.appending(path: location),
            systemDatabaseURL: URL(filePath: "/" + location),
            readRows: PermissionReader.grantedRows,
            openURL: { NSWorkspace.shared.open($0) }
        )
    }

    func load() async -> AppPermissionsSnapshot {
        // Run the two read-only queries independently. Merge in user-first
        // order because duplicate grant identifiers retain their first row.
        async let user = read(userDatabaseURL)
        async let system = read(systemDatabaseURL)
        let readings = await [user, system]
        var rows: [TCCAccessRow] = []
        var listing = AppPermissionsListing.unavailable
        for reading in readings {
            switch reading {
            case .success(let grants):
                rows.append(contentsOf: grants)
                listing = .loaded
            case .failure(let error):
                if listing != .loaded && PermissionReader.denied(error) {
                    listing = .needsFullDiskAccess
                }
            }
        }
        return AppPermissionsSnapshot(grants: TCCAccessParser.grants(from: rows), listing: listing)
    }

    private func read(_ url: URL) async -> Result<[TCCAccessRow], Error> {
        Result {
            try Task.checkCancellation()
            return try readRows(url)
        }
    }

    func openSettings(for permission: PrivacyPermission) {
        openURL(AppPermissionsSettings.url(for: permission))
    }

    func openFullDiskAccessSettings() {
        openSettings(for: .fullDiskAccess)
    }
}

private enum PermissionReader {
    private static let services = PrivacyPermission.allCases.flatMap { $0.tccServiceIDs }.sorted()

    static func grantedRows(at url: URL) throws -> [TCCAccessRow] {
        var configuration = Configuration()
        configuration.readonly = true
        let queue: DatabaseQueue
        do {
            queue = try DatabaseQueue(path: url.path(percentEncoded: false), configuration: configuration)
        } catch let error as DatabaseError where error.resultCode == .SQLITE_CANTOPEN {
            // SQLite also reports CANTOPEN for a missing database. That
            // condition alone should not send users to privacy settings.
            if access(url.path(percentEncoded: false), F_OK) != 0 && errno == ENOENT {
                throw CocoaError(.fileNoSuchFile)
            }
            throw error
        }
        return try queue.read { db in
            try Task.checkCancellation()
            let columns = try db.columns(in: "access")
            let target = columns.contains { $0.name == "indirect_object_identifier" }
                ? "indirect_object_identifier" : "NULL"
            let parameters = Array(repeating: "?", count: services.count).joined(separator: ", ")
            let query = """
                SELECT service, client, client_type, auth_value, \(target) AS destination
                FROM access WHERE auth_value IN (2, 3) AND service IN (\(parameters))
                """
            let cursor = try Row.fetchCursor(db, sql: query, arguments: StatementArguments(services))
            var rows: [TCCAccessRow] = []
            while let row = try cursor.next() {
                try Task.checkCancellation()
                guard let client = try row.decode(String?.self, forColumn: "client") else { continue }
                let grant = try TCCAccessRow(
                    service: row.decode(forColumn: "service"),
                    client: client,
                    clientType: row.decode(Int?.self, forColumn: "client_type") ?? 0,
                    authValue: row.decode(forColumn: "auth_value"),
                    indirectObjectIdentifier: row.decode(forColumn: "destination")
                )
                rows.append(grant)
            }
            return rows
        }
    }

    static func denied(_ error: Error) -> Bool {
        if let sqlite = error as? DatabaseError {
            switch sqlite.resultCode {
            case .SQLITE_AUTH, .SQLITE_PERM, .SQLITE_CANTOPEN: return true
            default:
                let reason = sqlite.message?.lowercased() ?? ""
                return reason.contains("permission denied") || reason.contains("authorization denied")
            }
        }
        let failure = error as NSError
        if failure.domain == NSPOSIXErrorDomain {
            return failure.code == Int(EACCES) || failure.code == Int(EPERM)
        }
        return failure.domain == NSCocoaErrorDomain && failure.code == NSFileReadNoPermissionError
    }
}
