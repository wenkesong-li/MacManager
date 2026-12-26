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
        let url = directory.appendingPathComponent("SKILL.md")
        guard let info = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
              info.isRegularFile == true, info.isSymbolicLink != true,
              let size = info.fileSize, size <= 2_000_000,
              let raw = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        text = raw
        let lines = raw.components(separatedBy: "\n")
        var fields = [String: String]()
        if lines.first?.trimmingCharacters(in: .whitespacesAndNewlines) == "---" {
            var multiline = false
            for line in lines.dropFirst() {
                let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed == "---" { break }
                if multiline, line.first?.isWhitespace == true {
                    fields["description", default: ""] += " " + trimmed
                    continue
                }
                multiline = false
                guard let index = trimmed.firstIndex(of: ":") else { continue }
                let key = String(trimmed[..<index])
                guard key == "version" || key == "publisher" || line.first?.isWhitespace != true else { continue }
                let value = trimmed[trimmed.index(after: index)...]
                    .trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
                multiline = key == "description" && [">", ">-", "|", "|-", ""].contains(value)
                fields[key] = multiline ? "" : value
            }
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

    static func mayReplace(_ directory: URL) -> Bool {
        let path = directory.standardizedFileURL
        let fm = FileManager.default
        return writableRoots.contains { home.appendingPathComponent($0.0).path == path.deletingLastPathComponent().path }
            && !path.lastPathComponent.hasPrefix(".")
            && path.path == path.resolvingSymlinksInPath().path
            && fm.isWritableFile(atPath: path.deletingLastPathComponent().path)
            && !fm.fileExists(atPath: path.appendingPathComponent(".git").path)
    }

    // Only scan known installation layouts. Never traverse arbitrary user files
    // or evaluate the instructions or scripts in a skill.
    static func load() -> [InstalledSkill] {
        var seen = Set<String>()
        var found = [InstalledSkill]()
        func collect(_ root: URL, _ label: String, managed: Bool, nested: Bool = false) {
            for directory in folders(root) {
                guard let manifest = SkillManifest(directory: directory),
                      seen.insert(directory.resolvingSymlinksInPath().path).inserted else { continue }
                let locked = managed || !mayReplace(directory) || manifest.name.isEmpty
                let saved = SkillUpdater.savedSource(for: directory)
                found.append(InstalledSkill(directory: directory, provider: label,
                    manifest: manifest, readOnly: locked,
                    source: saved ?? (locked ? SkillSource() : .suggestion(manifest)),
                    recordedSource: saved != nil))
                if !nested {
                    collect(directory.appendingPathComponent("subskills"), label + " · " + directory.lastPathComponent,
                            managed: true, nested: true)
                }
            }
        }
        collect(home.appendingPathComponent(".codex/skills/.system"), "Codex · System", managed: true)
        for (path, label) in writableRoots {
            collect(home.appendingPathComponent(path), label, managed: false)
        }
        for (path, label) in [(".codex/plugins/cache", "Codex"), (".claude/plugins/cache", "Claude")] {
            for market in folders(home.appendingPathComponent(path)) {
                for plugin in folders(market) {
                    for version in folders(plugin) {
                        collect(version.appendingPathComponent("skills"),
                                "\(label) · \(plugin.lastPathComponent) \(version.lastPathComponent)", managed: true)
                    }
                }
            }
        }
        return found.sorted {
            if $0.readOnly != $1.readOnly { return !$0.readOnly }
            return $0.name == $1.name ? $0.id < $1.id : $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }
}
