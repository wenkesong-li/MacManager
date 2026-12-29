import Foundation

/// A third-party preference pane, Internet Plug-In, or Safari-family extension
/// (issue #53). Paths are the source of truth; names come from Info.plist.
public struct ManagedExtension: Hashable, Sendable, Identifiable {
    public var id: String { path.path(percentEncoded: false) }

    public let kind: ManagedExtensionKind
    public let name: String
    public let bundleIdentifier: String
    public let path: URL
    public let hostAppPath: URL?
    public let domain: ManagedExtensionDomain
    public let isApple: Bool
    public let election: ManagedExtensionElection
    public let safariPointIdentifier: String?

    public init(
        kind: ManagedExtensionKind,
        name: String,
        bundleIdentifier: String,
        path: URL,
        hostAppPath: URL?,
        domain: ManagedExtensionDomain,
        isApple: Bool,
        election: ManagedExtensionElection,
        safariPointIdentifier: String?
    ) {
        self.kind = kind
        self.name = name
        self.bundleIdentifier = bundleIdentifier
        self.path = path
        self.hostAppPath = hostAppPath
        self.domain = domain
        self.isApple = isApple
        self.election = election
        self.safariPointIdentifier = safariPointIdentifier
    }

    public func withElection(_ election: ManagedExtensionElection) -> ManagedExtension {
        ManagedExtension(
            kind: kind,
            name: name,
            bundleIdentifier: bundleIdentifier,
            path: path,
            hostAppPath: hostAppPath,
            domain: domain,
            isApple: isApple,
            election: election,
            safariPointIdentifier: safariPointIdentifier
        )
    }
}

public enum ManagedExtensionKind: String, Sendable, Hashable, CaseIterable {
    case preferencePane
    case internetPlugin
    case safariExtension
}

public enum ManagedExtensionDomain: String, Sendable, Hashable {
    case user
    case local
}

public enum ManagedExtensionElection: String, Sendable, Hashable {
    case enabled
    case disabled
    case unknown
}

public enum ManagedExtensionRemoval: String, Sendable, Hashable {
    case trash
    case revealInFinder
    case none
}

public struct PluginKitRecord: Hashable, Sendable {
    public let election: ManagedExtensionElection
    public let bundleIdentifier: String
    public let path: String?
    public let sdk: String?

    public init(
        election: ManagedExtensionElection,
        bundleIdentifier: String,
        path: String?,
        sdk: String?
    ) {
        self.election = election
        self.bundleIdentifier = bundleIdentifier
        self.path = path
        self.sdk = sdk
    }
}

/// Path and vendor rules. No FileManager — callers pass already-resolved paths.
public enum ManagedExtensionPolicy {

    public static let safariExtensionPoints: Set<String> = [
        "com.apple.Safari.extension",
        "com.apple.Safari.content-blocker",
        "com.apple.Safari.web-extension",
    ]

    public static let safariSettingsURL = URL(string: "x-apple.systempreferences:com.apple.Safari-Settings")!

    public static let userRemovalSubdirectories = [
        "Library/PreferencePanes",
        "Library/Internet Plug-Ins",
        "Library/Safari/Extensions",
    ]

    public static let computerRevealPrefixes = [
        "/Library/PreferencePanes",
        "/Library/Internet Plug-Ins",
    ]

    private static func inside(_ path: String, _ root: String) -> Bool {
        path == root || path.hasPrefix(root + "/")
    }

    public static func isAppleVendor(bundleID: String, resolvedPath: String) -> Bool {
        let vendor = bundleID.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return vendor == "com.apple" || vendor.hasPrefix("com.apple.")
            || inside(resolvedPath, "/System") || inside(resolvedPath, "/Library/Apple")
    }

    public static func isInsideAppBundleContents(_ path: String) -> Bool {
        let parts = path.lowercased().split(separator: "/")
        return zip(parts, parts.dropFirst()).contains { $0.hasSuffix(".app") && $1 == "contents" }
    }

    public static func hostAppURL(forAppex url: URL) -> URL? {
        let parts = url.pathComponents
        guard let index = parts.lastIndex(where: { $0.lowercased().hasSuffix(".app") }) else { return nil }
        return URL(filePath: NSString.path(withComponents: Array(parts[...index])), directoryHint: .notDirectory)
    }

    public static func standardizedPath(_ url: URL) -> String {
        standardizedPath(url.path(percentEncoded: false))
    }

    public static func standardizedPath(_ path: String) -> String {
        var clean = path
        while clean.count > 1 && clean.last == "/" { clean.removeLast() }
        return clean
    }

    public static func domain(of path: String, home: String) -> ManagedExtensionDomain? {
        if inside(path, standardizedPath(home) + "/Library") { return .user }
        return inside(path, "/Library") ? .local : nil
    }

    public static func isAllowlistedUserRemovalPath(_ path: String, home: String) -> Bool {
        let base = standardizedPath(home)
        guard base.hasPrefix("/"), base != "/",
              !path.split(separator: "/").contains(where: { $0 == ".." || $0 == "." })
        else { return false }
        // Only a child of a managed directory can be an extension. Never
        // select the enclosing directory or an arbitrary nested resource.
        let parent = (standardizedPath(path) as NSString).deletingLastPathComponent
        return userRemovalSubdirectories.contains { parent == base + "/" + $0 }
    }

    public static func isComputerRevealPath(_ path: String) -> Bool {
        computerRevealPrefixes.contains { inside(path, $0) }
    }

    public static func isProtectedResolvedPath(_ path: String) -> Bool {
        ["/System", "/usr", "/bin", "/sbin", "/Library/Apple"].contains { inside(path, $0) }
    }

