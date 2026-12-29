import Foundation

/// Official release numbers only. Download locations are never taken from the feed.
enum RuntimeFeeds {
    static func website(_ tool: ToolchainTool) -> String {
        switch tool {
        case .node: "https://nodejs.org/dist/"
        case .go: "https://go.dev/dl/"
        case .gradle: "https://gradle.org/releases/"
        case .python: "https://www.python.org/doc/versions/"
        case .maven: "https://maven.apache.org/docs/history.html"
        default: ""
        }
    }

    static func versions(_ tool: ToolchainTool) async throws -> [String] {
        try Task.checkCancellation()
        let releases: [String]
        switch tool {
        case .python, .go:
            // The download APIs omit early releases. Conversely, some Python
            // security releases have no separate documentation build.
            async let documented = try? archive(tool)
            let published = try? await official(tool)
            let history = await documented
            try Task.checkCancellation()
            guard published != nil || history != nil else { throw URLError(.cannotLoadFromNetwork) }
            releases = (published ?? []) + (history ?? [])
        case .node, .gradle, .maven:
            let primary = try? await official(tool)
            try Task.checkCancellation()
            if let primary, !primary.isEmpty {
                releases = primary
            } else {
                releases = try await archive(tool)
            }
        default: return []
        }
        try Task.checkCancellation()
        var seen = Set<String>()
        return releases.filter { seen.insert($0).inserted }
    }

    private struct Distribution: Decodable {
        let version: String
        let stable: Bool?
        let broken: Bool?
        let snapshot: Bool?
    }

    private static func official(_ tool: ToolchainTool) async throws -> [String] {
        let source: String
        let prefix: String
        switch tool {
        case .node:
            source = "https://nodejs.org/dist/index.json"
            prefix = "v"
        case .go:
            source = "https://go.dev/dl/?mode=json&include=all"
            prefix = "go"
        case .gradle:
            source = "https://services.gradle.org/versions/all"
            prefix = ""
        case .python: return try await pythonReleases()
        case .maven:
            // Only the version column immediately following a release date.
            // The same table also contains minimum JDK versions.
            return try await extract(website(tool),
                #"<td>\s*(?:<b>)?[0-9]{4}-[0-9]{2}-[0-9]{2}(?:</b>)?\s*</td>\s*<td>\s*(?:<b>)?([0-9.]{3,16})(?:</b>)?\s*</td>"#)
        default: return []
        }
        let data = try await VersionHTTP.get(source)
        try Task.checkCancellation()
        let rows = try JSONDecoder().decode([Distribution].self, from: data)
        return rows.compactMap { item in
            guard item.version.hasPrefix(prefix), item.snapshot != true, item.broken != true,
                  tool != .go || item.stable == true else { return nil }
            return number(String(item.version.dropFirst(prefix.count)))
        }
    }

    private struct PythonRelease: Decodable {
        let name: String
        let is_published: Bool
        let pre_release: Bool
    }

    private static func pythonReleases() async throws -> [String] {
        let data = try await VersionHTTP.get("https://www.python.org/api/v2/downloads/release/?is_published=true&pre_release=false")
        try Task.checkCancellation()
        let releases = try JSONDecoder().decode([PythonRelease].self, from: data)
        let prefix = "Python "
        return releases.compactMap { release in
            guard release.is_published, !release.pre_release, release.name.hasPrefix(prefix) else { return nil }
            return number(String(release.name.dropFirst(prefix.count)))
        }
    }

    private static func archive(_ tool: ToolchainTool) async throws -> [String] {
        let page = website(tool)
        switch tool {
        case .node: return try await extract(page, #"\bhref="v([0-9.]{3,16})/""#)
        case .go:
            // A tag alone is not a release. Go 1.7.2, for example, has an
            // anchor but was explicitly withdrawn before its release.
            return try await extract("https://go.dev/doc/devel/release",
                #"\bid="go([0-9.]{1,16})">\s*go\1\s*\(released [0-9]{4}-[0-9]{2}-[0-9]{2}\)"#)
        case .gradle: return try await extract(page, #"\bdata-version="([0-9.]{3,16})""#)
        case .maven:
            return try await extract("https://archive.apache.org/dist/maven/maven-3/", #"\bhref="([0-9.]{3,16})/""#)
        case .python:
            let entries = try await extract(page, #">Python ([0-9.]{3,16})</a>"#)
            // Old docs use 2.7 and 3.2 for the releases called 2.7.0 and 3.2.0
            // by the Python downloads API. Preserve genuine two-part versions.
            return entries.map { entry in
                let parts = entry.split(separator: ".")
                guard parts.count == 2, let minor = Int(parts[1]) else { return entry }
                let abbreviated = (parts[0] == "2" && minor >= 2) || parts[0] == "3"
                return abbreviated ? entry + ".0" : entry
            }
        default: return []
        }
    }

    private static func extract(_ address: String, _ pattern: String) async throws -> [String] {
        let html = try await VersionHTTP.text(address)
        try Task.checkCancellation()
        let regex = try NSRegularExpression(pattern: pattern)
        let range = NSRange(html.startIndex..., in: html)
        return regex.matches(in: html, range: range).compactMap { match in
            guard let field = Range(match.range(at: 1), in: html) else { return nil }
            return number(String(html[field]))
        }
    }

    private static func number(_ value: String) -> String? {
        if value == "1" { return "1.0" } // The first Go release is tagged go1.
        guard value.wholeMatch(of: #/[0-9]{1,4}(?:\.[0-9]{1,4}){1,2}/#) != nil else { return nil }
        return value
    }
}
