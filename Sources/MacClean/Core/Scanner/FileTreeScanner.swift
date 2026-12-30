import Foundation
import MacCleanKit

public actor FileTreeScanner {
    public init() {}

    /// Pull one item at a time. Opening a stream does no work, and a caller
    /// stopping after the first match never queues the rest of the tree.
    public nonisolated func scan(root: URL, skipHidden: Bool = false) -> AsyncStream<FileItem> {
        let cursor = ItemCursor(root: root, skipHidden: skipHidden)
        return AsyncStream(unfolding: { await cursor.next() })
    }

    /// Build the optional detailed tree using the enumerator's depth-first
    /// order. Only the active chain of parents is needed, independent of
    /// spelling differences between the root URL and its descendants.
    public func scanWithSizeAggregation(root: URL) async -> FileNode {
        let tree = FileNode(url: root, name: root.lastPathComponent)
        let keys: Set<URLResourceKey> = [
            .isDirectoryKey, .nameKey, .fileSizeKey, .linkCountKey,
            .fileAllocatedSizeKey, .totalFileAllocatedSizeKey
        ]
        guard let cursor = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: Array(keys), options: .skipsPackageDescendants
        ) else { return tree }

        var parents = [tree]
        var links = HardLinkTracker()
        var visited = 0
        while !Task.isCancelled, let url = cursor.nextObject() as? URL {
            visited += 1
            if visited.isMultiple(of: 200) { await Task.yield() }
            let level = cursor.level
            while parents.count > level { parents.removeLast() }
            guard parents.count == level, let parent = parents.last,
                  let values = try? url.resourceValues(forKeys: keys)
            else { continue }

            let folder = values.isDirectory == true
            var size: UInt64 = 0
            if !folder && links.shouldCount(url, linkCount: values.linkCount) {
                size = UInt64(clamping: values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? values.fileSize ?? 0)
            }
            let child = FileNode(url: url, name: values.name ?? url.lastPathComponent,
                                 size: size, isDirectory: folder, fileExtension: url.pathExtension.lowercased())
            parent.addChild(child)
            if folder { parents.append(child) }
        }
        tree.computeTotalSize()
        return tree
    }

    /// Keep the lightweight array API for callers that do not display errors.
    public func topLevelSizes(
        root: URL, onProgress: (@Sendable (Int) -> Void)? = nil
    ) async -> [FileNode] {
        guard let snapshot = try? await spaceSnapshot(root: root, onProgress: onProgress) else { return [] }
        return snapshot.nodes.map {
            FileNode(url: $0.url, name: $0.name, size: $0.size,
                     isDirectory: $0.isDirectory, fileExtension: $0.fileExtension)
        }
    }

    func spaceReport(root: URL, previous: SpaceLensSnapshot?,
                     onProgress: @Sendable @escaping (Int) -> Void) async throws -> SpaceLensReport {
        let current = try await spaceSnapshot(root: root, onProgress: onProgress)
        try Task.checkCancellation()
        return SpaceLensReport(current, previous: previous)
    }

    /// Charge physical allocation once across siblings, including nested
    /// bundles. Neither contents nor an in-memory node per descendant is needed.
    func spaceSnapshot(root: URL, exclusions: [String] = FolderExclusionPreferences.paths,
                       onProgress: (@Sendable (Int) -> Void)? = nil) async throws -> SpaceLensSnapshot {
        try Task.checkCancellation()
        let identity = try SpaceLensSnapshot.Identity(root: root, exclusions: exclusions)
        let listingKeys = AllocationLedger.keys.union([.nameKey, .isPackageKey])
        let listing = try FileManager.default.contentsOfDirectory(
            at: root, includingPropertiesForKeys: Array(listingKeys)
        )
        // A folder opened via a link in an ancestor may have a different
        // spelling from a path saved in preferences. Compare both roots
        // once and remap matching exclusions, without resolving every file.
        let base = SafetyGuard.canonicalizeMacOSFirmlinks(root.path).lowercased()
        let physical = SafetyGuard.canonicalizeMacOSFirmlinks(root.resolvingSymlinksInPath().path).lowercased()
        let relevant = exclusions.compactMap { item -> String? in
            let path = SafetyGuard.canonicalizeMacOSFirmlinks(item).lowercased()
            if PathExclusion.isInside(path, root: base) { return path }
            guard PathExclusion.isInside(path, root: physical) else { return nil }
            return base + path.dropFirst(physical.count)
        }
        func excluded(_ url: URL) -> Bool {
            guard !relevant.isEmpty else { return false }
            let path = url.path.lowercased()
            return relevant.contains { PathExclusion.isInside(path, root: $0) }
        }
        var ledger = AllocationLedger()
        var partial = false
        var nodes: [TreemapNode] = []
        nodes.reserveCapacity(listing.count)
        // Preserve deterministic hard-link ownership across rescans.
        for url in listing.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            try Task.checkCancellation()
            if excluded(url) { continue }
            guard let values = try? url.resourceValues(forKeys: listingKeys) else {
                partial = true
                continue
            }
            let directory = values.isDirectory == true && values.isSymbolicLink != true
            if directory && !ledger.canDescend(url, on: identity.device) { continue }
            var bytes = ledger.charge(url, values: values)
            if directory {
                if let cursor = FileManager.default.enumerator(
                    at: url, includingPropertiesForKeys: Array(AllocationLedger.keys), options: [],
                    errorHandler: { _, _ in partial = true; return true }
                ) {
                    while let child = cursor.nextObject() as? URL {
                        try Task.checkCancellation()
                        // Calling skipDescendants on a leaf can prune the
                        // next unrelated directory on macOS.
                        if excluded(child) {
                            if child.hasDirectoryPath { cursor.skipDescendants() }
                            continue
                        }
                        guard let info = try? child.resourceValues(forKeys: AllocationLedger.keys) else {
                            partial = true
                            if child.hasDirectoryPath { cursor.skipDescendants() }
                            continue
                        }
                        if info.isSymbolicLink == true { continue }
                        if info.isDirectory == true && !ledger.canDescend(child, on: identity.device) {
                            cursor.skipDescendants()
                            continue
                        }
                        bytes.addFileBytes(ledger.charge(child, values: info))
                        if ledger.visited.isMultiple(of: 2_000) {
                            onProgress?(ledger.visited)
                            await Task.yield()
                        }
                    }
                } else { partial = true }
            }
            nodes.append(TreemapNode(name: values.name ?? url.lastPathComponent, size: bytes, url: url,
                                     isDirectory: directory && values.isPackage != true,
                                     fileExtension: url.pathExtension.lowercased()))
            // A flat folder with 100k files should not enqueue 100k UI updates.
            if ledger.visited.isMultiple(of: 2_000) {
                onProgress?(ledger.visited)
                await Task.yield()
            }
        }
        try Task.checkCancellation()
        guard try SpaceLensSnapshot.Identity(root: root, exclusions: exclusions) == identity else {
            throw CocoaError(.fileReadUnknown)
        }
        onProgress?(ledger.visited)
        return SpaceLensSnapshot(identity: identity, nodes: nodes, partial: partial || ledger.unreadable)
    }
}

