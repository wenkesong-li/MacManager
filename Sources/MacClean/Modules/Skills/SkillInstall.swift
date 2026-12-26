import Foundation
import MacCleanKit

extension SkillSource {
    var title: String { repository + (ref.map { "@" + $0 } ?? "") + (path.isEmpty ? "" : "/" + path) }

    var webURL: URL {
        URL(string: "https://github.com/")!
            .appendingPathComponent(repository + "/tree/" + (ref ?? "HEAD") + "/" + path)
    }

    /// Accept public repository links, directory links and links to SKILL.md.
    /// Only the parsed components are used, never the original URL for requests.
    static func parse(_ input: String, path: String = "") throws -> Self {
        let address = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let error = SkillFailure(L10n.tr("请输入 GitHub 公开仓库、目录链接或所有者/仓库名。", "Enter a public GitHub repository, folder link or owner/repo."))
        var parts: [String]
        if address.contains("://") {
            guard let url = URLComponents(string: address), url.scheme?.lowercased() == "https",
                  url.host?.lowercased() == "github.com", url.user == nil, url.password == nil,
                  url.port == nil, !url.percentEncodedPath.lowercased().contains("%2f") else { throw error }
            parts = url.path.split(separator: "/").map(String.init)
        } else {
            parts = address.components(separatedBy: "/")
            guard parts.count == 2 else { throw error }
        }
        guard parts.count >= 2 else { throw error }
        if parts[1].hasSuffix(".git") { parts[1].removeLast(4) }
        var result = Self(repository: parts[0] + "/" + parts[1],
                          path: path.trimmingCharacters(in: .whitespacesAndNewlines))
        if parts.count > 2 {
            guard parts.count >= 4, ["tree", "blob"].contains(parts[2]) else { throw error }
            result.ref = parts[3]
            if parts[2] == "blob" {
                guard parts.count > 4, parts.last == "SKILL.md" else { throw error }
                parts.removeLast()
            }
            let embedded = parts.dropFirst(4).joined(separator: "/")
            guard embedded.isEmpty || result.path.isEmpty || result.path == embedded else {
                throw SkillFailure(L10n.tr("链接已包含目录，请清空单独填写的目录。", "The link includes a folder. Clear the separate path field."))
            }
            if !embedded.isEmpty { result.path = embedded }
        }
        try SkillCheckout.validate(result)
        return result
    }
}

struct SkillInstall: Sendable {
    let source: SkillSource
    let checkout: SkillCheckout
    let manifest: SkillManifest
    let files: [String: String]
    let revision: String

    static func discover(_ source: SkillSource, index: SkillIndex) async throws -> [SkillSource] {
        let tree = try await index.tree(for: source)
        guard !tree.truncated else {
            throw SkillFailure(L10n.tr("仓库文件列表不完整，请使用较小的仓库。", "GitHub returned an incomplete tree. Try a smaller repository."))
        }
        let prefix = source.path.isEmpty ? "" : source.path + "/"
        let options = tree.tree.compactMap { entry -> SkillSource? in
            guard entry.path.hasPrefix(prefix),
                  entry.path == "SKILL.md" || entry.path.hasSuffix("/SKILL.md"),
                  ["100644","100755"].contains(entry.mode) else { return nil }
            var option = source
            option.path = entry.path.split(separator: "/").dropLast().joined(separator: "/")
            guard (try? SkillCheckout.validate(option)) != nil else { return nil }
            return option
        }
        guard !options.isEmpty else {
            throw SkillFailure(L10n.tr("未找到可安装的 SKILL.md，请检查目录和分支。", "No installable SKILL.md found. Check the folder and branch."))
        }
        // Show the public skills directory ahead of repository automations.
        func priority(_ path: String) -> Int {
            if path.isEmpty || path.hasPrefix("skills/") { return 0 }
            return path.hasPrefix(".") ? 2 : 1
        }
        return options.sorted { (priority($0.path), $0.path) < (priority($1.path), $1.path) }
    }

    static func preview(_ source: SkillSource, index: SkillIndex, expected: String? = nil) async throws -> Self {
        let checkout = try SkillCheckout()
        let (folder, exact) = try await checkout.fetch(source, index: index)
        try Task.checkCancellation()
        guard let manifest = SkillManifest(directory: folder),
              expected == nil || manifest.name == expected,
              isValidName(manifest.name) else {
            throw SkillFailure(L10n.tr("SKILL.md 中的名称缺失、不安全或与推荐项不符。", "Missing, unsafe or unexpected name in SKILL.md."))
        }
        let tree = try await index.tree(for: exact)
        return try Self(source: exact, checkout: checkout, manifest: manifest,
                        files: SkillUpdater.snapshot(folder), revision: tree.sha)
    }

    private static func isValidName(_ name: String) -> Bool {
        !name.isEmpty && name.utf8.count <= 128 && !name.hasPrefix(".") && !name.hasPrefix("-") &&
            name.unicodeScalars.allSatisfy { CharacterSet.alphanumerics.contains($0) || "-_.".unicodeScalars.contains($0) }
    }

    func destination(_ root: String) -> URL {
        SkillLibrary.home.appendingPathComponent(root).appendingPathComponent(manifest.name)
    }

    /// Copy to a hidden staging folder on the destination volume. Exclusive
    /// rename also protects against a competing install after the preview.
    func install(in root: String) throws -> URL {
        let fm = FileManager.default
        let destination = destination(root)
        let parent = destination.deletingLastPathComponent()
        let conflict = SkillFailure(L10n.tr("该目录已存在或不可写。已有 Skill 请在本机列表中更新。", "Destination exists or is not writable. Update existing skills from Installed."))
        guard SkillLibrary.writableRoots.contains(where: { $0.0 == root }),
              Self.isValidName(manifest.name),
              parent.path == parent.resolvingSymlinksInPath().path,
              !fm.fileExists(atPath: destination.path),
              !SkillLibrary.load().contains(where: {
                  $0.directory.deletingLastPathComponent().path == parent.path &&
                      $0.name.caseInsensitiveCompare(manifest.name) == .orderedSame
              }) else { throw conflict }
        try fm.createDirectory(at: parent, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard SkillLibrary.mayReplace(destination) else { throw conflict }
        let stage = parent.appendingPathComponent(".macsai-" + UUID().uuidString)
        try fm.createDirectory(at: stage, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: stage) }
        let payload = stage.appendingPathComponent("skill")
        try fm.copyItem(at: checkout.root, to: payload)
        guard payload.path == payload.resolvingSymlinksInPath().path,
              try SkillUpdater.snapshot(payload) == files,
              SkillManifest(directory: payload)?.name == manifest.name else {
            throw SkillFailure(L10n.tr("预览文件有变化，请重新读取。", "Preview files changed. Load them again."))
        }
        try SkillCheckout.validate(source)
        guard SkillLibrary.mayReplace(destination),
              renamex_np(payload.path, destination.path, UInt32(RENAME_EXCL)) == 0 else { throw conflict }
        try SkillUpdater.saveSource(source, for: destination)
        return destination
    }
}
