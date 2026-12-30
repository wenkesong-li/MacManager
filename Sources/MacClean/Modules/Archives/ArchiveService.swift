import Foundation
import Darwin
import CManagerArchive
import MacCleanKit

enum ArchiveFormat: String, CaseIterable, Sendable {
    case zip, sevenZip = "7z", tarGzip = "tar.gz"

    static let extensions = ["tar.gz", "tar.bz2", "tar.xz", "tbz2", "tbz", "txz", "tgz", "tar", "zip", "7z", "rar"]

    static func recognizes(_ url: URL) -> Bool {
        let name = url.lastPathComponent.lowercased()
        return !url.hasDirectoryPath && extensions.contains { name.hasSuffix("." + $0) }
    }

    static func baseName(_ url: URL) -> String {
        let file = url.lastPathComponent
        let suffix = extensions.first { file.lowercased().hasSuffix("." + $0) }
        let base = suffix.map { String(file.dropLast($0.count + 1)) } ?? file
        return base.isEmpty ? L10n.tr("归档", "Archive") : base
    }
}

enum ArchiveLevel: String, CaseIterable, Sendable {
    case store, fast, balanced, compact

    var title: String {
        switch self {
        case .store: L10n.tr("仅存储", "Store only")
        case .fast: L10n.tr("快速压缩", "Fast")
        case .balanced: L10n.tr("均衡压缩", "Balanced")
        case .compact: L10n.tr("更小体积", "Smaller size")
        }
    }

    fileprivate func configure(_ writer: OpaquePointer, format: ArchiveFormat) -> Int32 {
        let level: String = switch self {
        case .store: "0"
        case .fast: "1"
        case .balanced: "5"
        case .compact: format == .sevenZip ? "7" : "9"
        }
        if format == .tarGzip {
            return archive_write_set_filter_option(writer, "gzip", "compression-level", level)
        }
        let codec = format == .zip ? "zip" : "7zip"
        if self == .store {
            return archive_write_set_format_option(writer, codec, "compression", "store")
        }
        return archive_write_set_format_option(writer, codec, "compression-level", level)
    }
}

struct ArchiveItem: Sendable, Identifiable, Equatable {
    let path: String
    let directory: Bool
    let size: Int64
    let encrypted: Bool
    var id: String { path }

    init(path: String, directory: Bool, size: Int64, encrypted: Bool = false) {
        self.path = path
        self.directory = directory
        self.size = size
        self.encrypted = encrypted
    }
}

struct ArchivePreview: Sendable {
    let url: URL
    let items: [ArchiveItem]
    let bytes: Int64
    fileprivate let signature: ArchiveSignature
    var packedBytes: Int64 { signature.size }
    var encrypted: Bool { items.contains(where: \.encrypted) }
}

private struct ArchiveSignature: Equatable, Sendable {
    let device: dev_t
    let inode: ino_t
    let size: Int64
    let seconds: Int
    let nanoseconds: Int

    init(_ info: stat) {
        device = info.st_dev
        inode = info.st_ino
        size = info.st_size
        seconds = info.st_mtimespec.tv_sec
        nanoseconds = info.st_mtimespec.tv_nsec
    }
}

private struct ArchiveIssue: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
    static var invalid: Self { Self(L10n.tr("压缩包损坏或格式不受支持。", "Damaged or unsupported archive.")) }
    static var password: Self {
        Self(L10n.tr("需要 ZIP 密码。批量处理时请开启“统一密码”。", "This ZIP requires a password. Enable Shared password for a batch."))
    }
    static var changed: Self { Self(L10n.tr("源文件已变动，请重新选择。", "The source changed. Select it again.")) }
    static var unsafe: Self {
        Self(L10n.tr("包含不安全路径、链接或特殊文件，已停止。", "Unsafe path, link or special file. Operation stopped."))
    }
    static var oversized: Self {
        Self(L10n.tr("文件数量、路径长度或展开大小超出限制。", "Too many entries, oversized paths or excessive unpacked size."))
    }
    static func io(_ url: URL) -> Self {
        let code = errno
        return Self(url.lastPathComponent + " · " + String(cString: strerror(code)))
    }
}

enum ArchiveService {
    private struct Input {
        let url: URL
        let item: ArchiveItem
        let signature: ArchiveSignature
    }

    // Preview and extraction use exactly the same path and type checks.
    private struct Index {
        var count = 0
        var pathBytes = 0
        var total: Int64 = 0
        var names = Set<String>()