    public static func removal(
        for item: ManagedExtension,
        resolvedPath: String,
        home: String
    ) -> ManagedExtensionRemoval {
        let original = standardizedPath(item.path)
        let resolved = standardizedPath(resolvedPath)
        if item.isApple { return .none }
        if isAppleVendor(bundleID: item.bundleIdentifier, resolvedPath: resolved) {
            return .none
        }
        if isInsideAppBundleContents(original) || isInsideAppBundleContents(resolved) {
            return .none
        }
        if isProtectedResolvedPath(resolved) { return .none }
        // Symlink trap: only the resolved path may be trashed.
        if isAllowlistedUserRemovalPath(resolved, home: home) {
            return .trash
        }
        if isComputerRevealPath(resolved) || isComputerRevealPath(original) {
            return .revealInFinder
        }
        return .none
    }

    public static func trashURLs(
        from items: [ManagedExtension],
        home: String,
        resolvedPath: (URL) -> String
    ) -> [URL] {
        items.compactMap { item in
            let resolved = resolvedPath(item.path)
            guard removal(for: item, resolvedPath: resolved, home: home) == .trash else {
                return nil
            }
            return item.path
        }
    }
}

public enum ManagedExtensionCatalog {
    public static func item(
        kind: ManagedExtensionKind,
        url: URL,
        plist: [String: Any]?,
        resolvedPath: String,
        home: String
    ) -> ManagedExtension? {
        let identifier = text(plist?["CFBundleIdentifier"]) ?? ""
        let original = ManagedExtensionPolicy.standardizedPath(url)
        guard !ManagedExtensionPolicy.isAppleVendor(bundleID: identifier, resolvedPath: resolvedPath),
              !ManagedExtensionPolicy.isAppleVendor(bundleID: identifier, resolvedPath: original) else { return nil }

        let point = safariPointIdentifier(from: plist)
        var host: URL?
        if url.pathExtension.lowercased() == "appex" {
            guard kind == .safariExtension, let point,
                  ManagedExtensionPolicy.safariExtensionPoints.contains(point) else { return nil }
            host = ManagedExtensionPolicy.hostAppURL(forAppex: url)
        }

        let domain = ManagedExtensionPolicy.domain(of: resolvedPath, home: home)
            ?? ManagedExtensionPolicy.domain(of: original, home: home) ?? .local
        return ManagedExtension(
            kind: kind, name: displayName(plist: plist, url: url), bundleIdentifier: identifier,
            path: url, hostAppPath: host, domain: domain,
            isApple: false, election: .unknown, safariPointIdentifier: point
        )
    }

    public static func mergeElections(
        _ items: [ManagedExtension],
        pluginkit: [PluginKitRecord]
    ) -> [ManagedExtension] {
        // A user can have several copies of a host app. An exact path must
        // take precedence over the shared extension bundle identifier.
        var paths: [String: ManagedExtensionElection] = [:]
        let byID = Dictionary(grouping: pluginkit, by: \.bundleIdentifier)
        for record in pluginkit {
            if let path = record.path { paths[ManagedExtensionPolicy.standardizedPath(path)] = record.election }
        }
        return items.map { item in
            if let election = paths[ManagedExtensionPolicy.standardizedPath(item.path)] {
                return item.withElection(election)
            }
            guard !item.bundleIdentifier.isEmpty, let matches = byID[item.bundleIdentifier],
                  let first = matches.first, matches.allSatisfy({ $0.election == first.election }) else { return item }
            return item.withElection(first.election)
        }
    }

    private static func text(_ raw: Any?) -> String? {
        guard let value = raw as? String else { return nil }
        let stripped = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return stripped.isEmpty ? nil : stripped
    }

    public static func displayName(plist: [String: Any]?, url: URL) -> String {
        for key in ["CFBundleDisplayName", "CFBundleName", "NSPrefPaneIconLabel"] {
            if let title = text(plist?[key]) { return title }
        }
        return url.deletingPathExtension().lastPathComponent
    }

    public static func safariPointIdentifier(from plist: [String: Any]?) -> String? {
        let info = plist?["NSExtension"] as? [String: Any]
        return text(info?["NSExtensionPointIdentifier"])
    }
}

public enum PluginKitParser {
    private struct Listing {
        let election: ManagedExtensionElection
        let identifier: String
        var path: String?
        var sdk: String?

        init?(_ line: String) {
            switch line.first {
            case "+": election = .enabled
            case "-": election = .disabled
            case "?": election = .unknown
            default: return nil
            }
            let value = line.dropFirst().drop(while: \.isWhitespace)
            identifier = String(value.prefix { $0 != "(" && !$0.isWhitespace })
            guard !identifier.isEmpty else { return nil }
            // Some pluginkit versions print the path in the last tab field.
            if let last = value.split(separator: "\t").last {
                let field = last.trimmingCharacters(in: .whitespaces)
                if field.hasPrefix("/") { path = field }
            }
        }

        mutating func consume(_ line: String) {
            let pair = line.split(separator: "=", maxSplits: 1)
            guard pair.count == 2 else { return }
            let value = pair[1].trimmingCharacters(in: .whitespaces)
            guard !value.isEmpty else { return }
            switch pair[0].trimmingCharacters(in: .whitespaces) {
            case "Path": path = value
            case "SDK": sdk = value
            default: break
            }
        }

        var record: PluginKitRecord {
            PluginKitRecord(election: election, bundleIdentifier: identifier, path: path, sdk: sdk)
        }
    }

    public static func records(from output: String) -> [PluginKitRecord] {
        var current: Listing?
        var result: [PluginKitRecord] = []
        for raw in output.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if let header = Listing(line) {
                if let current { result.append(current.record) }
                current = header
            } else {
                current?.consume(line)
            }
        }
        if let current { result.append(current.record) }
        return result
    }
}
