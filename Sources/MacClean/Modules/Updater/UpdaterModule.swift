import Foundation
import AppKit
import MacCleanKit

public struct UpdaterModule: ScanModule {
    public let id = "updater"
    public var name: String { L10n.tr("应用更新", "Updater", "Обновления") }
    public let category = ModuleCategory.applications

    public init() {}

    public func scan() async -> [ScanResult] {
        []
    }
}

// MARK: - App Update Checker

public actor AppUpdateChecker {
    enum Status: Int, CaseIterable {
        case available, failed, pending, manual, checked, system

        var title: String {
            switch self {
            case .available: L10n.tr("可更新", "Available")
            case .failed: L10n.tr("检查失败", "Failed")
            case .pending: L10n.tr("待检查", "Pending")
            case .manual: L10n.tr("手动检查", "Manual")
            case .checked: L10n.tr("未发现新版", "No newer version")
            case .system: L10n.tr("随系统更新", "System")
            }
        }
    }

    enum Source: Equatable {
        case system, store, sparkle, gitHub(String), homebrew(String), catalog(String), custom

        var title: String {
            switch self {
            case .system: "macOS"
            case .store: "App Store"
            case .sparkle: "Sparkle"
            case .gitHub(let repo): "GitHub · " + repo
            case .homebrew(let token): "Homebrew · " + token
            case .catalog(let token): L10n.tr("版本参考", "Cask reference") + " · " + token
            case .custom: L10n.tr("应用内检查", "In-app updates")
            }
        }
    }

    public struct AppUpdate: Identifiable, Sendable {
        public var id: UUID { app.id }
        public let app: AppInfo
        public var currentVersion: String { app.version ?? "—" }
        public var availableVersion: String?
        public var downloadURL: URL?
        public var updateSize: UInt64? { nil }
        public var hasUpdate: Bool { status == .available }
        var status: Status
        var source: Source

        var canConfigure: Bool {
            source != .system && source != .store && app.bundleIdentifier != MCConstants.bundleIdentifier
        }
        var revealOnly: Bool {
            source == .custom && (app.name.localizedCaseInsensitiveContains("uninstall") || app.name.contains("卸载"))
        }
        static func initial(_ app: AppInfo) -> Self {
            if app.path.path.hasPrefix("/System/") || app.bundleIdentifier == "com.apple.Safari" {
                return Self(app: app, status: .system, source: .system)
            }
            if UpdaterActions.isMacAppStoreApp(at: app.path) {
                return Self(app: app, status: .pending, source: .store)
            }
            if let repo = UpdaterActions.repository(for: app) ?? UpdaterActions.releaseRepositories[app.bundleIdentifier] {
                return Self(app: app, status: .pending, source: .gitHub(repo))
            }
            return Self(app: app, status: .pending, source: .custom)
        }
    }

    public init() {}

    public func checkForUpdates(apps: [AppInfo]) async -> [AppUpdate] {
        let initial = apps.map(AppUpdate.initial)
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.timeoutIntervalForRequest = 12
        config.timeoutIntervalForResource = 30
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }

        async let store = UpdateCatalog.storeVersions(initial.filter { $0.source == .store }.map(\.app), session: session)
        async let casks = UpdateCatalog.casks(initial.filter { $0.source == .custom }.map(\.app), session: session)
        var results = await withTaskGroup(of: AppUpdate.self, returning: [AppUpdate].self) { group in
            var rows: [AppUpdate] = []
            var pending = 0
            for row in initial where row.source != .store {
                if Task.isCancelled { break }
                if row.status == .system { rows.append(row); continue }
                if pending >= 6, let next = await group.next() {
                    rows.append(next)
                    pending -= 1
                }
                group.addTask { await Self.directCheck(row, session: session) }
                pending += 1
            }
            for await row in group { rows.append(row) }
            return rows
        }
        let storeVersions = await store
        for row in initial where row.source == .store {
            results.append(Self.compare(row, version: storeVersions?[row.app.bundleIdentifier], failed: storeVersions == nil))
        }
        let catalog = await casks
        for index in results.indices {
            var row = results[index]
            guard row.source == .custom || row.source == .sparkle else { continue }
            if let entry = catalog?[row.app.path], row.source == .custom || entry.managed || row.status == .failed {
                // Keep the app's own feed over an indirect match. Homebrew
                // installs must track the version that brew can actually offer.
                // Cask versions can include a build or content hash after a comma.
                let version = entry.version.components(separatedBy: ",").first
                row.source = entry.managed ? .homebrew(entry.token) : .catalog(entry.token)
                row.downloadURL = entry.homepage.flatMap { UpdaterActions.isSafeDownloadURL($0) ? $0 : nil }
                row = Self.compare(row, version: version)
            } else if row.source == .custom {
                row.status = catalog == nil ? .failed : .manual
            }
            results[index] = row
        }
        return results.sorted {
            if $0.status != $1.status { return $0.status.rawValue < $1.status.rawValue }
            return $0.app.name.localizedStandardCompare($1.app.name) == .orderedAscending
        }
    }

    private static func compare(_ initial: AppUpdate, version: String?, failed: Bool = false) -> AppUpdate {
        var row = initial
        row.status = failed ? .failed : .manual
        guard let version, let installed = row.app.version,
              let order = ApplicationVersion.compare(version, installed: installed,
                                                     build: metadata(row.app)?["CFBundleVersion"] as? String)
        else { return row }
        row.availableVersion = version
        row.status = order == .orderedDescending ? .available : .checked
        return row
    }

    private static func metadata(_ app: AppInfo) -> [String: Any]? {
        guard let data = try? Data(contentsOf: app.path.appending(path: "Contents/Info.plist")) else { return nil }
        return try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
    }

    private static func directCheck(_ initial: AppUpdate, session: URLSession) async -> AppUpdate {
        var row = initial
        row.status = .failed
        if case .gitHub(let repo) = row.source {
            // The official latest-release link redirects to its tag. A HEAD
            // request needs neither a GitHub API token nor the release body.
            let url = URL(string: "https://github.com/")!.appendingPathComponent(repo + "/releases/latest")
            var request = URLRequest(url: url)
            request.httpMethod = "HEAD"
            guard let (_, response) = try? await session.data(for: request),
                  (response as? HTTPURLResponse)?.statusCode == 200, let release = response.url,
                  release.host == "github.com", UpdaterActions.isSafeDownloadURL(release),
                  release.path.lowercased().hasPrefix("/" + repo.lowercased() + "/releases/tag/"),
                  release.pathComponents.count == 6 else { return row }
            row.downloadURL = release
            var version = release.lastPathComponent
            if version.hasPrefix("v") { version.removeFirst() }
            return compare(row, version: version)
        }
        guard let text = metadata(row.app)?["SUFeedURL"] as? String else { return initial }
        row.source = .sparkle
        guard let feed = URL(string: text), UpdaterActions.isAcceptableFeedURL(feed),
              let bytes = try? await UpdateCatalog.fetch(feed, session: session) else { return row }
        let (version, link) = AppcastParser().parseLatestItem(from: bytes)
        guard version != nil else { return row }
        row.downloadURL = link.flatMap { UpdaterActions.isSafeDownloadURL($0) ? $0 : nil }
        return compare(row, version: version)
    }
}