        mutating func add(_ item: ArchiveItem) throws {
            count += 1
            pathBytes += item.path.utf8.count
            guard count <= 100_000, pathBytes <= 32 * 1024 * 1024,
                  item.size >= 0, item.size <= Int64.max - total - 100_000 else { throw ArchiveIssue.oversized }
            guard names.insert(item.path.lowercased()).inserted else {
                throw ArchiveIssue(L10n.tr("重名路径无法合并，请检查所选内容。", "Conflicting paths. Check for duplicate names.") + " " + item.path)
            }
            total += item.size
        }
    }

    private static func relativePath(_ text: String) throws -> String {
        guard !text.hasPrefix("/"), !text.contains("\\"), !text.contains(":"),
              text.utf8.count <= 4096, text.rangeOfCharacter(from: .controlCharacters) == nil else {
            throw ArchiveIssue.unsafe
        }
        let parts = text.split(separator: "/").filter { $0 != "." }
        guard !parts.contains(".."), parts.count <= 128 else { throw ArchiveIssue.unsafe }
        return parts.joined(separator: "/")
    }

    private static func check(_ status: Int32, _ handle: OpaquePointer) throws {
        if status == 0 { return }
        if let error = archive_error_string(handle), let message = String(validatingCString: error) {
            if message.localizedCaseInsensitiveContains("passphrase") || message.localizedCaseInsensitiveContains("password") {
                throw ArchiveIssue(L10n.tr("密码不正确，或压缩包的加密格式不受支持。", "Incorrect password or unsupported encryption."))
            }
            throw ArchiveIssue(L10n.tr("压缩包处理失败", "Archive operation failed") + " · " + message)
        }
        throw ArchiveIssue.invalid
    }

    private static func checkCancelled(_ progress: Progress) throws {
        if progress.isCancelled || Task.isCancelled { throw CancellationError() }
    }

    // Foundation shortens /private/tmp and /private/var back to aliases.
    // O_NOFOLLOW_ANY rejects those paths. Resolve only the chosen directory,
    // keeping each source leaf subject to the original no-link checks.
    private static func physicalDirectory(_ directory: URL) throws -> URL {
        guard directory.isFileURL, !directory.path.contains("\0") else { throw ArchiveIssue.unsafe }
        guard let path = realpath(directory.path, nil) else { throw ArchiveIssue.io(directory) }
        defer { free(path) }
        guard let resolved = String(validatingCString: path) else { throw ArchiveIssue.unsafe }
        return URL(fileURLWithPath: resolved, isDirectory: true)
    }

    private static func sourceURL(_ url: URL) throws -> URL {
        guard url.isFileURL, !url.lastPathComponent.isEmpty, url.lastPathComponent != "/" else { throw ArchiveIssue.unsafe }
        return try physicalDirectory(url.deletingLastPathComponent()).appendingPathComponent(url.lastPathComponent)
    }

    private static func openFile(_ url: URL) throws -> (Int32, ArchiveSignature) {
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW_ANY | O_CLOEXEC | O_NONBLOCK)
        guard fd >= 0 else { throw ArchiveIssue.io(url) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG else {
            close(fd)
            throw ArchiveIssue.unsafe
        }
        return (fd, ArchiveSignature(info))
    }

    private static func outputFile(_ url: URL) throws -> Int32 {
        let fd = open(url.path, O_CREAT | O_EXCL | O_WRONLY | O_CLOEXEC | O_NOFOLLOW_ANY, 0o600)
        guard fd >= 0 else { throw ArchiveIssue.io(url) }
        return fd
    }

