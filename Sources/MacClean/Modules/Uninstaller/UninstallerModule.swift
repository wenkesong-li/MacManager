import Foundation
import MacCleanKit

public struct UninstallerModule: ScanModule {
    public let id = "uninstaller"
    public var name: String { L10n.tr("卸载器", "Uninstaller", "Удаление приложений") }
    public let category = ModuleCategory.applications

    public init() {}

    public func scan() async -> [ScanResult] {
        // The uninstaller doesn't produce traditional scan results.
        // It provides an app list with associated files.
        []
    }
}

/// Keep the inventory walk separate from eligibility for uninstall. The updater,
/// extension catalog and orphan scanner also need a record of linked installs.
public actor AppDiscovery {
    public init() {}

    public func discoverApps() -> [AppInfo] {
        let roots = [URL(filePath: "/Applications"), MCConstants.home.appending(path: "Applications")]
        var indexed = Set<URL>()
        var applications: [AppInfo] = []
        for root in roots {
            for bundle in Self.appBundles(in: root) {
                guard !Task.isCancelled else { return [] }
                guard indexed.insert(bundle.standardizedFileURL).inserted,
                      let info = Self.describe(bundle) else { continue }
                applications.append(info)
            }
        }
        guard !Task.isCancelled else { return [] }
        return applications.sorted {
            let a = $0.name.lowercased(), b = $1.name.lowercased()
            return a == b ? $0.path.path < $1.path.path : a < b
        }
    }

    static func appBundles(in dir: URL, maxDepth: Int = 4, fileManager: FileManager = .default) -> [URL] {
        guard maxDepth > 0, let entries = fileManager.enumerator(
            at: dir, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
            options: [.skipsPackageDescendants, .skipsHiddenFiles]
        ) else { return [] }
        var bundles: [URL] = []
        while let candidate = entries.nextObject() as? URL {
            let app = candidate.pathExtension.lowercased() == "app"
            if app || entries.level >= maxDepth { entries.skipDescendants() }
            if app { bundles.append(candidate) }
        }
        return bundles
    }

    private static func describe(_ bundle: URL) -> AppInfo? {
        guard let values = try? bundle.resourceValues(forKeys: [
            .isSymbolicLinkKey, .isDirectoryKey, .contentAccessDateKey
        ]), values.isDirectory == true, values.isSymbolicLink == false else { return nil }

        let manifest = bundle.appending(path: "Contents/Info.plist")
        guard manifest.resolvingSymlinksInPath().path.hasPrefix(bundle.resolvingSymlinksInPath().path + "/"),
              let contents = try? Data(contentsOf: manifest),
              let info = try? PropertyListSerialization.propertyList(from: contents, format: nil) as? [String: Any]
        else { return nil }

        func text(_ key: String) -> String? {
            guard let value = info[key] as? String else { return nil }
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }

        let identifier = text("CFBundleIdentifier") ?? ""
        let name = text("CFBundleName") ?? text("CFBundleDisplayName") ?? bundle.deletingPathExtension().lastPathComponent
        return AppInfo(
            bundleIdentifier: identifier, name: name, path: bundle,
            version: text("CFBundleShortVersionString"),
            size: Footprint.bytes(under: bundle, options: .skipsHiddenFiles),
            lastOpened: values.contentAccessDate,
            isAppleApp: identifier.lowercased().hasPrefix("com.apple.")
        )
    }
}

public struct AppPathFinder: Sendable {
    public typealias MatchLevel = AppMatching.MatchLevel
    public let maxLevel: MatchLevel

    public init(maxLevel: MatchLevel = .versionStripped) { self.maxLevel = maxLevel }

    public func findAssociatedFiles(for app: AppInfo) -> [FileItem] {
        let tokens = AppMatching.generatePatterns(for: app, maxLevel: maxLevel)
        guard !tokens.isEmpty else { return [] }
        let exclusions = FolderExclusionPreferences.paths
        let launchRoots = [MCConstants.systemLaunchDaemons, MCConstants.systemLaunchAgents]
        let userRoots = AppMatching.librarySubdirectories.map { MCConstants.userLibrary.appending(path: $0) }
        let keys: Set<URLResourceKey> = [
            .isDirectoryKey, .isSymbolicLinkKey, .contentModificationDateKey,
            .totalFileAllocatedSizeKey, .fileSizeKey
        ]
        var files: [FileItem] = []
        for root in userRoots + launchRoots {
            guard !Task.isCancelled else { return [] }
            let system = launchRoots.contains(root)
            guard !PathExclusion.isExcluded(root, by: exclusions),
                  (try? root.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false,
                  let children = try? FileManager.default.contentsOfDirectory(
                    at: root, includingPropertiesForKeys: Array(keys)
                  ) else { continue }
            for url in children {
                guard !Task.isCancelled else { return [] }
                let name = url.lastPathComponent
                let suffix = url.pathExtension.lowercased()
                guard suffix != "app", !system || suffix == "plist",
                      !name.lowercased().hasPrefix("com.apple.") || app.isAppleApp,
                      AppMatching.filenameMatches(name, patterns: tokens),
                      !PathExclusion.isExcluded(url, by: exclusions),
                      let metadata = try? url.resourceValues(forKeys: keys),
                      metadata.isSymbolicLink == false else { continue }
                // System launch jobs need a matching bundle identifier. A display
                // name alone is too weak to associate them with a particular app.
                if system && !AppMatching.filenameMatches(name, patterns: [app.bundleIdentifier]) { continue }
                let folder = metadata.isDirectory == true
                let size = folder
                    ? Footprint.bytes(under: url, options: [])
                    : UInt64(clamping: metadata.totalFileAllocatedSize ?? metadata.fileSize ?? 0)
                files.append(FileItem(url: url, name: name, size: size, allocatedSize: size,
                                      isDirectory: folder, modificationDate: metadata.contentModificationDate))
            }
        }
        return Task.isCancelled ? [] : files
    }
}

private enum Footprint {
    static func bytes(under folder: URL, options: FileManager.DirectoryEnumerationOptions) -> UInt64 {
        let keys: Set<URLResourceKey> = [.linkCountKey, .totalFileAllocatedSizeKey]
        guard let files = FileManager.default.enumerator(
            at: folder, includingPropertiesForKeys: Array(keys), options: options
        ) else { return 0 }
        var links = HardLinkTracker()
        var bytes: UInt64 = 0
        while !Task.isCancelled, let file = files.nextObject() as? URL {
            guard let details = try? file.resourceValues(forKeys: keys),
                  links.shouldCount(file, linkCount: details.linkCount) else { continue }
            let sum = bytes.addingReportingOverflow(UInt64(clamping: details.totalFileAllocatedSize ?? 0))
            bytes = sum.overflow ? .max : sum.partialValue
        }
        return bytes
    }
}
