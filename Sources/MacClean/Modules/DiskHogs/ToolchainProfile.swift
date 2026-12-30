import Darwin
import Foundation
import MacCleanKit

/// Interactive shells only. No root changes, login agents, sourced dotfiles or
/// brew link/unlink calls. The only persistent state is the block we display.
struct ToolchainProfile: Sendable {
    struct Problem: LocalizedError {
        let reason: String
        var errorDescription: String? { reason }
        init(_ text: String) { reason = text }
    }

    static var location: URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let env = ProcessInfo.processInfo.environment
        if env["SHELL"]?.hasSuffix("/bash") == true {
            for name in [".bash_profile", ".bash_login", ".profile", ".bashrc"] {
                let file = home.appending(path: name)
                if FileManager.default.fileExists(atPath: file.path) { return file }
            }
            return home.appending(path: ".bash_profile")
        }
        if let root = env["ZDOTDIR"], root.hasPrefix("/") {
            return URL(filePath: root).appending(path: ".zshrc")
        }
        return home.appending(path: ".zshrc")
    }

    private static let begin = "# >>> Mac Manager toolchains v1 >>>"
    private static let end = "# <<< Mac Manager toolchains v1 <<<"
    private static var unsafe: Problem { Problem(L10n.tr("配置文件有链接、权限异常或格式不受支持，未写入。", "Unsupported, linked or untrusted profile. Nothing was written.")) }
    private static var edited: Problem { Problem(L10n.tr("受管段落已被手动修改或重复，请先检查配置文件。", "The managed block was edited or duplicated. Inspect the profile first.")) }
    private static var changed: Problem { Problem(L10n.tr("配置文件已变化，请重新扫描后再确认。", "The profile changed. Refresh before applying.")) }
    let file: URL
    private let bytes: Data?
    private let original: String
    private let managed: String
    private let created: Bool
    private let join: Bool
    let selections: [ToolchainTool: ToolchainCandidate]

    private static func contents(_ file: URL) throws -> Data? {
        let fd = open(file.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        if fd == -1 && errno == ENOENT { return nil }
        guard fd >= 0 else { throw unsafe }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_uid == getuid(),
              info.st_nlink == 1, info.st_mode & 0o022 == 0, info.st_size <= 2_097_152 else { throw unsafe }
        let data = try handle.read(upToCount: 2_097_153) ?? Data()
        guard data.count == Int(info.st_size), !data.contains(0) else { throw unsafe }
        return data
    }

    private struct Record: Codable {
        let created: Bool
        let join: Bool
        let items: [ToolchainCandidate]
    }

    init(file: URL) throws {
        self.file = file
        let data = try Self.contents(file)
        bytes = data
        guard let text = String(data: data ?? Data(), encoding: .utf8) else { throw Self.unsafe }
        if !text.contains(Self.begin), !text.contains(Self.end) {
            original = text
            managed = ""
            selections = [:]
            created = data == nil
            join = !text.isEmpty && !text.hasSuffix("\n")
            return
        }
        guard let a = text.range(of: Self.begin + "\n# "),
              let b = text.range(of: "\n" + Self.end + "\n"), a.upperBound < b.lowerBound,
              let newline = text[a.upperBound...].firstIndex(of: "\n"),
              let record = try? JSONDecoder().decode(Record.self, from: Data(text[a.upperBound..<newline].utf8)),
              Set(record.items.map(\.tool)).count == record.items.count,
              !record.items.isEmpty, record.items.allSatisfy(Self.valid) else { throw Self.edited }
        let prior = String(text[..<a.lowerBound])
        guard prior.isEmpty || prior.hasSuffix("\n"), !record.join || !prior.isEmpty else { throw Self.edited }
        let start = record.join ? text.index(before: a.lowerBound) : a.lowerBound
        let section = String(text[start..<b.upperBound])
        let rest = String(text[..<start]) + String(text[b.upperBound...])
        guard !rest.contains(Self.begin), !rest.contains(Self.end),
              try Self.render(record) == section else { throw Self.edited }
        original = rest
        managed = section
        created = record.created
        join = !rest.isEmpty && !rest.hasSuffix("\n")
        selections = Dictionary(uniqueKeysWithValues: record.items.map { ($0.tool, $0) })
    }

    private static func valid(_ value: ToolchainCandidate) -> Bool {
        let root = value.home
        guard [root, value.bin, value.executable].allSatisfy({
            $0.isFileURL && ($0.host ?? "").isEmpty && $0.path.hasPrefix("/") &&
            !$0.path.contains(":") && $0.path.rangeOfCharacter(from: .controlCharacters) == nil
        }) else { return false }
        return value.bin.path == root.appending(path: "bin").path
            && value.executable.path == value.bin.appending(path: value.tool.command).path
    }

    private static func quote(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    static func commands(for value: ToolchainCandidate) -> String {
        let home = value.home.path
        var lines = ["if [ -x \(quote(value.executable.path)) ]; then"]
        if let key = value.tool.homeKey { lines.append("  export \(key)=\(quote(home))") }
        if value.tool == .maven { lines.append("  export M2_HOME=\(quote(home))") }
        if value.tool == .node && value.source == "nvm" {
            lines.append("  export NVM_BIN=\(quote(value.bin.path))")
            lines.append("  export NVM_INC=\(quote(home + "/include/node"))")
        }
        var paths = [value.bin.path]
        if value.tool == .python && value.source == "Homebrew" {
            let parent = home.components(separatedBy: "/Frameworks/Python.framework/Versions/").first ?? home
            paths.append(parent + "/libexec/bin")
        }
        // The local distribution supplies mysql/mysqladmin wrappers that set
        // its own --defaults-file. Retain their precedence for this install.
        if value.tool == .mysql && home == FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Documents/development tools/mysql").path {
            paths.insert(value.home.deletingLastPathComponent().appending(path: "bin").path, at: 0)
        }
        let prefix = quote(paths.joined(separator: ":"))
        lines += ["  case \"${PATH-}:\" in", "    \(prefix):*) ;;",
                  "    *) export PATH=\(prefix)${PATH:+\":$PATH\"} ;;", "  esac", "fi"]
        return lines.joined(separator: "\n")
    }

    private static func render(_ record: Record) throws -> String {
        if record.items.isEmpty { return "" }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let metadata = String(decoding: try encoder.encode(record), as: UTF8.self)
        let lines = [begin, "# " + metadata] + record.items.map(commands) + [end, ""]
        return (record.join ? "\n" : "") + lines.joined(separator: "\n")
    }

    /// Re-check the exact bytes after review, including changes outside our block.
    /// Backups stay private, and are never sourced by an interactive shell.
    func save(_ tool: ToolchainTool, choice: ToolchainCandidate?) throws -> Self {
        if let choice {
            guard choice.tool == tool, Self.valid(choice), FileManager.default.isExecutableFile(atPath: choice.executable.path)
            else { throw Self.changed }
        }
        var updated = selections
        updated[tool] = choice
        let next = try Self.render(Record(created: created, join: join,
                                         items: ToolchainTool.allCases.compactMap { updated[$0] }))
        if next == managed { return self }
        let replacement = Data((original + next).utf8)
        guard replacement.count < 2_097_152, try Self.contents(file) == bytes else { throw Self.changed }
        let fm = FileManager.default
        let dir = file.deletingLastPathComponent()
        let tmp = dir.appending(path: ".macmanager-profile-" + UUID().uuidString)
        let fd = open(tmp.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw Self.unsafe }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close(); try? fm.removeItem(at: tmp) }
        try handle.write(contentsOf: replacement)
        try handle.synchronize()
        if let bytes {
            let backup = dir.appending(path: file.lastPathComponent + ".macmanager-backup")
            if !fm.fileExists(atPath: backup.path) {
                let backupFD = open(backup.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
                guard backupFD >= 0 else { throw Self.unsafe }
                let copy = FileHandle(fileDescriptor: backupFD, closeOnDealloc: true)
                defer { try? copy.close() }
                try copy.write(contentsOf: bytes)
                try copy.synchronize()
            }
            var info = stat()
            guard lstat(file.path, &info) == 0, fchmod(fd, info.st_mode & 0o777) == 0,
                  try Self.contents(file) == bytes else { throw Self.changed }
            if created && replacement.isEmpty {
                try fm.removeItem(at: file)
            } else {
                guard rename(tmp.path, file.path) == 0 else { throw Self.unsafe }
            }
        } else {
            guard renamex_np(tmp.path, file.path, UInt32(RENAME_EXCL)) == 0 else { throw Self.changed }
        }
        return try Self(file: file)
    }
}