    private static func scan(_ sources: [URL], progress: Progress) throws -> (inputs: [Input], bytes: Int64) {
        var inputs: [Input] = []
        var index = Index()
        func visit(_ url: URL, path: String) throws {
            try checkCancelled(progress)
            var info = stat()
            guard lstat(url.path, &info) == 0 else { throw ArchiveIssue.io(url) }
            let type = info.st_mode & S_IFMT
            guard type == S_IFDIR || type == S_IFREG else { throw ArchiveIssue.unsafe }
            let name = try relativePath(path)
            guard !name.isEmpty else { throw ArchiveIssue.unsafe }
            let item = ArchiveItem(path: name, directory: type == S_IFDIR, size: type == S_IFDIR ? 0 : info.st_size)
            try index.add(item)
            inputs.append(Input(url: url, item: item, signature: ArchiveSignature(info)))
            if item.directory {
                let children = try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)
                for child in children {
                    try visit(child, path: name + "/" + child.lastPathComponent)
                }
            }
        }
        for source in sources { try visit(sourceURL(source), path: source.lastPathComponent) }
        guard !inputs.isEmpty else { throw ArchiveIssue.invalid }
        return (inputs, index.total)
    }

    // Nothing is published until every entry has succeeded. RENAME_EXCL keeps
    // an existing file untouched even when a second writer wins the race.
    private static func publish(_ temp: URL, name: String, suffix: String = "") throws -> URL {
        guard !name.isEmpty, name != ".", name != "..", !name.contains("/"), !name.contains("\0"),
              try relativePath(name) == name else { throw ArchiveIssue.unsafe }
        for number in 1...10_000 {
            let stem = number == 1 ? name : "\(name) (\(number))"
            let destination = temp.deletingLastPathComponent().appendingPathComponent(stem + suffix)
            if renamex_np(temp.path, destination.path, UInt32(RENAME_EXCL)) == 0 { return destination }
            if errno != EEXIST { throw ArchiveIssue.io(destination) }
        }
        throw ArchiveIssue(L10n.tr("请换一个输出名称。", "Choose a different output name."))
    }

    static func create(_ sources: [URL], format: ArchiveFormat, level: ArchiveLevel = .balanced,
                       verifyAfterWriting: Bool = false, password: String? = nil,
                       folder: URL, name: String, progress: Progress) throws -> URL {
        let plan = try scan(sources, progress: progress)
        if password != nil {
            guard format == .zip, plan.bytes > 0 else {
                throw ArchiveIssue(L10n.tr("密码保护需要选择 ZIP 格式并至少包含一个非空文件。", "Password protection requires ZIP and at least one non-empty file."))
            }
        }
        let packing = verifyAfterWriting ? Progress(totalUnitCount: -1) : progress
        if verifyAfterWriting {
            progress.totalUnitCount = 10
            progress.addChild(packing, withPendingUnitCount: 7)
        }
        packing.totalUnitCount = plan.bytes + Int64(plan.inputs.count)
        let temp = try physicalDirectory(folder).appendingPathComponent(".manager-" + UUID().uuidString)
        let fd = try outputFile(temp)
        defer { close(fd); try? FileManager.default.removeItem(at: temp) }
        guard let writer = archive_write_new() else { throw ArchiveIssue.invalid }
        defer { archive_write_free(writer) }
        switch format {
        case .zip:
            try check(archive_write_set_format_zip(writer), writer)
            if let password {
                guard !password.isEmpty, !password.utf8.contains(0) else { throw ArchiveIssue.password }
                try check(archive_write_set_format_option(writer, "zip", "encryption", "aes256"), writer)
                try check(archive_write_set_passphrase(writer, password), writer)
            }
        case .sevenZip:
            try check(archive_write_set_format_7zip(writer), writer)
        case .tarGzip:
            try check(archive_write_set_format_pax_restricted(writer), writer)
            try check(archive_write_add_filter_gzip(writer), writer)
        }
        try check(level.configure(writer, format: format), writer)
        try check(archive_write_open_fd(writer, fd), writer)
        var buffer = [UInt8](repeating: 0, count: 256 * 1024)
        for input in plan.inputs {
            try checkCancelled(progress)
            let item = input.item
            try check(mm_archive_header(writer, item.path, item.directory ? 1 : 0, item.size, input.signature.seconds), writer)
            if !item.directory {
                let (source, signature) = try openFile(input.url)
                defer { close(source) }
                guard signature == input.signature else { throw ArchiveIssue.changed }
                var remaining = item.size
                while remaining > 0 {
                    try checkCancelled(progress)
                    let count = read(source, &buffer, min(buffer.count, Int(remaining)))
                    guard count > 0 else { throw ArchiveIssue.changed }
                    guard archive_write_data(writer, buffer, count) == count else { throw ArchiveIssue.io(temp) }
                    remaining -= Int64(count)
                    packing.completedUnitCount += Int64(count)
                }
                var current = stat()
                guard fstat(source, &current) == 0, ArchiveSignature(current) == signature else { throw ArchiveIssue.changed }
            }
            try check(archive_write_finish_entry(writer), writer)
            packing.completedUnitCount += 1
        }
        try check(archive_write_close(writer), writer)
        try checkCancelled(progress)
        if verifyAfterWriting || password != nil {
            progress.localizedAdditionalDescription = L10n.tr("正在测试新压缩包…", "Testing the new archive…")
            let verification = Progress(totalUnitCount: -1)
            if verifyAfterWriting { progress.addChild(verification, withPendingUnitCount: 3) }
            let archive = try preview(temp, progress: verification)
            guard archive.bytes == plan.bytes, archive.items.count == plan.inputs.count else { throw ArchiveIssue.invalid }
            // Do not publish an unprotected payload if the platform codec
            // accepted our settings but did not actually encrypt each file.
            if password != nil && archive.items.contains(where: { $0.size > 0 && !$0.encrypted }) {
                throw ArchiveIssue(L10n.tr("未能加密全部内容，已取消保存。", "Encryption failed. No archive was published."))
            }
            if verifyAfterWriting { try verify(archive, password: password, progress: verification) }
            try checkCancelled(progress)
        }
        return try publish(temp, name: name, suffix: "." + format.rawValue)
    }

    static func preview(_ archive: URL, progress: Progress) throws -> ArchivePreview {
        let url = try sourceURL(archive)
        let (fd, signature) = try openFile(url)
        defer { close(fd) }
        var items = [ArchiveItem]()
        let total = try readArchive(fd, progress: progress) { item, _ in
            items.append(item)
            return false
        }
        try validate(fd, signature: signature)
        return ArchivePreview(url: url, items: items, bytes: total, signature: signature)
    }

    private static func validate(_ fd: Int32, signature: ArchiveSignature) throws {
        var info = stat()
        guard fstat(fd, &info) == 0, ArchiveSignature(info) == signature else { throw ArchiveIssue.changed }
    }

    // Read every selected stream through EOF so libarchive also checks any
    // format-specific checksums. Verification never opens an output file.
    private static func stream(_ item: ArchiveItem, from reader: OpaquePointer,
                               buffer: inout [UInt8], progress: Progress,
                               receive: (UnsafeRawBufferPointer) throws -> Void) throws {
        var bytes: Int64 = 0
        while true {
            try checkCancelled(progress)
            let count = archive_read_data(reader, &buffer, buffer.count)
            if count == 0 { break }
            if count < 0 { try check(Int32(count), reader) }
            guard count <= item.size - bytes else { throw ArchiveIssue.invalid }
            try buffer.withUnsafeBytes { try receive(UnsafeRawBufferPointer(rebasing: $0[..<count])) }
            bytes += Int64(count)
            progress.completedUnitCount += Int64(count)
        }
        guard bytes == item.size else { throw ArchiveIssue.invalid }
    }

    private static func reopen(_ archive: ArchivePreview) throws -> Int32 {
        let (fd, signature) = try openFile(archive.url)
        guard signature == archive.signature else {
            close(fd)
            throw ArchiveIssue.changed
        }
        return fd
    }

    private static func visitPreview(_ archive: ArchivePreview, fd: Int32, password: String?, progress: Progress,
                                     visit: (ArchiveItem, OpaquePointer) throws -> Bool) throws {
        var index = 0
        _ = try readArchive(fd, password: password, progress: progress) { item, reader in
            guard index < archive.items.count, archive.items[index] == item else { throw ArchiveIssue.changed }
            index += 1
            return try visit(item, reader)
        }
        try checkCancelled(progress)
        guard index == archive.items.count else { throw ArchiveIssue.changed }
        try validate(fd, signature: archive.signature)
    }

    static func verify(_ archive: ArchivePreview, password: String? = nil, progress: Progress) throws {
        if archive.encrypted && password == nil { throw ArchiveIssue.password }
        let fd = try reopen(archive)
        defer { close(fd) }
        progress.totalUnitCount = max(1, archive.bytes + Int64(archive.items.count))
        var buffer = [UInt8](repeating: 0, count: 256 * 1024)
        try visitPreview(archive, fd: fd, password: password, progress: progress) { item, reader in
            if !item.directory {
                try stream(item, from: reader, buffer: &buffer, progress: progress) { _ in }
            }
            progress.completedUnitCount += 1
            return !item.directory
        }
        if archive.items.isEmpty { progress.completedUnitCount = 1 }
    }

    static func extract(_ archive: ArchivePreview, selected: Set<String>, password: String? = nil,
                        collapseMatchingRoot: Bool = false, folder: URL, name: String, progress: Progress) throws -> URL {
        try checkCancelled(progress)
        let fd = try reopen(archive)
        defer { close(fd) }
        let items = archive.items.filter { selected.contains($0.id) }
        guard !items.isEmpty else { throw ArchiveIssue.invalid }
        if password == nil && items.contains(where: \.encrypted) { throw ArchiveIssue.password }
        let bytes = items.reduce(Int64(0)) { $0 + $1.size }
        progress.totalUnitCount = bytes + Int64(items.count)
        let base = try physicalDirectory(folder)
        if let free = try base.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity, bytes > free {
            throw ArchiveIssue(L10n.tr("目标磁盘空间不足。", "Not enough free space at the destination."))
        }
        let temp = base.appendingPathComponent(".manager-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: temp) }
        // Collapse only a matching top-level folder, never a single file.
        // The same private staging directory and atomic publication are used.
        let rootPrefix = name + "/"
        let unwrap = collapseMatchingRoot && !name.contains("/") && items.allSatisfy {
            ($0.directory && $0.path == name) || $0.path.hasPrefix(rootPrefix)
        }
        let quarantine = try archive.url.resourceValues(forKeys: [.quarantinePropertiesKey]).quarantineProperties
        var buffer = [UInt8](repeating: 0, count: 256 * 1024)
        try visitPreview(archive, fd: fd, password: password, progress: progress) { item, reader in
            guard selected.contains(item.id) else { return false }
            let relative = unwrap ? String(item.path.dropFirst(rootPrefix.count)) : item.path
            let target = relative.isEmpty ? temp : temp.appendingPathComponent(relative)
            let directory = item.directory ? target : target.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            if !item.directory {
                let output = try outputFile(target)
                defer { close(output) }
                try stream(item, from: reader, buffer: &buffer, progress: progress) { data in
                    var offset = 0
                    while offset < data.count {
                        let n = write(output, data.baseAddress!.advanced(by: offset), data.count - offset)
                        guard n > 0 else { throw ArchiveIssue.io(target) }
                        offset += n
                    }
                }
            }
            if let quarantine {
                try (target as NSURL).setResourceValue(quarantine, forKey: .quarantinePropertiesKey)
            }
            progress.completedUnitCount += 1
            return !item.directory
        }
        try checkCancelled(progress)
        if let quarantine {
            try (temp as NSURL).setResourceValue(quarantine, forKey: .quarantinePropertiesKey)
        }
        return try publish(temp, name: name)
    }

    private static func readArchive(_ fd: Int32, password: String? = nil, progress: Progress,
                                    visit: (ArchiveItem, OpaquePointer) throws -> Bool) throws -> Int64 {
        guard let reader = archive_read_new() else { throw ArchiveIssue.invalid }
        defer { archive_read_free(reader) }
        if let password {
            guard !password.isEmpty, !password.utf8.contains(0) else { throw ArchiveIssue.password }
            try check(archive_read_add_passphrase(reader, password), reader)
        }
        try check(mm_archive_open_reader(reader, fd), reader)
        var index = Index()
        while true {
            try checkCancelled(progress)
            var header: OpaquePointer?
            let status = archive_read_next_header(reader, &header)
            if status == 1 { break } // ARCHIVE_EOF
            try check(status, reader)
            guard let header else { throw ArchiveIssue.invalid }
            let encrypted = archive_entry_is_encrypted(header) != 0
            guard !encrypted || mm_archive_is_zip(reader) != 0 else {
                throw ArchiveIssue(L10n.tr("目前只支持带密码的 ZIP 文件。", "Only ZIP encryption is supported."))
            }
            guard let raw = mm_archive_path(header), let name = String(validatingCString: raw) else { throw ArchiveIssue.invalid }
            let path = try relativePath(name)
            let kind = mm_archive_kind(header)
            if kind == 2 && path.isEmpty {
                try check(archive_read_data_skip(reader), reader)
                continue
            }
            guard kind != 0, !path.isEmpty else { throw ArchiveIssue.unsafe }
            guard kind == 2 || archive_entry_size_is_set(header) != 0 else { throw ArchiveIssue.invalid }
            let item = ArchiveItem(path: path, directory: kind == 2, size: kind == 2 ? 0 : archive_entry_size(header), encrypted: encrypted)
            try index.add(item)
            if try !visit(item, reader) { try check(archive_read_data_skip(reader), reader) }
        }
        return index.total
    }
}
