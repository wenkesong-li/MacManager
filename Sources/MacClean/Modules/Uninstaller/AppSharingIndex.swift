import Foundation
import MacCleanKit

/// Index the unfiltered application inventory once per refresh. Checking a
/// selection must not walk the Library again for every other installation.
struct AppSharingIndex: Sendable {
    private var owners: [String: [AppInfo]] = [:]
    private let level: AppMatching.MatchLevel

    init(apps: [AppInfo], level: AppMatching.MatchLevel = .versionStripped) {
        self.level = level
        let identifiers = Set(apps.map { $0.bundleIdentifier.lowercased() })
        for app in apps {
            var tokens = AppMatching.generatePatterns(for: app, maxLevel: level)
            // The stable ID can also match a separately installed channel's
            // longer ID. Only index a base when that exact app is present.
            let parts = app.bundleIdentifier.lowercased().split(separator: ".")
            if parts.count > 3 {
                let base = parts.dropLast().joined(separator: ".")
                if identifiers.contains(base) { tokens.insert(base) }
            }
            for token in tokens {
                owners[token, default: []].append(app)
            }
        }
    }

    func sharedFiles(for app: AppInfo, files: [FileItem]) -> [URL: [AppInfo]] {
        guard !files.isEmpty else { return [:] }
        var peers: [AppInfo: Set<String>] = [:]
        for token in AppMatching.generatePatterns(for: app, maxLevel: level) {
            for other in owners[token] ?? [] where other.path != app.path {
                peers[other, default: []].insert(token)
            }
        }
        guard !peers.isEmpty else { return [:] }

        let identifier = app.bundleIdentifier.lowercased()
        let exact = AppMatching.generatePatterns(for: app, maxLevel: .appDirName)
        var result: [URL: [AppInfo]] = [:]
        for file in files {
            guard !Task.isCancelled else { return [:] }
            // An explicit, version-specific identifier is stronger than a
            // common display name, e.g. an app's stable and beta channels.
            let byIdentifier = !identifier.isEmpty && AppMatching.filenameMatches(file.name, patterns: [identifier])
            let byName = AppMatching.filenameMatches(file.name, patterns: exact)
            let matches = peers.compactMap { other, common -> AppInfo? in
                let peerID = other.bundleIdentifier.lowercased()
                if !peerID.isEmpty, (!byIdentifier || peerID.count >= identifier.count),
                   AppMatching.filenameMatches(file.name, patterns: [peerID]) { return other }
                if byIdentifier { return nil }
                let patterns = byName ? common.intersection(exact) : common
                return AppMatching.filenameMatches(file.name, patterns: patterns) ? other : nil
            }
            if !matches.isEmpty {
                result[file.url] = matches.sorted { $0.path.path < $1.path.path }
            }
        }
        return result
    }
}

extension AppDiscovery {
    func uninstallInventory(level: AppMatching.MatchLevel) -> (apps: [AppInfo], sharing: AppSharingIndex) {
        let apps = discoverApps()
        return (apps, AppSharingIndex(apps: apps, level: level))
    }
}
