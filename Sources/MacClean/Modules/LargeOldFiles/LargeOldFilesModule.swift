import Darwin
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
    private func searchPlan(home: URL, downloads: URL, excluding paths: [String]) -> [ScanTarget] {
        let exclusions = paths.map { URL(filePath: $0, directoryHint: .isDirectory) }
        var plan = [ScanTarget(
            path: home, maxDepth: 5,
            minAge: ageLimit, minSize: sizeLimit,
            excludePatterns: ["Library", ".Trash", ".git", "node_modules"],
            skipHiddenDirectories: true,
            excludedPaths: exclusions + [downloads]
        )]
        let path = downloads.path
        var directory = stat()
        // Do not silently drop TCC-denied roots. Let the scanner report them.
        if !paths.contains(where: { PathExclusion.isInside(path, root: $0) }),
           lstat(path, &directory) != 0 || directory.st_mode & S_IFMT == S_IFDIR {
            plan.append(ScanTarget(
                path: downloads, minAge: ageLimit, minSize: sizeLimit,
                skipHiddenDirectories: true, excludedPaths: exclusions
            ))
        }
        return plan
    }

    public func scan() async -> [ScanResult] {
        await scanReportingPermissions().results
    }

    func scanReportingPermissions(home: URL = MCConstants.home, downloads: URL = MCConstants.downloads)
        async -> (results: [ScanResult], permissionDeniedPaths: [URL]) {
        guard !Task.isCancelled else { return ([], []) }
        let targets = searchPlan(home: home, downloads: downloads, excluding: FolderExclusionPreferences.paths)
        let outcome = await TargetedScanner().scanReportingPermissions(targets: targets)
        guard !Task.isCancelled else { return ([], []) }

        // Re-read exclusions after the walk. Validate each candidate once even
        // if it will appear under both headings.
        let exclusions = FolderExclusionPreferences.paths
        var eligible = [FileItem]()
        for file in outcome.items {
            guard !Task.isCancelled else { return ([], []) }
            guard file.size >= sizeLimit, Self.isEligible(file),
                  CleanFilter.isActionable(file.url, excludedFolders: exclusions) else { continue }
            eligible.append(file)
        }
        let groups = Self.splitLargeAndOld(items: eligible, minSize: sizeLimit)
        guard !Task.isCancelled else { return ([], []) }
        return (Self.makeResults(large: groups.large, old: groups.old), outcome.permissionDeniedPaths)
    }

    private static func isEligible(_ file: FileItem) -> Bool {
        guard !file.isDirectory, !file.isPackage, !file.isSymlink, file.inode != 0,
              let info = DownloadInventory.eligibleInfo(file.url) else { return false }
        return info.st_dev == file.deviceID && info.st_ino == file.inode
    }

    /// Scan results can outlive a tab switch. Make a fresh URL to avoid
    /// cached resource values and use the scanner's size (including forks).
    static func isCurrent(_ file: FileItem) -> Bool {
        guard isEligible(file), file.modificationDate != nil,
              let current = TargetedScanner.fileItem(at: URL(filePath: file.url.path, directoryHint: .notDirectory))
        else { return false }
        return current.inode == file.inode && current.deviceID == file.deviceID
            && current.size == file.size && current.modificationDate == file.modificationDate
            && current.creationDate == file.creationDate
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