// MARK: - Updater Actions

/// What the "Update" button does, chosen by how the app was installed.
public enum UpdaterRoute: Equatable {
    case appStore
    case download(URL)
    case launchApp(URL)
}

public enum UpdaterActions {
    /// Offer an update only when the appcast's version is genuinely NEWER than
    /// what's installed. Using `!=` here offered downgrades whenever the feed
    /// version merely differed (issue #105: AppCleaner 3.6.8 -> 3.4).
    public static func hasUpdate(current: String, available: String?) -> Bool {
        guard let available else { return false }
        return ApplicationVersion.compare(available, installed: current, build: nil) == .orderedDescending
    }

    /// Sparkle feeds must be fetched over TLS; an http feed is trivially
    /// MITM-able into pointing the user at a malicious download.
    public static func isAcceptableFeedURL(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "https" && url.host != nil && url.user == nil && url.password == nil
    }

    /// The download URL parsed from a third-party appcast is opened in the
    /// user's browser; restrict it to https so a tampered feed can't hand
    /// the browser a file://, ftp://, or custom-scheme target.
    public static func isSafeDownloadURL(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "https" && url.host != nil && url.user == nil && url.password == nil
    }

    public static func route(isMacAppStore: Bool, downloadURL: URL?, appPath: URL) -> UpdaterRoute {
        if isMacAppStore { return .appStore }
        if let downloadURL { return .download(downloadURL) }
        return .launchApp(appPath)
    }

    /// A Mac App Store app ships a receipt at Contents/_MASReceipt/receipt.
    public static func isMacAppStoreApp(at appPath: URL) -> Bool {
        FileManager.default.fileExists(
            atPath: appPath.appending(path: "Contents/_MASReceipt/receipt").path(percentEncoded: false))
    }

    // Public Mac releases mapped by exact bundle identifier only. A manually
    // saved source takes priority, and arbitrary local names never go to GitHub.
    static let releaseRepositories = [
        MCConstants.bundleIdentifier: "wenkesong-li/MacManager",
        "com.netcatty.app": "binaricat/Netcatty",
        "com.peazip.peazip": "peazip/PeaZip",
        "io.github.rmvdesi.obsidian-prism": "RMvdesi/obsidian-prism",
        "guyue.RightClickAssistant": "guyue55/MacRightClick"
    ]

    static func repositoryKey(_ app: AppInfo) -> String {
        "updateRepository:" + app.bundleIdentifier + ":" + app.path.path
    }

    static func repository(for app: AppInfo) -> String? {
        guard app.bundleIdentifier != MCConstants.bundleIdentifier else { return nil }
        return UserDefaults.standard.string(forKey: repositoryKey(app)).flatMap(repositoryName)
    }

    static func repositoryName(_ input: String) -> String? {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if let url = URL(string: text), url.host == "github.com", isAcceptableFeedURL(url) {
            text = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        }
        if text.hasSuffix(".git") { text.removeLast(4) }
        let pattern = #"^[a-zA-Z0-9][a-zA-Z0-9-]*/[a-zA-Z0-9_][a-zA-Z0-9._-]*$"#
        return text.range(of: pattern, options: .regularExpression) != nil ? text : nil
    }

    @MainActor
    public static func perform(_ update: AppUpdateChecker.AppUpdate) async -> Bool {
        if update.revealOnly {
            NSWorkspace.shared.activateFileViewerSelecting([update.app.path])
            return true
        }
        if update.source == .system {
            return NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Software-Update-Settings.extension")!)
        }
        if case .homebrew(let token) = update.source {
            NSPasteboard.general.clearContents()
            return NSPasteboard.general.setString("brew upgrade --cask " + token, forType: .string)
        }
        let download = update.source == .sparkle && !update.hasUpdate ? nil : update.downloadURL
        switch route(isMacAppStore: update.source == .store, downloadURL: download, appPath: update.app.path) {
        case .appStore:
            return NSWorkspace.shared.open(URL(string: "macappstore://showUpdatesPage")!)
        case .download(let url):
            return isSafeDownloadURL(url) && NSWorkspace.shared.open(url)
        case .launchApp(let appURL):
            return (try? await NSWorkspace.shared.openApplication(at: appURL, configuration: .init())) != nil
        }
    }
}
