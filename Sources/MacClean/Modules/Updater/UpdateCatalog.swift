import Foundation
import MacCleanKit

/// Fetch the public catalogue once. No names, paths or identifiers from this Mac
/// are sent to Homebrew. A Caskroom link is authoritative even for beta channels.
enum UpdateCatalog {
    struct Entry: Sendable {
        let token: String
        let version: String
        let homepage: URL?
        let managed: Bool
    }

    static func fetch(_ url: URL, session: URLSession) async throws -> Data {
        let (bytes, response) = try await session.data(from: url)
        guard let response = response as? HTTPURLResponse, response.statusCode == 200,
              let final = response.url, UpdaterActions.isAcceptableFeedURL(final)
        else { throw URLError(.badServerResponse) }
        return bytes
    }

    static func storeVersions(_ apps: [AppInfo], session: URLSession) async -> [String: String]? {
        let ids = Set(apps.map(\.bundleIdentifier).filter { !$0.isEmpty }).sorted()
        var versions: [String: String] = [:]
        let country = Locale.current.region?.identifier ?? "US"
        struct Response: Decodable {
            struct Item: Decodable { let bundleId: String; let kind: String; let version: String }
            let results: [Item]
        }
        // Batch only Mac App Store identifiers, never receipt data.
        for start in stride(from: 0, to: ids.count, by: 20) {
            let chunk = ids[start..<min(start + 20, ids.count)]
            let endpoint = URL(string: "https://itunes.apple.com/lookup")!.appending(queryItems: [
                URLQueryItem(name: "bundleId", value: chunk.joined(separator: ",")),
                URLQueryItem(name: "entity", value: "macSoftware"),
                URLQueryItem(name: "country", value: country)
            ])
            guard !Task.isCancelled, let data = try? await fetch(endpoint, session: session),
                  let response = try? JSONDecoder().decode(Response.self, from: data)
            else { return nil }
            for result in response.results where result.kind == "mac-software" && chunk.contains(result.bundleId) {
                versions[result.bundleId] = result.version
            }
        }
        return versions
    }

    static func casks(_ apps: [AppInfo], session: URLSession) async -> [URL: Entry]? {
        guard !apps.isEmpty else { return [:] }
        let url = URL(string: "https://formulae.brew.sh/api/cask.json")!
        guard let data = try? await fetch(url, session: session), !Task.isCancelled,
              let rows = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
              !rows.isEmpty else { return nil }
        let managed = caskroomLinks()
        let paths = Dictionary(apps.map { ($0.path.path, $0.path) }, uniquingKeysWith: { first, _ in first })
        let names = Dictionary(grouping: apps) { $0.path.lastPathComponent.lowercased() }
        let ids = Dictionary(grouping: apps, by: \.bundleIdentifier)
        var matches: [URL: [Entry]] = [:]
        for row in rows {
            guard !Task.isCancelled else { return nil }
            guard let token = row["token"] as? String, let version = row["version"] as? String,
                  let artifacts = row["artifacts"] as? [[String: Any]],
                  (row["disabled"] as? Bool) != true else { continue }
            let homepage = (row["homepage"] as? String).flatMap(URL.init(string:))
            if let managedPath = managed[token], let path = paths[managedPath.path] {
                matches[path] = [Entry(token: token, version: version, homepage: homepage, managed: true)]
                continue
            }
            // Never promote a stable application to a nightly, preview or versioned cask.
            guard !token.contains("@") else { continue }
            let appNames = artifacts.compactMap { artifact -> String? in
                guard let app = (artifact["app"] as? [Any])?.first as? String else { return nil }
                return (app as NSString).lastPathComponent.lowercased()
            }
            let packages = artifacts.contains { $0["pkg"] != nil }
            guard packages || appNames.contains(where: { names[$0] != nil }) else { continue }
            let quit = artifacts.flatMap { $0["uninstall"] as? [[String: Any]] ?? [] }
                .flatMap { strings($0["quit"]) }
            // Require exact bundle evidence in addition to the app filename.
            // Installer packages lack an app artifact, so only a quit ID counts.
            let trash = artifacts.flatMap { $0["zap"] as? [[String: Any]] ?? [] }
                .flatMap { strings($0["trash"]) }
                .map { ($0 as NSString).lastPathComponent }
            let candidates = appNames.isEmpty && packages
                ? quit.flatMap { ids[$0] ?? [] } : appNames.flatMap { names[$0] ?? [] }
            for app in candidates {
                let id = app.bundleIdentifier
                guard !id.isEmpty, quit.contains(id) || (quit.isEmpty && (trash.contains(id) || trash.contains(id + ".plist"))) else { continue }
                matches[app.path, default: []].append(Entry(token: token, version: version, homepage: homepage, managed: false))
            }
        }
        return matches.compactMapValues { options in
            options.first(where: \.managed) ?? (options.count == 1 ? options.first : nil)
        }
    }

    private static func strings(_ value: Any?) -> [String] {
        if let text = value as? String { return [text] }
        return value as? [String] ?? []
    }

    private static func caskroomLinks() -> [String: URL] {
        let fm = FileManager.default
        func children(_ folder: URL) -> [URL] {
            (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        }
        var links = [String: URL]()
        for root in ["/opt/homebrew/Caskroom", "/usr/local/Caskroom"] {
            for cask in children(URL(filePath: root)) {
                let token = cask.lastPathComponent
                guard token.range(of: #"^[a-z0-9][a-z0-9@+._-]*$"#, options: .regularExpression) != nil else { continue }
                for version in children(cask) {
                    let paths = children(version).filter { $0.pathExtension == "app" }
                    if paths.count == 1, let app = paths.first,
                       (try? app.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true {
                        links[token] = app.resolvingSymlinksInPath()
                    }
                }
            }
        }
        return links
    }
}
