import Foundation
import MacCleanKit

/// In-memory, shallow snapshots only. A remounted volume, replacement directory
/// or different exclusion list must not inherit the previous scan's totals.
struct SpaceLensSnapshot: Sendable {
    struct Identity: Equatable, Sendable {
        let root: URL
        let device: Int32
        let inode: UInt64
        let exclusions: [String]

        init(root: URL, exclusions: [String]) throws {
            var info = stat()
            var path = root.path(percentEncoded: false)
            while path.count > 1 && path.hasSuffix("/") { path.removeLast() }
            guard root.isFileURL, !path.utf8.contains(0), path.hasPrefix("/"),
                  lstat(path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR,
                  info.st_flags & UInt32(SF_DATALESS) == 0 else { throw CocoaError(.fileReadNoSuchFile) }
            let resolved = root.resolvingSymlinksInPath().path
            if exclusions.contains(where: {
                PathExclusion.isInside(path, root: $0) || PathExclusion.isInside(resolved.lowercased(), root: $0.lowercased())
            }) {
                throw SafetyGuard.SafetyError.userExcluded(path)
            }
            self.root = root
            self.device = info.st_dev
            self.inode = info.st_ino
            self.exclusions = exclusions
        }
    }

    let identity: Identity
    let date: Date
    let nodes: [TreemapNode]
    let bytes: UInt64
    let partial: Bool

    init(identity: Identity, nodes: [TreemapNode], partial: Bool, date: Date = .now) {
        self.identity = identity
        self.date = date
        self.nodes = nodes.sorted { $0.size > $1.size }
        self.partial = partial
        bytes = nodes.reduce(into: UInt64.zero) { $0.addFileBytes($1.size) }
    }
}

struct SpaceLensReport: Sendable {
    struct Change: Sendable {
        let node: TreemapNode
        let before: UInt64?
        let after: UInt64?

        var magnitude: UInt64 { Self.distance(before ?? 0, after ?? 0) }

        static func distance(_ old: UInt64, _ new: UInt64) -> UInt64 {
            new >= old ? new - old : old - new
        }
    }

    let current: SpaceLensSnapshot
    let previousDate: Date?
    let previousBytes: UInt64?
    let changes: [Change]
    let chart: [TreemapNode]
    let categories: [FileTypeCategory]
    static let chartLimit = 50

    init(_ current: SpaceLensSnapshot, previous: SpaceLensSnapshot?) {
        self.current = current
        let present = Set(current.nodes.map(\.fileTypeCategory))
        categories = FileTypeCategory.allCases.filter(present.contains)

        // Keep the chart bounded without pretending that item 51 onwards use
        // no space. The root URL (never a child) denotes the link to the list.
        var chart = Array(current.nodes.prefix(Self.chartLimit))
        let tail = current.nodes.dropFirst(Self.chartLimit)
        if !tail.isEmpty {
            let bytes = tail.reduce(into: UInt64.zero) { $0.addFileBytes($1.size) }
            let name = L10n.format("其余 \(tail.count) 项", "\(tail.count) other items")
            chart.append(TreemapNode(name: name, size: bytes, url: current.identity.root, isDirectory: false))
        }
        self.chart = chart

        guard !current.partial, let previous, !previous.partial,
              current.identity == previous.identity else {
            previousBytes = nil
            previousDate = nil
            changes = []
            return
        }
        previousBytes = previous.bytes
        previousDate = previous.date
        // Compare names within the same directory. A file replaced by a
        // directory can have the same path but a different URL trailing slash.
        var remaining = [String: TreemapNode](minimumCapacity: previous.nodes.count)
        for node in previous.nodes { remaining[node.url.lastPathComponent] = node }
        var changed: [Change] = []
        for node in current.nodes {
            let old = remaining.removeValue(forKey: node.url.lastPathComponent)
            if old?.size != node.size || old?.isDirectory != node.isDirectory {
                changed.append(Change(node: node, before: old?.size, after: node.size))
            }
        }
        for old in remaining.values {
            changed.append(Change(node: old, before: old.size, after: nil))
        }
        changes = changed.sorted {
            $0.magnitude == $1.magnitude ? $0.node.name < $1.node.name : $0.magnitude > $1.magnitude
        }
    }
}

/// Only completed scans can become baselines. Keep recent drill-downs without
/// retaining an unbounded tree when the user opens many different folders.
struct SpaceLensHistory {
    private var snapshots: [SpaceLensSnapshot] = []

    func previous(for root: URL) -> SpaceLensSnapshot? {
        snapshots.first { $0.identity.root == root }
    }

    mutating func remember(_ snapshot: SpaceLensSnapshot) {
        guard !snapshot.partial else { return }
        snapshots.removeAll { $0.identity.root == snapshot.identity.root }
        snapshots.insert(snapshot, at: 0)
        while snapshots.count > 1 &&
                (snapshots.count > 8 || snapshots.reduce(0, { $0 + $1.nodes.count }) > 50_000) {
            snapshots.removeLast()
        }
    }
}
