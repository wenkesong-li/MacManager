import Foundation
import Darwin

/// Short-lived preflight for displaying scan results. The actual cleanup
/// operation must still revalidate its target, permissions and exclusions.
public enum CleanFilter {
    private struct Preflight {
        let exclusions: [String]
        private var lastParent: String?
        private var lastWritable = false

        init(_ folders: [String]) {
            exclusions = folders
        }

        mutating func accepts(_ url: URL) -> Bool {
            guard url.isFileURL else { return false }
            let path = url.path(percentEncoded: false)
            guard path.hasPrefix("/"), path != "/", !path.utf8.contains(0),
                  !PathExclusion.isExcluded(path: path, by: exclusions) else { return false }

            // Consecutive siblings share the directory lookup. Do not cache
            // paths across scans, or use a parent result for the child itself.
            let parent = (path as NSString).deletingLastPathComponent
            if parent != lastParent {
                lastParent = parent
                lastWritable = Darwin.access(parent, W_OK | X_OK) == 0
            }
            guard lastWritable else { return false }

            var directory = ObjCBool(false)
            guard FileManager.default.fileExists(atPath: path, isDirectory: &directory) else { return false }
            return !directory.boolValue || Darwin.access(path, W_OK | X_OK) == 0
        }
    }

    public static func isCleanableByCurrentProcess(_ url: URL) -> Bool {
        isActionable(url, excludedFolders: [])
    }

    public static func isActionable(
        _ url: URL, excludedFolders: [String] = FolderExclusionPreferences.paths
    ) -> Bool {
        var check = Preflight(excludedFolders)
        return check.accepts(url)
    }

    fileprivate static func filter(_ results: [ScanResult], excluding folders: [String]) -> [ScanResult] {
        var check = Preflight(folders)
        return results.map { input in
            var output = input
            output.items = input.items.filter { check.accepts($0.url) }
            return output
        }
    }
}

public extension Array where Element == ScanResult {
    func filteringUncleanable(
        excludedFolders: [String] = FolderExclusionPreferences.paths
    ) -> [ScanResult] {
        CleanFilter.filter(self, excluding: excludedFolders)
    }

    /// A file that is both old and large contributes only its first estimate.
    func selectedSize(_ selected: Set<URL>) -> UInt64 {
        guard !selected.isEmpty else { return 0 }
        var remaining = selected
        var bytes: UInt64 = 0
        for section in self {
            for item in section.items where remaining.remove(item.url) != nil {
                bytes.addFileBytes(item.size)
                if remaining.isEmpty { return bytes }
            }
        }
        return bytes
    }
}
