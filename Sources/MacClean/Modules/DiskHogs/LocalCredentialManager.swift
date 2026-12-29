import Darwin
import Foundation
import MacCleanKit

/// Only explicit local-server configuration files. SQL accounts belong to
/// the database, so never interpret a client section in my.cnf as a password.
@MainActor
enum LocalCredentialManager {
    static let mysqlGuide = URL(string: "https://dev.mysql.com/doc/refman/8.4/en/set-password.html")!

    static func supports(_ item: DeveloperRuntime) -> Bool {
        guard item.isService, item.root.isFileURL, let binary = item.executable, binary.isFileURL else { return false }
        let command: String
        switch item.name {
        case "Redis": command = "redis-server"
        case "MinIO": command = "minio"
        default: return false
        }
        return binary.path == item.root.appending(path: "bin/" + command).path &&
            ["Documents/development tools", "Developer/Tools"].contains { parent in
                item.root.path == MCConstants.home.appending(path: parent).appending(path: item.name.lowercased()).path
            }
    }

    /// Never expose the configuration, account name or password to the view.
    static func inspect(_ item: DeveloperRuntime) async throws -> Bool {
        guard supports(item) else { throw CredentialDocument.Problem.unsupported }
        return try await LocalDeveloperServices.shared.inspectCredentialConfiguration(for: item) { original in
            try CredentialDocument(original, minio: item.name == "MinIO").hasPassword
        }
    }

    @discardableResult
    static func change(_ item: DeveloperRuntime, current: String, newPassword: String) async throws -> String {
        guard supports(item) else { throw CredentialDocument.Problem.unsupported }
        // The service manager checks the executable, ownership, running state
        // and file identity. Re-parse its validated snapshot instead of trusting
        // what the UI saw when it first opened the sheet.
        return try await LocalDeveloperServices.shared.updateCredentialConfiguration(for: item) { original in
            try CredentialDocument(original, minio: item.name == "MinIO")
                .replacing(current: current, password: newPassword)
        }
    }
}

private struct CredentialDocument {
    enum Problem: LocalizedError {
        case unsupported, complexRedis, complexMinio, incorrect, unchanged, invalid

        var errorDescription: String? {
            switch self {
            case .unsupported:
                L10n.tr("仅支持 Mac Manager 托管的本机 Redis 或 MinIO。", "Only local Redis and MinIO installations managed by Mac Manager are supported.")
            case .complexRedis:
                L10n.tr("不能安全修改此 Redis 配置。仅支持单机、单一 requirepass 设置，不支持 ACL、include、集群、复制或复杂转义。",
                        "Only a standalone Redis configuration with a single requirepass is supported. ACLs, includes, clusters, replication and complex escapes require manual configuration.")
            case .complexMinio:
                L10n.tr("请检查 MinIO 的本机配置。只支持单一的根账号、密码及本机地址，不能有额外变量、重复项或复杂转义。",
                        "Check the local MinIO configuration. Only a single root account, password and local addresses are supported. Extra variables, duplicate keys and complex escapes are unsupported.")
            case .incorrect:
                L10n.tr("当前密码不匹配，或配置已变化。请重新检查。", "The current password does not match or the configuration changed. Please check it again.")
            case .unchanged:
                L10n.tr("新密码与当前密码相同。", "The new password is the same as the current password.")
            case .invalid:
                L10n.tr("新密码应为 8–256 个 UTF-8 字节，不能含空白、控制符、引号、反斜杠、#、$ 或反引号。",
                        "Use 8–256 UTF-8 bytes without whitespace, control characters, quotes, backslashes, #, $ or backticks.")
            }
        }
    }

    private let minio: Bool
    private let lines: [String]
    private let separator: String
    private let index: Int?
    private let previous: String
    var hasPassword: Bool { !previous.isEmpty }

    init(_ text: String, minio: Bool) throws {
        let failure: Problem = minio ? .complexMinio : .complexRedis
        let crlf = text.utf8.contains(13)
        let normalized = crlf ? text.replacingOccurrences(of: "\r\n", with: "\n", options: .literal) : text
        guard !normalized.utf8.contains(13),
              !crlf || normalized.replacingOccurrences(of: "\n", with: "\r\n", options: .literal).utf8.elementsEqual(text.utf8),
              normalized.utf8.allSatisfy({ $0 == 9 || $0 == 10 || ($0 >= 32 && $0 != 127) }) else { throw failure }
        let rows = normalized.components(separatedBy: "\n")
        let result = try minio ? Self.minioEntry(rows) : Self.redisEntry(rows)
        self.minio = minio
        lines = rows
        separator = crlf ? "\r\n" : "\n"
        index = result.0
        previous = result.1
    }

