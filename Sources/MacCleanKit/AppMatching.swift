import Foundation

public enum AppMatching {

    public enum MatchLevel: Int, CaseIterable, Sendable {
        case bundleIDExact = 1        // com.google.Chrome
        case displayName = 2          // "google chrome"
        case appDirName = 3           // "google chrome"
        case normalizedName = 4       // "googlechrome"
        case bundleIDComponents = 5   // "google.Chrome"
        case baseBundleID = 6         // strip .helper / .agent / .daemon / .launcher / .updater
        case versionStripped = 7      // "chrome" (strip "100.0.0.1")
        case companyName = 8          // "google"
        case teamIdentifier = 9       // from code signature (not implemented)
        case entitlements = 10        // from entitlements (not implemented)
    }

    /// Library subdirectories the uninstaller searches for app leftovers.
    public static let librarySubdirectories: [String] = [
        "Application Support",
        "Caches",
        "Containers",
        "Group Containers",
        "Preferences",
        "Logs",
        "Application Scripts",
        "Cookies",
        "HTTPStorages",
        "LaunchAgents",
        "Saved Application State",
        "Internet Plug-Ins",
        "PreferencePanes",
        "PrivilegedHelperTools",
        "Services",
        "WebKit",
        "Frameworks",
    ]

    /// Vendor-only matching stays opt-in. A helper or updater suffix must
    /// never turn a three-component identifier into a vendor-wide prefix.
    public static func generatePatterns(
        for app: AppInfo,
        maxLevel: MatchLevel = .versionStripped
    ) -> Set<String> {
        let identifier = app.bundleIdentifier.lowercased()
        let segments = identifier.split(separator: ".", omittingEmptySubsequences: false)
        var candidates = Set<String>()
        func include(_ value: String, at level: MatchLevel) {
            guard maxLevel.rawValue >= level.rawValue else { return }
            let key = value.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            guard key.count >= 3, key.contains(where: \.isLetter),
                  !["app", "com", "org", "net", "apple", "com.apple", "helper", "updater", "agent", "daemon"].contains(key)
            else { return }
            candidates.insert(key)
        }
        include(identifier, at: .bundleIDExact)
        include(app.name, at: .displayName)
        include(app.path.deletingPathExtension().lastPathComponent, at: .appDirName)
        include(app.name.filter(\.isLetter), at: .normalizedName)
        if segments.count >= 2 && !segments.contains(where: \.isEmpty) {
            include(segments.suffix(2).joined(separator: "."), at: .bundleIDComponents)
            if segments.count >= 4, let last = segments.last,
               ["helper", "agent", "daemon", "launcher", "updater"].contains(String(last)) {
                include(segments.dropLast().joined(separator: "."), at: .baseBundleID)
            }
            include(String(segments[1]), at: .companyName)
        }
        if maxLevel.rawValue >= MatchLevel.versionStripped.rawValue {
            include(app.name.replacingOccurrences(of: #"\d+(\.\d+)*"#, with: "", options: .regularExpression),
                    at: .versionStripped)
        }
        return candidates
    }

    public static func filenameMatches(_ fileName: String, patterns: Set<String>) -> Bool {
        guard !fileName.isEmpty else { return false }

        func boundary(_ index: String.Index) -> Bool {
            if index == fileName.startIndex || index == fileName.endIndex { return true }
            let left = fileName[fileName.index(before: index)], right = fileName[index]
            guard left.isASCII && right.isASCII else { return true }
            if left.isNumber && right.isNumber { return false }
            return !left.isLetter || !right.isLetter || (left.isLowercase && right.isUppercase)
        }

        // Test boundaries on the original text. Lowercasing it first would
        // erase the transition between the application and its helper.
        for token in patterns where !token.isEmpty {
            var position = fileName.startIndex
            while position < fileName.endIndex,
                  let match = fileName.range(of: token, options: .caseInsensitive, range: position..<fileName.endIndex) {
                if boundary(match.lowerBound) && boundary(match.upperBound) { return true }
                position = fileName.index(after: match.lowerBound)
            }
        }
        return false
    }
}
