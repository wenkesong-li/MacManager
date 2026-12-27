import Foundation
import MacCleanKit

struct SkillSource: Codable, Sendable, Equatable {
    var repository = ""
    var path = ""
    var ref: String?

    // Suggestions are only queried on explicit checks. The installed name
    // alone cannot establish provenance, so flag these sources for review.
    static func suggestion(_ manifest: SkillManifest) -> Self {
        let name = manifest.name
        let anthropic = """
        academy-guide algorithmic-art brand-guidelines canvas-design claude-api discernment-nudge
        doc-coauthoring docx frontend-design internal-comms mcp-builder pdf pptx skill-creator
        slack-gif-creator theme-factory web-artifacts-builder webapp-testing xlsx
        """
        if anthropic.split(whereSeparator: \.isWhitespace).contains(Substring(name)) {
            return Self(repository: "anthropics/skills", path: "skills/" + name)
        }
        if manifest.publisher.lowercased() == "google" {
            return Self(repository: "google/skills", path: "skills/*/" + name)
        }
        switch name {
        case "deep-research", "gemini-frontend-design":
            guard manifest.text.contains("author: Google Gemini") else { return Self() }
            return Self(repository: "google-gemini/demolab", path: "skills/" + name)
        case "safarier-browser":
            guard manifest.summary.contains("Safarier") else { return Self() }
            return Self(repository: "Cd1s/safarier", path: "skills/safarier-browser")
        case "reverse-engineer-anything":
            guard manifest.text.contains("github.com/morluto/rea/") else { return Self() }
            return Self(repository: "morluto/rea", path: ".agents/skills/reverse-engineer-anything")
        case "design-taste-frontend": return Self(repository: "Leonxlnx/taste-skill", path: "skills/taste-skill")
        case "impeccable": return Self(repository: "pbakaus/impeccable", path: ".agents/skills/impeccable")
        case "ui-ux-pro-max": return Self(repository: "nextlevelbuilder/ui-ux-pro-max-skill", path: ".claude/skills/ui-ux-pro-max")
        case "shadcn": return Self(repository: "shadcn-ui/ui", path: "skills/shadcn")
        default: return Self()
        }
    }
}

struct SkillManifest: Sendable {
    let name: String
    let summary: String
    let publisher: String
    let version: String
    let text: String

    init?(directory: URL) {
        let url = directory.appendingPathComponent("SKILL.md", isDirectory: false)
        guard let info = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
              info.isRegularFile == true, info.isSymbolicLink != true,
              let size = info.fileSize, size <= 2_000_000,
              let raw = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        text = raw
        // Keep the full document for the detail view, but only split its header.
        var fields = [String: String]()
        var first = true
        var multiline = false
        raw.enumerateLines { line, stop in
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if first {
                first = false
                stop = trimmed != "---"
                return
            }
            if trimmed == "---" { stop = true; return }
            if multiline, line.first?.isWhitespace == true {
                fields["description", default: ""] += " " + trimmed
                return
            }
            multiline = false
            guard let index = trimmed.firstIndex(of: ":") else { return }
            let key = String(trimmed[..<index])
            guard key == "version" || key == "publisher" || line.first?.isWhitespace != true else { return }
            let value = trimmed[trimmed.index(after: index)...]
                .trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
            multiline = key == "description" && [">", ">-", "|", "|-", ""].contains(value)
            fields[key] = multiline ? "" : value
        }
        name = fields["name"] ?? ""
        summary = fields["description"]?.trimmingCharacters(in: .whitespaces) ?? ""
        publisher = fields["publisher"] ?? ""
        version = fields["version"] ?? ""
    }
}

struct InstalledSkill: Identifiable, Sendable {
    let directory: URL
    let provider: String
    let manifest: SkillManifest
    let readOnly: Bool
    let source: SkillSource
    let recordedSource: Bool
    var name: String { manifest.name.isEmpty ? directory.lastPathComponent : manifest.name }
    var id: String { directory.path }
    var chinese: String? { SkillChinese.summary(for: self) }
    var isSubskill: Bool { directory.deletingLastPathComponent().lastPathComponent == "subskills" }
}

enum SkillLibrary {
    static let home = FileManager.default.homeDirectoryForCurrentUser
    static let writableRoots = [
        (".agents/skills", "Agents"), (".codex/skills", "Codex"),
        (".claude/skills", "Claude"), (".cursor/skills", "Cursor"),
        (".gemini/skills", "Gemini"), (".config/opencode/skills", "OpenCode")
    ]