/// Do not request logical file contents or read data from cloud placeholders.
private struct AllocationLedger {
    static let keys: Set<URLResourceKey> = [.fileAllocatedSizeKey, .linkCountKey, .isSymbolicLinkKey, .isDirectoryKey]
    private(set) var unreadable = false

    mutating func canDescend(_ url: URL, on device: Int32) -> Bool {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { unreadable = true; return false }
        return info.st_mode & S_IFMT == S_IFDIR && info.st_dev == device
            && info.st_flags & UInt32(SF_DATALESS) == 0
    }

    private var links = HardLinkTracker()
    private(set) var visited = 0

    mutating func charge(_ url: URL, values: URLResourceValues) -> UInt64 {
        visited += 1
        guard values.isSymbolicLink != true, links.shouldCount(url, linkCount: values.linkCount) else { return 0 }
        if values.fileAllocatedSize == nil && values.isDirectory != true { unreadable = true }
        return UInt64(clamping: values.fileAllocatedSize ?? 0)
    }
}

private actor ItemCursor {
    private let root: URL
    private let options: FileManager.DirectoryEnumerationOptions
    private let keys = Set(TargetedScanner.defaultResourceKeys)
    private lazy var iterator = FileManager.default.enumerator(
        at: root, includingPropertiesForKeys: TargetedScanner.defaultResourceKeys, options: options
    )

    init(root: URL, skipHidden: Bool) {
        self.root = root
        options = skipHidden ? [.skipsPackageDescendants, .skipsHiddenFiles] : .skipsPackageDescendants
    }

    func next() -> FileItem? {
        while !Task.isCancelled, let url = iterator?.nextObject() as? URL {
            guard let values = try? url.resourceValues(forKeys: keys) else { continue }
            return TargetedScanner.makeItem(url, values, identify: false)
        }
        iterator = nil
        return nil
    }
}

public final class FileNode: @unchecked Sendable {
    public let url: URL
    public let name: String
    public private(set) var size: UInt64
    public let isDirectory: Bool
    public let fileExtension: String
    public private(set) var children: [FileNode] = []
    public private(set) var totalSize: UInt64

    public init(url: URL, name: String, size: UInt64 = 0, isDirectory: Bool = true, fileExtension: String = "") {
        self.url = url
        self.name = name
        self.size = size
        self.isDirectory = isDirectory
        self.fileExtension = fileExtension
        totalSize = size
    }

    public func addChild(_ child: FileNode) { children.append(child) }

    @discardableResult
    public func computeTotalSize() -> UInt64 {
        totalSize = children.reduce(size) { accumulated, child in
            let addition = accumulated.addingReportingOverflow(child.computeTotalSize())
            return addition.overflow ? .max : addition.partialValue
        }
        return totalSize
    }

    public var formattedTotalSize: String {
        FileSizeFormatter.format(Int64(clamping: totalSize))
    }
}
