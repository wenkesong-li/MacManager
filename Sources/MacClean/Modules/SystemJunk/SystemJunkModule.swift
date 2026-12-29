import Foundation
import AppKit
import MacCleanKit

public struct SystemJunkModule: ScanModule {
    public let id = "system_junk"
    public var name: String { L10n.tr("系统垃圾", "System Junk", "Системный мусор") }
    public let category = ModuleCategory.cleanup

    public init() {}

    public static let allCategories: [any JunkCategory] = [
        UserCacheCategory(), SystemCacheCategory(), UserLogCategory(), SystemLogCategory(),
        LanguageFilesCategory(), BrokenPreferencesCategory(), BrokenLoginItemsCategory(),
        DocumentVersionsCategory(), BrokenDownloadsCategory(), IOSDeviceBackupsCategory(),
        OldUpdatesCategory(), UniversalBinariesCategory(), XcodeJunkCategory(), DeletedUsersCategory(),
        UnusedDiskImagesCategory(), IncompleteDownloadsCategory(), AppLeftoversCategory(),
        PackageManagerCachesCategory(), IDECachesCategory(), AIToolCachesCategory(), ClipboardArchivesCategory()
    ]

    public func scan() async -> [ScanResult] {
        await scanReportingPermissions().results
    }

    public func scanReportingPermissions(
        categories: [any JunkCategory] = Self.allCategories
    ) async -> (results: [ScanResult], permissionDeniedPaths: [URL]) {
        await collect(categories, report: nil)
    }

    struct Progress: Sendable {
        let category: ScanCategory
        let completed: Int
        let total: Int
        let uniqueFiles: Int
    }

    /// Every category runs once. Bound concurrent directory walks and emit a
    /// progress update only after the corresponding worker actually returns.
    func collect(
        _ categories: [any JunkCategory],
        report: (@MainActor @Sendable (Progress) -> Void)?
    ) async -> (results: [ScanResult], permissionDeniedPaths: [URL]) {
        await withTaskGroup(of: (ScanCategory, ScanOutcome).self) { jobs in
            var pending = categories.makeIterator()
            for _ in 0..<min(4, categories.count) {
                if let job = pending.next() { jobs.addTask { await Self.inspect(job) } }
            }

            var rows: [ScanResult] = []
            var denied = Set<URL>()
            var seen = Set<URL>()
            var completed = 0
            for await (category, outcome) in jobs {
                guard !Task.isCancelled else {
                    jobs.cancelAll()
                    return ([], [])
                }
                if let job = pending.next() { jobs.addTask { await Self.inspect(job) } }
                denied.formUnion(outcome.permissionDeniedPaths)
                if !outcome.items.isEmpty {
                    rows.append(ScanResult(category: category, items: outcome.items, autoSelect: category.autoSelect))
                }
                if let report {
                    completed += 1
                    seen.formUnion(outcome.items.lazy.map(\.url))
                    await report(Progress(category: category, completed: completed, total: categories.count,
                                          uniqueFiles: seen.count))
                }
            }

            guard !Task.isCancelled else { return ([], []) }
            // Keep category memberships for review policy, but compute each
            // group's sort key only once, regardless of how many files it has.
            let ordered = rows.filteringUncleanable()
                .filter { !$0.items.isEmpty }
                .map { (group: $0, size: $0.totalSize) }
                .sorted {
                    if $0.size != $1.size { return $0.size > $1.size }
                    return $0.group.category.rawValue < $1.group.category.rawValue
                }
            return (ordered.map(\.group), denied.sorted { $0.path < $1.path })
        }
    }

    private static func inspect(_ job: any JunkCategory) async -> (ScanCategory, ScanOutcome) {
        let category = job.scanCategory
        guard !Task.isCancelled else { return (category, ScanOutcome(items: [])) }
        switch category {
        case .universalBinaries:
            return (category, ScanOutcome(items: UniversalBinariesScanner.scanAllApplicationsDirectories()))
        case .appLeftovers:
            return (category, ScanOutcome(items: AppLeftoversScanner.scan()))
        case .deletedUsers:
            return (category, ScanOutcome(items: DeletedUsersScanner.scanForDeletedUserFolders()))
        default:
            let outcome = await TargetedScanner().scanReportingPermissions(targets: job.targets)
            guard !Task.isCancelled else { return (category, ScanOutcome(items: [])) }
            return (category, ScanOutcome(items: refine(outcome.items, for: job),
                                          permissionDeniedPaths: outcome.permissionDeniedPaths))
        }
    }

    private static func refine(_ matches: [FileItem], for job: any JunkCategory) -> [FileItem] {
        switch job {
        case let prefs as BrokenPreferencesCategory:
            return prefs.filterBroken(
                matches, loadData: { try? Data(contentsOf: $0) },
                appExistsForBundleID: { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil }
            )
        case let launch as BrokenLoginItemsCategory:
            return launch.filterBroken(
                matches, loadData: { try? Data(contentsOf: $0) },
                fileExists: { FileManager.default.fileExists(atPath: $0) },
                appExistsForBundleID: { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil }
            )
        case let clipboard as ClipboardArchivesCategory:
            return clipboard.filterArchives(matches)
        case let packages as PackageManagerCachesCategory:
            return matches + PnpmStoreScanner.scan(roots: packages.pnpmStoreRoots)
        default:
            return matches
        }
    }
}
