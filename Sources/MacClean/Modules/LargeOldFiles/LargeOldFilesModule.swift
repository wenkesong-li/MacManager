import Foundation
import MacCleanKit

/// Personal files are suggestions for manual review, never Smart Scan junk.
public struct LargeOldFilesModule: ScanModule {
    public let id = "large_old_files"
    public var name: String { L10n.tr("大文件与旧文件", "Large & Old Files", "Большие и старые файлы") }
    public let category = ModuleCategory.files
    public let includedInSmartScan = false

    private let sizeLimit: UInt64
    private let ageLimit: TimeInterval?

    public init(minSize: UInt64 = 50 * 1024 * 1024, minAge: TimeInterval? = nil) {
        sizeLimit = minSize
        ageLimit = minAge
    }

    /// Downloads has its own unlimited depth pass. Keep the two walks disjoint,
    /// and prune excluded trees before fetching metadata for any of their files.
    private func searchPlan(excluding paths: [String]) -> [ScanTarget] {
        let downloads = MCConstants.downloads
        let exclusions = paths.map { URL(filePath: $0, directoryHint: .isDirectory) }
        var plan = [ScanTarget(
            path: MCConstants.home, maxDepth: 5,
            minAge: ageLimit, minSize: sizeLimit,
            excludePatterns: ["Library", ".Trash", ".git", "node_modules"],
            excludedPaths: exclusions + [downloads]
        )]
        let path = downloads.path(percentEncoded: false)
        if !paths.contains(where: { PathExclusion.isInside(path, root: $0) }),
           (try? downloads.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false {
            plan.append(ScanTarget(
                path: downloads, minAge: ageLimit, minSize: sizeLimit,
                excludedPaths: exclusions
            ))
        }
        return plan
    }

    public func scan() async -> [ScanResult] {
        guard !Task.isCancelled else { return [] }
        let targets = searchPlan(excluding: FolderExclusionPreferences.paths)
        let matches = await TargetedScanner().scan(targets: targets)
        guard !Task.isCancelled else { return [] }

        // Re-read exclusions after the walk. Validate each candidate once even
        // if it will appear under both headings.
        let exclusions = FolderExclusionPreferences.paths
        var eligible = [FileItem]()
        for file in matches {
            guard !Task.isCancelled else { return [] }
            guard !file.isDirectory, !file.isSymlink, file.size >= sizeLimit,
                  CleanFilter.isActionable(file.url, excludedFolders: exclusions) else { continue }
            eligible.append(file)
        }
        let groups = Self.splitLargeAndOld(items: eligible, minSize: sizeLimit)
        guard !Task.isCancelled else { return [] }
        return Self.makeResults(large: groups.large, old: groups.old)
    }

    static func makeResults(large: [FileItem], old: [FileItem]) -> [ScanResult] {
        let groups: [(ScanCategory, [FileItem])] = [(.largeFiles, large), (.oldFiles, old)]
        return groups.compactMap { category, files in
            files.isEmpty ? nil : ScanResult(category: category, items: files, autoSelect: false)
        }
    }

    public static func splitLargeAndOld(
        items: [FileItem],
        minSize: UInt64,
        oldThreshold: TimeInterval = 180 * 24 * 3600,
        now: Date = Date()
    ) -> (large: [FileItem], old: [FileItem]) {
        let files = items.lazy.filter { !$0.isDirectory }
        let bySize = files.filter { $0.size >= minSize }.sorted { a, b in
            if a.size != b.size { return a.size > b.size }
            return a.url.absoluteString < b.url.absoluteString
        }
        let byAge = files.compactMap { file -> (date: Date, file: FileItem)? in
            guard let date = file.modificationDate, now.timeIntervalSince(date) > oldThreshold else { return nil }
            return (date, file)
        }.sorted { a, b in
            if a.date != b.date { return a.date < b.date }
            return a.file.url.absoluteString < b.file.url.absoluteString
        }
        return (bySize, byAge.map(\.file))
    }
}
