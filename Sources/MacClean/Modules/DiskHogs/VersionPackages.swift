import Foundation

/// Use mise's own version index to decide which archived releases can be
/// offered. The publisher and the package index must independently agree.
enum VersionPackages {
    private struct JavaBuild: Decodable {
        let vendor: String
        let version: String
        let image_type: String
        let file_type: String
        let features: [String]
    }

    static func releases(_ tool: ToolchainTool) async throws -> [String: String] {
        if tool == .java {
            #if arch(arm64)
            let address = "https://mise-java.jdx.dev/jvm/ga/macosx/aarch64.json"
            #else
            let address = "https://mise-java.jdx.dev/jvm/ga/macosx/x86_64.json"
            #endif
            let data = try await VersionHTTP.get(address)
            let entries = try JSONDecoder().decode([JavaBuild].self, from: data)
            var matches: [String: String] = [:]
            // Prefer Temurin, then OpenJDK, then Liberica (including Mac ARM 8u builds).
            for vendor in ["temurin", "openjdk", "liberica"] {
                for item in entries where item.vendor == vendor && item.image_type == "jdk" &&
                    item.file_type == "tar.gz" && item.features.isEmpty {
                    let tag = vendor + "-" + item.version
                    guard let release = canonicalJava(tag) else { continue }
                    if let previous = matches[release] {
                        guard previous.hasPrefix(vendor + "-"),
                              tag.compare(previous, options: .numeric) == .orderedDescending else { continue }
                    }
                    matches[release] = tag
                }
            }
            return matches
        }
        let values = try await VersionHTTP.text("https://mise-versions.jdx.dev/" + tool.rawValue)
        var matches: [String: String] = [:]
        for item in values.split(whereSeparator: \.isNewline) {
            guard item.count <= 42, item.contains("."),
                  item.utf8.allSatisfy({ $0 == 46 || (48...57).contains($0) }) else { continue }
            matches[String(item)] = String(item)
        }
        return matches
    }

    static func canonicalJava(_ tag: String) -> String? {
        guard tag.utf8.count < 80,
              tag.range(of: #"\A(?:temurin|openjdk|liberica)-(?:8u[0-9]{1,4}|[0-9]{1,3}(?:\.[0-9]{1,6}){1,5})(?:\+[0-9]{1,5}(?:\.[0-9]{1,5}){0,3}(?:\.LTS)?)?\z"#,
                        options: .regularExpression) != nil,
              let separator = tag.firstIndex(of: "-") else { return nil }
        let digits = String(tag[tag.index(after: separator)...].prefix { $0 != "+" })
        if digits.hasPrefix("8u") { return "8.0." + digits.dropFirst(2) }
        let parts = digits.split(separator: ".")
        if parts.count == 3 && parts[1] == "0" && parts[2] == "0" { return String(parts[0]) }
        return digits
    }
}
