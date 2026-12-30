import Foundation
import CryptoKit
import Darwin
import MacCleanKit

public struct DuplicatesModule: ScanModule {
    public let id = "duplicates"
    public var name: String { L10n.tr("重复文件", "Duplicates", "Дубликаты") }
    public let category = ModuleCategory.files
    public let includedInSmartScan = false

    private let scanner = TargetedScanner()
    private static let sampleBytes = 4096

    public init() {}

    public func scan() async -> [ScanResult] {
        let groups = await scanDisplayGroups()
        guard !groups.isEmpty, !Task.isCancelled else { return [] }
        return [ScanResult(category: .duplicates, items: groups.flatMap(\.duplicates), autoSelect: false)]
    }

    public func scanDisplayGroups() async -> [DuplicateDisplayGroup] {
        (try? await report(options: Options()).groups) ?? []
    }

    struct Options: Sendable, Equatable {
        var downloadsOnly = false
        var includeLarge = false
        var referenceFolder: URL?
    }

    struct Report: Sendable {
        let groups: [DuplicateDisplayGroup]
        let partial: Bool
        let reference: DuplicateReferenceFolder?
    }

    enum ComparisonStep: Sendable { case sample, full }
    // The last argument is the number of additional files examined by one
    // lane. Notifications are batched, and awaited before the next phase.
    typealias ComparisonUpdate = @MainActor @Sendable (ComparisonStep, Int, Int) -> Void

    func report(options: Options, onCompare: ComparisonUpdate? = nil) async throws -> Report {
        try Task.checkCancellation()
        let excluded = FolderExclusionPreferences.paths
        let scope = options.downloadsOnly ? MCConstants.downloads : MCConstants.home
        let reference = try options.referenceFolder.map {
            try DuplicateReferenceFolder($0, scope: scope, excluded: excluded)
        }
        // A nested reference must be walked only in the read-only role.
        let skipped = excluded + (reference.map { [$0.root.path(percentEncoded: false)] } ?? [])
        let items: [FileItem]
        var partial: Bool
        if options.downloadsOnly {
            let inventory = try await DownloadInventory.scan(exclusions: skipped)
            items = inventory.entries.compactMap { $0.file.size >= 1024 ? $0.file : nil }
            partial = inventory.partial
        } else {
            let excluded = skipped.map { URL(filePath: $0, directoryHint: .isDirectory) }
            let home = ScanTarget(path: MCConstants.home, recursive: true, maxDepth: 5, minSize: 1024,
                                  excludePatterns: ["Library", "node_modules"], skipHiddenDirectories: true,
                                  excludedPaths: excluded)
            let outcome = await scanner.scanReportingPermissions(targets: [home])
            items = outcome.items
            partial = !outcome.permissionDeniedPaths.isEmpty
        }
        try Task.checkCancellation()
        var candidates = items.filter {
            !$0.isDirectory && !$0.isSymlink && !PathExclusion.isExcluded($0.url, by: excluded)
                && (options.includeLarge || $0.size <= DuplicateDetection.maxHashableFileSize)
                && reference?.contains($0.url) != true
        }
        var referenceURLs: Set<URL>?
        if let reference {
            let source = try reference.inventory(excluded: excluded, matchingSizes: Set(candidates.map(\.size)))
            partial = partial || source.partial
            referenceURLs = Set(source.files.map(\.url))
            let sizes = Set(source.files.map(\.size))
            // Reference entries win hard-link deduplication. A path linked
            // to a protected file is never presented as a removable duplicate.
            candidates = source.files + candidates.filter { sizes.contains($0.size) }
        }
        let matches = await compare(candidates, includeLarge: options.includeLarge, onCompare: onCompare)
        try Task.checkCancellation()
        let current = FolderExclusionPreferences.paths
        if let reference, !reference.isCurrent(excluded: current) {
            throw DuplicateReferenceFolder.Problem.unavailable
        }

        // Check writability after choosing the keeper. A read-only original
        // is valid, but should never be offered as a removable copy.
        func isRemovable(_ file: FileItem) -> Bool {
            CleanFilter.isActionable(file.url, excludedFolders: current)
                && Darwin.access(file.url.path(percentEncoded: false), W_OK) == 0
        }
        var visible: [DuplicateDisplayGroup] = []
        for group in DuplicateDetection.displayGroups(matches, references: referenceURLs) {
            try Task.checkCancellation()
            guard !PathExclusion.isExcluded(group.original.url, by: current) else { continue }
            let extras = group.duplicates.filter { reference?.contains($0.url) != true && isRemovable($0) }
            if !extras.isEmpty {
                visible.append(DuplicateDisplayGroup(original: group.original, duplicates: extras,
                    canChangeOriginal: reference == nil && isRemovable(group.original),
                    additionalOriginals: group.additionalOriginals.filter { !PathExclusion.isExcluded($0.url, by: current) }))
            }
        }
        try Task.checkCancellation()
        return Report(groups: visible.sorted { $0.wastedSpace > $1.wastedSpace }, partial: partial, reference: reference)
    }

    public func findDuplicates(_ files: [FileItem], includeLarge: Bool = false) async -> [[FileItem]] {
        await compare(files, includeLarge: includeLarge, onCompare: nil)
    }

