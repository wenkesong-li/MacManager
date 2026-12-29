import Foundation

/// A directory entry fed into `ProjectJunkFinder`. The live scanner builds these
/// from the filesystem; tests inject fixtures so the logic stays pure.
public struct ProjectTreeNode: Equatable, Sendable {
    public let path: String
    public let bytes: UInt64
    public let modified: Date?
    public let childNames: [String]
    /// Lines of this folder's `.gitignore`, when it has one.
    public let gitignoreLines: [String]

    public init(
        path: String,
        bytes: UInt64,
        modified: Date?,
        childNames: [String],
        gitignoreLines: [String] = []
    ) {
        self.path = path
        self.bytes = bytes
        self.modified = modified
        self.childNames = childNames
        self.gitignoreLines = gitignoreLines
    }

    public var name: String { (path as NSString).lastPathComponent }
}

public enum ProjectJunkKind: String, Equatable, Sendable {
    case nodeModules
    case nextBuild
    case dist
    case rustTarget
    case pythonVenv
    case gradleBuild
    case mavenBuild
    case cocoaPods
}

public struct ProjectJunkItem: Equatable, Sendable, Identifiable {
    public var id: String { path }

    public let path: String
    public let projectPath: String
    public let kind: ProjectJunkKind
    public let bytes: UInt64
    public let projectModified: Date?

    public init(
        path: String,
        projectPath: String,
        kind: ProjectJunkKind,
        bytes: UInt64,
        projectModified: Date?
    ) {
        self.path = path
        self.projectPath = projectPath
        self.kind = kind
        self.bytes = bytes
        self.projectModified = projectModified
    }
}

/// A candidate is a child of a recognized project, never the project itself.
public enum ProjectJunkFinder {
    public static let defaultSelection: Set<String> = []

    private struct Rule {
        let kind: ProjectJunkKind
        let manifests: Set<String>
        let requiresIgnore: Bool
        let childMarker: String?

        init(_ kind: ProjectJunkKind, _ manifests: Set<String>, ignored: Bool = false, child: String? = nil) {
            self.kind = kind
            self.manifests = manifests
            self.requiresIgnore = ignored
            self.childMarker = child
        }
    }

    private static let rules: [String: [Rule]] = {
        let python = Rule(.pythonVenv, ["pyproject.toml", "requirements.txt", "setup.py", "Pipfile"],
                          child: "pyvenv.cfg")
        return [
            "node_modules": [Rule(.nodeModules, ["package.json"])],
            ".next": [Rule(.nextBuild, ["package.json"])],
            "dist": [Rule(.dist, ["package.json"], ignored: true)],
            "Pods": [Rule(.cocoaPods, ["Podfile"], ignored: true)],
            "target": [Rule(.rustTarget, ["Cargo.toml"]), Rule(.mavenBuild, ["pom.xml"])],
            "build": [Rule(.gradleBuild, ["build.gradle", "build.gradle.kts", "settings.gradle", "settings.gradle.kts"])],
            ".venv": [python], "venv": [python]
        ]
    }()

    public static let candidateNames: Set<String> = Set(rules.keys)
    public static let manifestNames: Set<String> = Set(rules.values.joined().flatMap(\.manifests))

    public static func find(nodes: [ProjectTreeNode]) -> [ProjectJunkItem] {
        var index: [String: ProjectTreeNode] = [:]
        for node in nodes where index[node.path] == nil { index[node.path] = node }

        var hits: [String: ProjectJunkItem] = [:]
        var markers: [String: Set<String>] = [:]
        for node in index.values {
            guard let choices = rules[node.name] else { continue }
            let root = parent(node.path)
            guard let project = index[root] else { continue }
            if markers[root] == nil { markers[root] = Set(project.childNames) }
            guard let files = markers[root], let rule = choices.first(where: { !$0.manifests.isDisjoint(with: files) })
            else { continue }
            if let required = rule.childMarker, !node.childNames.contains(required) { continue }
            if rule.requiresIgnore && !isGitIgnored(node, byPath: index) { continue }
            hits[node.path] = ProjectJunkItem(path: node.path, projectPath: root, kind: rule.kind,
                                              bytes: node.bytes, projectModified: project.modified)
        }

        // A directory can contain another project. Check its ancestors rather
        // than comparing every pair of candidate paths.
        return hits.values.filter { item in
            var ancestor = item.projectPath
            while !ancestor.isEmpty {
                if hits[ancestor] != nil { return false }
                let next = parent(ancestor)
                if ancestor == next { break }
                ancestor = next
            }
            return true
        }.sorted(by: precedes)
    }

    public static func precedes(_ a: ProjectJunkItem, _ b: ProjectJunkItem) -> Bool {
        let left = a.projectModified ?? .distantFuture
        let right = b.projectModified ?? .distantFuture
        if left != right { return left < right }
        if a.bytes != b.bytes { return a.bytes > b.bytes }
        return a.path < b.path
    }

    private static func parent(_ path: String) -> String {
        (path as NSString).deletingLastPathComponent
    }

    static func isGitIgnored(_ node: ProjectTreeNode, byPath: [String: ProjectTreeNode]) -> Bool {
        let name = node.name
        var location = parent(node.path)
        var local = true
        while let folder = byPath[location] {
            var ignored = false
            for raw in folder.gitignoreLines {
                let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                // A rule retaining even one child makes whole-directory
                // removal an unsafe suggestion. Never expand git globs here.
                if line.hasPrefix("!") {
                    let parts = line.dropFirst().split(separator: "/")
                    if parts.contains(Substring(name)) || parts.contains("*") || parts.contains("**") {
                        return false
                    }
                } else if gitignoreLine(line, names: name, anchoredHere: local) {
                    ignored = true
                }
            }
            if ignored { return true }
            if folder.childNames.contains(".git") { break }
            let next = parent(location)
            guard next != location else { break }
            location = next
            local = false
        }
        return false
    }

    static func gitignoreLine(_ rawLine: String, names name: String, anchoredHere: Bool) -> Bool {
        let pattern = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !pattern.isEmpty, !pattern.hasPrefix("#"), !pattern.hasPrefix("!") else { return false }
        let endings = ["", "/", "/*", "/**"]
        let prefixes = anchoredHere ? ["", "/", "**/"] : ["", "**/"]
        for prefix in prefixes where pattern.hasPrefix(prefix + name) {
            let ending = pattern.dropFirst(prefix.count + name.count)
            if endings.contains(String(ending)), anchoredHere || prefix == "**/" || ending == "" || ending == "/" {
                return true
            }
        }
        return false
    }
}