    private static func folders(_ root: URL) -> [URL] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: root,
            includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
        return urls.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
    }

    // Only the name of another top-level skill in the destination directory
    // can conflict with a fresh install. No need to rescan every plugin cache.
    static func contains(name: String, in root: URL) -> Bool {
        folders(root).contains { directory in
            guard let manifest = SkillManifest(directory: directory) else { return false }
            let installed = manifest.name.isEmpty ? directory.lastPathComponent : manifest.name
            return installed.caseInsensitiveCompare(name) == .orderedSame
        }
    }

    private static let writablePaths = Set(writableRoots.map {
        home.appendingPathComponent($0.0, isDirectory: true).path
    })

    static func mayReplace(_ directory: URL) -> Bool {
        let path = directory.standardizedFileURL
        return mayReplace(path, resolved: path.resolvingSymlinksInPath().path)
    }

    private static func mayReplace(_ path: URL, resolved: String) -> Bool {
        let parent = path.deletingLastPathComponent().path
        let fm = FileManager.default
        return writablePaths.contains(parent) && !path.lastPathComponent.hasPrefix(".")
            && path.path == resolved && fm.isWritableFile(atPath: parent)
            && !fm.fileExists(atPath: path.appendingPathComponent(".git", isDirectory: false).path)
    }

    // Bound both the number of open files and the number of child tasks.
    // Resolve duplicates in discovery order, never in worker completion order.
    private static func parallelMap<Input: Sendable, Output: Sendable>(
        _ inputs: [Input], _ transform: @escaping @Sendable (Input) throws -> Output
    ) async throws -> [Output] {
        try Task.checkCancellation()
        guard !inputs.isEmpty else { return [] }
        let width = min(8, max(2, ProcessInfo.processInfo.activeProcessorCount))
        return try await withThrowingTaskGroup(of: (Int, Output).self) { group in
            var results = [Output?](repeating: nil, count: inputs.count)
            for (index, input) in inputs.enumerated() {
                if index >= width, let (slot, value) = try await group.next() {
                    results[slot] = value
                }
                try Task.checkCancellation()
                group.addTask {
                    try Task.checkCancellation()
                    return (index, try transform(input))
                }
            }
            for try await (slot, value) in group { results[slot] = value }
            try Task.checkCancellation()
            return results.compactMap { $0 }
        }
    }

    private struct Location: Sendable {
        let directory: URL
        let label: String
        let managed: Bool

        func children() -> [Location] {
            folders(directory).map { Location(directory: $0, label: label, managed: managed) }
        }

        func read() -> (path: String, skill: InstalledSkill)? {
            guard let manifest = SkillManifest(directory: directory) else { return nil }
            let resolved = directory.resolvingSymlinksInPath().path
            let locked = managed || manifest.name.isEmpty ||
                !mayReplace(directory.standardizedFileURL, resolved: resolved)
            let saved = SkillUpdater.savedSource(for: directory)
            let skill = InstalledSkill(directory: directory, provider: label,
                manifest: manifest, readOnly: locked,
                source: saved ?? (locked ? SkillSource() : .suggestion(manifest)),
                recordedSource: saved != nil)
            return (resolved, skill)
        }
    }

    // Only scan known installation layouts. Never traverse arbitrary user files
    // or evaluate the instructions or scripts in a skill.
    static func load() async throws -> [InstalledSkill] {
        let system = Location(directory: home.appendingPathComponent(".codex/skills/.system", isDirectory: true),
                              label: "Codex · System", managed: true)
        let writable = writableRoots.map {
            Location(directory: home.appendingPathComponent($0.0, isDirectory: true), label: $0.1, managed: false)
        }
        let caches = [(".codex/plugins/cache", "Codex"), (".claude/plugins/cache", "Claude")].map {
            Location(directory: home.appendingPathComponent($0.0, isDirectory: true), label: $0.1, managed: true)
        }
        let markets = try await parallelMap(caches) { $0.children() }.flatMap { $0 }
        let plugins = try await parallelMap(markets) { $0.children() }.flatMap { $0 }
        let versions = try await parallelMap(plugins) { plugin in
            folders(plugin.directory).map { version in
                Location(directory: version.appendingPathComponent("skills", isDirectory: true),
                         label: "\(plugin.label) · \(plugin.directory.lastPathComponent) \(version.lastPathComponent)",
                         managed: true)
            }
        }.flatMap { $0 }
        let candidates = try await parallelMap([system] + writable + versions) { $0.children() }.flatMap { $0 }
        let batches = try await parallelMap(candidates) { location -> [(path: String, skill: InstalledSkill)] in
            guard let parent = location.read() else { return [] }
            var batch = [parent]
            let directory = location.directory
            let label = location.label + " · " + directory.lastPathComponent
            for sub in folders(directory.appendingPathComponent("subskills", isDirectory: true)) {
                try Task.checkCancellation()
                if let child = Location(directory: sub, label: label, managed: true).read() { batch.append(child) }
            }
            return batch
        }

        var seen = Set<String>()
        var found = [InstalledSkill]()
        for batch in batches {
            try Task.checkCancellation()
            guard let parent = batch.first, seen.insert(parent.path).inserted else { continue }
            found.append(parent.skill)
            for child in batch.dropFirst() where seen.insert(child.path).inserted { found.append(child.skill) }
        }
        return found.sorted {
            if $0.readOnly != $1.readOnly { return !$0.readOnly }
            return $0.name == $1.name ? $0.id < $1.id : $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }
}