    private func compare(_ files: [FileItem], includeLarge: Bool, onCompare: ComparisonUpdate?) async -> [[FileItem]] {
        guard !Task.isCancelled else { return [] }
        let regular = files.filter { !$0.isDirectory && !$0.isSymlink }
        let groups = DuplicateDetection.sizeGroups(regular, includeLarge: includeLarge)
        var candidates: [FileItem] = []
        for group in groups {
            guard !Task.isCancelled else { return [] }
            let unique = DuplicateDetection.dedupHardLinks(group)
            if unique.count > 1 { candidates.append(contentsOf: unique) }
        }

        let sampled = await Self.fingerprints(candidates, limit: Self.sampleBytes, onCompare: onCompare)
        guard !Task.isCancelled else { return [] }
        var complete: [[FileItem]] = []
        var larger: [FileItem] = []
        for collision in DuplicateDetection.partialGroups(sampled) {
            // The prefix is the complete content for a small file.
            if collision[0].size <= UInt64(Self.sampleBytes) {
                complete.append(collision)
            } else {
                larger.append(contentsOf: collision)
            }
        }
        let checked = await Self.fingerprints(larger, limit: nil, onCompare: onCompare)
        guard !Task.isCancelled else { return [] }
        return complete + DuplicateDetection.fullGroupsAndDedupHardLinks(checked)
    }

    private typealias Match = (key: String, item: FileItem)

    // Bound the number of simultaneous reads regardless of the number of files.
    private static func fingerprints(_ files: [FileItem], limit: Int?, onCompare: ComparisonUpdate?) async -> [Match] {
        guard !files.isEmpty, !Task.isCancelled else { return [] }
        let step: ComparisonStep = limit == nil ? .full : .sample
        await onCompare?(step, files.count, 0)
        let lanes = min(4, files.count)
        return await withTaskGroup(of: [(Int, String)].self) { tasks in
            for lane in 0..<lanes {
                tasks.addTask {
                    var found: [(Int, String)] = []
                    var pending = 0
                    var nextReport = ContinuousClock.now + .milliseconds(200)
                    for index in stride(from: lane, to: files.count, by: lanes) {
                        guard !Task.isCancelled else { return [] }
                        let item = files[index]
                        if let value = digest(item.url, limit: limit, expected: item) {
                            found.append((index, value))
                        }
                        if let onCompare {
                            pending += 1
                            if ContinuousClock.now >= nextReport {
                                await onCompare(step, files.count, pending)
                                nextReport = ContinuousClock.now + .milliseconds(200)
                                pending = 0
                            }
                        }
                    }
                    if pending > 0 { await onCompare?(step, files.count, pending) }
                    return found
                }
            }
            var hashes = [String?](repeating: nil, count: files.count)
            for await batch in tasks {
                if Task.isCancelled { return [] }
                for (index, value) in batch { hashes[index] = value }
            }
            return hashes.indices.compactMap { index in
                guard let value = hashes[index] else { return nil }
                let item = files[index]
                return ("\(item.size):\(value)", item)
            }
        }
    }

    static func partialHash(_ url: URL, bytes: Int = 4096) -> String? {
        digest(url, limit: bytes, expected: nil)
    }

    static func fullHash(_ url: URL) -> String? {
        digest(url, limit: nil, expected: nil)
    }

    private static func digest(_ url: URL, limit: Int?, expected: FileItem?) -> String? {
        guard url.isFileURL, !Task.isCancelled else { return nil }
        // Reading a cloud-only original can trigger a full download.
        var local = stat()
        guard lstat(url.path(percentEncoded: false), &local) == 0,
              local.st_mode & S_IFMT == S_IFREG,
              local.st_flags & UInt32(SF_DATALESS) == 0,
              !DownloadInventory.isIncompleteTransfer(url) else { return nil }
        let fd = Darwin.open(url.path(percentEncoded: false), O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        let reader = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? reader.close() }
        var start = stat()
        guard fstat(fd, &start) == 0, start.st_mode & S_IFMT == S_IFREG, start.st_size >= 0 else { return nil }
        if let expected {
            guard UInt64(start.st_size) == expected.size,
                  expected.inode == 0 || (expected.inode == start.st_ino && expected.deviceID == start.st_dev)
            else { return nil }
        }
        var remaining = min(Int(start.st_size), limit ?? Int.max)
        if limit != nil && remaining <= 0 { return nil }
        var sha = SHA256()
        while remaining > 0 {
            guard !Task.isCancelled,
                  let chunk = try? reader.read(upToCount: min(remaining, 128 * 1024)),
                  !chunk.isEmpty else { return nil }
            sha.update(data: chunk)
            remaining -= chunk.count
        }

        var end = stat()
        guard fstat(fd, &end) == 0, end.st_size == start.st_size,
              end.st_mtimespec.tv_sec == start.st_mtimespec.tv_sec,
              end.st_mtimespec.tv_nsec == start.st_mtimespec.tv_nsec else { return nil }
        let hex = Array("0123456789abcdef".utf8)
        var result = [UInt8]()
        result.reserveCapacity(64)
        for byte in sha.finalize() {
            result.append(hex[Int(byte >> 4)])
            result.append(hex[Int(byte & 15)])
        }
        return String(decoding: result, as: UTF8.self)
    }
}