    func replacing(current: String, password: String) throws -> String {
        guard Self.equal(previous, current) else { throw Problem.incorrect }
        guard (8...256).contains(password.utf8.count), Self.simple(password) else { throw Problem.invalid }
        guard !Self.equal(previous, password) else { throw Problem.unchanged }
        var updated = lines
        let directive = minio ? "MINIO_ROOT_PASSWORD=" + password : "requirepass \"" + password + "\""
        if let index {
            updated[index] = directive
        } else {
            // MinIO always requires an existing root account and password.
            guard !minio else { throw Problem.complexMinio }
            updated.insert(directive, at: updated.last == "" ? updated.count - 1 : updated.count)
        }
        return updated.joined(separator: separator)
    }

    private static let horizontalSpace = CharacterSet(charactersIn: " \t")

    private static func redisEntry(_ lines: [String]) throws -> (Int?, String) {
        let incompatible: Set<String> = [
            "include", "aclfile", "user", "loadmodule", "sentinel", "replicaof",
            "slaveof", "masteruser", "masterauth", "rename-command"
        ]
        var position: Int?
        var previous = ""
        for (i, raw) in lines.enumerated() {
            let line = raw.trimmingCharacters(in: horizontalSpace)
            guard !line.isEmpty, !line.hasPrefix("#") else { continue }
            guard let split = line.firstIndex(where: { $0 == " " || $0 == "\t" }) else { throw Problem.complexRedis }
            let key = line[..<split].lowercased()
            guard let first = key.utf8.first, (97...122).contains(first),
                  key.utf8.allSatisfy({ (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 95 }),
                  !incompatible.contains(key) else { throw Problem.complexRedis }
            let value = line[split...].trimmingCharacters(in: horizontalSpace)
            if key == "cluster-enabled", value.lowercased() != "no" { throw Problem.complexRedis }
            if key == "requirepass" {
                guard position == nil, !value.isEmpty else { throw Problem.complexRedis }
                previous = try unquoted(value, minio: false)
                position = i
            }
        }
        return (position, previous)
    }

    private static func minioEntry(_ lines: [String]) throws -> (Int?, String) {
        let allowed: Set<String> = ["MINIO_ROOT_USER", "MINIO_ROOT_PASSWORD", "MINIO_ADDRESS",
                                    "MINIO_CONSOLE_ADDRESS", "MINIO_BROWSER_REDIRECT_URL"]
        var keys = Set<String>()
        var position: Int?
        var password = ""
        for (i, raw) in lines.enumerated() {
            let line = raw.trimmingCharacters(in: horizontalSpace)
            guard !line.isEmpty, !line.hasPrefix("#") else { continue }
            guard line == raw, let split = line.firstIndex(of: "=") else { throw Problem.complexMinio }
            let key = String(line[..<split])
            guard allowed.contains(key), keys.insert(key).inserted else { throw Problem.complexMinio }
            let value = try unquoted(String(line[line.index(after: split)...]), minio: true)
            guard simple(value) else { throw Problem.complexMinio }
            switch key {
            case "MINIO_ROOT_USER":
                guard value.utf8.count >= 3 else { throw Problem.complexMinio }
            case "MINIO_ROOT_PASSWORD":
                guard value.utf8.count >= 8 else { throw Problem.complexMinio }
                password = value
                position = i
            default: break // The service manager also validates the exact loopback endpoints.
            }
        }
        guard keys.contains("MINIO_ROOT_USER"), let position else { throw Problem.complexMinio }
        return (position, password)
    }

    private static func unquoted(_ value: String, minio: Bool) throws -> String {
        let failure: Problem = minio ? .complexMinio : .complexRedis
        if let quote = value.first, quote == "\"" || quote == "'" {
            guard value.count >= 2, value.last == quote else { throw failure }
            let contents = String(value.dropFirst().dropLast())
            guard !contents.contains(quote), !contents.contains("\\") else { throw failure }
            return contents
        }
        guard !value.contains(where: { $0.isWhitespace || $0 == "'" || $0 == "\"" || $0 == "\\" }) else { throw failure }
        return value
    }

    private static func simple(_ value: String) -> Bool {
        !value.isEmpty && value.rangeOfCharacter(from: .whitespacesAndNewlines.union(.controlCharacters)
            .union(CharacterSet(charactersIn: "\"'\\#$`"))) == nil
    }

    /// Compare literal UTF-8, not the canonically equivalent forms Swift Strings accept.
    private static func equal(_ lhs: String, _ rhs: String) -> Bool {
        guard lhs.utf8.count == rhs.utf8.count else { return false }
        if lhs.isEmpty { return true }
        return Array(lhs.utf8).withUnsafeBytes { left in
            Array(rhs.utf8).withUnsafeBytes { right in
                timingsafe_bcmp(left.baseAddress!, right.baseAddress!, left.count) == 0
            }
        }
    }
}
