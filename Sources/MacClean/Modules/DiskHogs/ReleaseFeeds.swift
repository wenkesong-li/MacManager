import Foundation

/// Catalog metadata only. The text on these pages is never treated as a
/// command, package name, download URL or claim of local installability.
enum ReleaseFeeds {
    static func website(_ tool: ToolchainTool) -> String {
        switch tool {
        case .java: "https://jdk.java.net/archive/"
        case .mysql: "https://downloads.mysql.com/archives/community/"
        case .redis: "https://download.redis.io/releases/"
        case .php: "https://www.php.net/releases/"
        case .ruby: "https://www.ruby-lang.org/en/downloads/releases/"
        case .postgres: "https://www.postgresql.org/ftp/source/"
        default: ""
        }
    }

    static func versions(_ tool: ToolchainTool) async throws -> [String] {
        try Task.checkCancellation()
        let address = website(tool)
        switch tool {
        case .java:
            return try await java()
        case .mysql:
            // option.value on the current downloads page is only a branch.
            // Use the displayed patch number in the product selector (not OS).
            async let old = mysql(address)
            async let current = mysql("https://dev.mysql.com/downloads/mysql/")
            let values = await old.union(current)
            try Task.checkCancellation()
            return Array(values)
        case .redis:
            return try await parse(address, #"href=["']redis-([1-9][0-9]*\.[0-9]+(?:\.[0-9]+)?)\.tar\.gz["']"#)
        case .php:
            return try await parse(address, #"<h2>\s*(?:<a\s[^>]+>)?([0-9]+\.[0-9]+\.[0-9]+)(?:</a>)?\s*</h2>"#)
        case .ruby:
            return try await parse(address, #"<td>\s*Ruby\s+([0-9]+\.[0-9]+\.[0-9]+)\s*</td>"#)
        case .postgres:
            // PostgreSQL uses two fields since 10 and three in older series.
            return try await parse(address, #"href=["']v([0-9]+\.[0-9]+(?:\.[0-9]+)?)/["']"#)
        default: return []
        }
    }

    private static func parse(_ address: String, _ pattern: String) async throws -> [String] {
        let page = try await VersionHTTP.text(address)
        try Task.checkCancellation()
        return Array(try matches(pattern, in: page))
    }

    private static func matches(_ pattern: String, in page: String) throws -> Set<String> {
        let regex = try NSRegularExpression(pattern: pattern, options: .caseInsensitive)
        let range = NSRange(page.startIndex..., in: page)
        return Set(regex.matches(in: page, range: range).compactMap { match in
            guard let value = Range(match.range(at: 1), in: page) else { return nil }
            return String(page[value])
        })
    }

    private static func mysql(_ address: String) async -> Set<String> {
        guard let page = try? await VersionHTTP.text(address),
              let start = page.range(of: #"<select\b[^>]*\bname=["']version["'][^>]*>"#, options: [.regularExpression, .caseInsensitive]),
              let end = page.range(of: "</select>", options: .caseInsensitive, range: start.upperBound..<page.endIndex) else { return [] }
        let select = String(page[start.upperBound..<end.lowerBound])
        return (try? matches(#"<option\b[^>]*>\s*([0-9]+(?:\.[0-9]+){2,3})(?:\s+(?:LTS|Innovation))?\s*</option>"#, in: select)) ?? []
    }

    private static func java() async throws -> [String] {
        // Temurin has recent LTS updates; OpenJDK supplies older feature
        // releases. Oracle's archives bridge gaps before Temurin 8u302.
        let archives = [
            "https://www.oracle.com/java/technologies/javase/jdk11-archive-downloads.html",
            "https://www.oracle.com/java/technologies/javase/javase8u211-later-archive-downloads.html",
            "https://www.oracle.com/java/technologies/javase/javase8-archive-downloads.html",
            "https://www.oracle.com/java/technologies/javase/javase7-archive-downloads.html"
        ]
        let values = await withTaskGroup(of: [String].self) { group in
            group.addTask { await temurin() }
            group.addTask {
                (try? await parse(website(.java), #"<th>\s*([0-9]+(?:\.[0-9]+){0,4})(?: GA)?(?:\s|&#160;)+\(build"#)) ?? []
            }
            for archive in archives {
                group.addTask {
                    let pattern = #"<h4>\s*Java SE Development Kit\s+([78]u[0-9]+|[0-9]+(?:\.[0-9]+){0,4})(?:\s+b[0-9]+)?\s*</h4>"#
                    return (try? await parse(archive, pattern))?.map { $0.replacingOccurrences(of: "u", with: ".0.") } ?? []
                }
            }
            var result = Set<String>()
            for await versions in group { result.formUnion(versions) }
            return result
        }
        try Task.checkCancellation()
        return Array(values)
    }

    private struct Page: Decodable {
        struct Release: Decodable {
            let openjdk_version: String
            let major: Int
            let security: Int

            var version: String? {
                if major == 8 { return security > 0 ? "8.0.\(security)" : "8" }
                // semver can move a fourth patch component into the build
                // metadata. Preserve the complete GA version before '+'.
                let value = String(openjdk_version.prefix { $0 != "+" })
                guard value.range(of: #"\A[0-9]+(?:\.[0-9]+){0,4}\z"#, options: .regularExpression) != nil else { return nil }
                if value.hasSuffix(".0"), value.split(separator: ".").count == 4 { return String(value.dropLast(2)) }
                return value
            }
        }
        let versions: [Release]
    }

    private static func temurin() async -> [String] {
        var result = Set<String>()
        for page in 0..<32 {
            let url = "https://api.adoptium.net/v3/info/release_versions?release_type=ga&page_size=50&page=\(page)"
            guard !Task.isCancelled, let data = try? await VersionHTTP.get(url),
                  let rows = try? JSONDecoder().decode(Page.self, from: data).versions else { break }
            let before = result.count
            result.formUnion(rows.compactMap(\.version))
            if rows.count < 50 || result.count == before { break }
        }
        return Array(result)
    }
}
