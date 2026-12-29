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
        let home = ScanTarget(path: MCConstants.home, recursive: true, maxDepth: 5, minSize: 1024,
                              excludePatterns: ["Library", "node_modules"], skipHiddenDirectories: true)
        let items = await scanner.scan(targets: [home])
        guard !Task.isCancelled else { return [] }
        let excluded = FolderExclusionPreferences.paths
        let candidates = items.filter { !$0.isDirectory && !$0.isSymlink && !PathExclusion.isExcluded($0.url, by: excluded) }
        let matches = await findDuplicates(candidates)
        let current = FolderExclusionPreferences.paths

        // Check writability after choosing the keeper. A read-only original
        // is valid, but should never be offered as a removable copy.
        var visible: [DuplicateDisplayGroup] = []
        for group in DuplicateDetection.displayGroups(matches) {
            guard !Task.isCancelled else { return [] }
            guard !PathExclusion.isExcluded(group.original.url, by: current) else { continue }
            let extras = group.duplicates.filter { CleanFilter.isActionable($0.url, excludedFolders: current) }
            if !extras.isEmpty {
                visible.append(DuplicateDisplayGroup(original: group.original, duplicates: extras))
            }
        }
        return visible.sorted { $0.wastedSpace > $1.wastedSpace }
    }

    public func findDuplicates(_ files: [FileItem]) async -> [[FileItem]] {
        guard !Task.isCancelled else { return [] }
        let regular = files.filter { !$0.isDirectory && !$0.isSymlink }
        let groups = DuplicateDetection.sizeGroups(regular)
        var candidates: [FileItem] = []
        for group in groups {
            guard !Task.isCancelled else { return [] }
            let unique = DuplicateDetection.dedupHardLinks(group)
            if unique.count > 1 { candidates.append(contentsOf: unique) }
        }

        let sampled = await Self.fingerprints(candidates, limit: Self.sampleBytes)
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
        let checked = await Self.fingerprints(larger, limit: nil)
        guard !Task.isCancelled else { return [] }
        return complete + DuplicateDetection.fullGroupsAndDedupHardLinks(checked)
    }

    private typealias Match = (key: String, item: FileItem)

    // Bound the number of simultaneous reads regardless of the number of files.
    private static func fingerprints(_ files: [FileItem], limit: Int?) async -> [Match] {
        guard !files.isEmpty, !Task.isCancelled else { return [] }
        let lanes = min(4, files.count)
        return await withTaskGroup(of: [(Int, String)].self) { tasks in
            for lane in 0..<lanes {
                tasks.addTask {
                    var found: [(Int, String)] = []
                    for index in stride(from: lane, to: files.count, by: lanes) {
                        guard !Task.isCancelled else { return [] }
                        let item = files[index]
                        if let value = digest(item.url, limit: limit, expected: item) {
                            found.append((index, value))
                        }
                    }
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
