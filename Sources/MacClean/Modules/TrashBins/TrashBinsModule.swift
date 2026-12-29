import Foundation
import Darwin
import MacCleanKit

public struct TrashBinsModule: ScanModule {
    public let id = "trash_bins"
    public var name: String { L10n.tr("废纸篓", "Trash Bins", "Корзины") }
    public let category = ModuleCategory.cleanup

    public init() {}

    public func scan() async -> [ScanResult] {
        await scanReportingPermissions().results
    }

    public func scanReportingPermissions() async -> (results: [ScanResult], permissionDenied: Bool) {
        guard !Task.isCancelled else { return ([], false) }
        let excluded = FolderExclusionPreferences.paths
        let omissions = excluded.map { URL(filePath: $0, directoryHint: .isDirectory) }
        var roots = Set<URL>()
        var denied = false
        func include(_ folder: URL) {
            let path = folder.path(percentEncoded: false)
            guard !excluded.contains(where: { PathExclusion.isInside(path, root: $0) }) else { return }
            var info = stat()
            guard lstat(path, &info) == 0 else {
                if errno == EPERM || errno == EACCES { denied = true }
                return
            }
            if info.st_mode & S_IFMT == S_IFDIR { roots.insert(folder.standardizedFileURL) }
        }

        include(MCConstants.userTrash)
        let volumes = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: [.volumeIsLocalKey], options: .skipHiddenVolumes
        ) ?? []
        for volume in volumes {
            guard !Task.isCancelled else { return ([], false) }
            guard volume.path != "/",
                  (try? volume.resourceValues(forKeys: [.volumeIsLocalKey]).volumeIsLocal) != false else { continue }
            // An external trash root is shared by every user. Never return
            // another user's files or the per-user directory itself.
            let parent = volume.appending(path: ".Trashes", directoryHint: .isDirectory)
            var info = stat()
            guard lstat(parent.path(percentEncoded: false), &info) == 0,
                  info.st_mode & S_IFMT == S_IFDIR else { continue }
            include(parent.appending(path: String(getuid()), directoryHint: .isDirectory))
        }
        let jobs = roots.map { ScanTarget(path: $0, excludedPaths: omissions) }
        let report = await TargetedScanner().scanReportingPermissions(targets: jobs)
        guard !Task.isCancelled else { return ([], false) }
        let trash = ScanResult(category: .trashBins, items: report.items)
        return ([trash].filteringUncleanable().filter { !$0.items.isEmpty }, denied || report.permissionDenied)
    }
}
