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

    /// Space Lens needs one node per immediate child. Keep its size walk
    /// independent from the detailed tree to avoid retaining per-file objects.
    public func topLevelSizes(
        root: URL,
        onProgress: (@Sendable (Int) -> Void)? = nil
    ) async -> [FileNode] {
        guard !Task.isCancelled else { return [] }
        let listingKeys = AllocationLedger.keys.union([.nameKey, .isDirectoryKey])
        guard let listing = try? FileManager.default.contentsOfDirectory(
            at: root, includingPropertiesForKeys: Array(listingKeys)
        ) else { return [] }

        guard !Task.isCancelled else { return [] }
        var ledger = AllocationLedger()
        var nodes: [FileNode] = []
        nodes.reserveCapacity(listing.count)
        // Deterministic ownership when two siblings share hard links.
        for url in listing.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            guard !Task.isCancelled else { break }
            let values = try? url.resourceValues(forKeys: listingKeys)
            let directory = values?.isDirectory == true
            var bytes = ledger.charge(url, values: values)
            if directory, let descendants = FileManager.default.enumerator(
                at: url,
                includingPropertiesForKeys: Array(AllocationLedger.keys),
                options: .skipsPackageDescendants
            ) {
                while !Task.isCancelled, let child = descendants.nextObject() as? URL {
                    let info = try? child.resourceValues(forKeys: AllocationLedger.keys)
                    bytes += ledger.charge(child, values: info)
                    if ledger.visited.isMultiple(of: 2_000) {
                        onProgress?(ledger.visited)
                        await Task.yield()
                    }
                }
            }
            guard !Task.isCancelled else { break }
            let node = FileNode(url: url, name: values?.name ?? url.lastPathComponent,
                                size: bytes, isDirectory: directory, fileExtension: url.pathExtension.lowercased())
            nodes.append(node)
            onProgress?(ledger.visited)
            await Task.yield()
        }
        return nodes
    }
}

/// Do not request logical file contents or read data from cloud placeholders.
private struct AllocationLedger {
    static let keys: Set<URLResourceKey> = [.fileAllocatedSizeKey, .linkCountKey]
    private var links = HardLinkTracker()
    private(set) var visited = 0

    mutating func charge(_ url: URL, values: URLResourceValues?) -> UInt64 {
        visited += 1
        guard let values, links.shouldCount(url, linkCount: values.linkCount) else { return 0 }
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
        ByteCountFormatter.string(fromByteCount: Int64(clamping: totalSize), countStyle: .file)
    }
}
