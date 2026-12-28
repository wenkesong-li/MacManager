import Foundation
import CryptoKit
import MacCleanKit

struct SkillFailure: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

struct SkillChange: Identifiable, Sendable {
    let path: String
    let old: Bool
    let new: Bool
    var id: String { path }
    var permissionsOnly = false
    var lineEndingsOnly = false

    var label: String {
        if permissionsOnly { return L10n.tr("执行权限", "File mode") }
        if lineEndingsOnly { return L10n.tr("换行符", "Line endings") }
        if !new { return L10n.tr("移除", "Removed") }
        return old ? L10n.tr("修改", "Changed") : L10n.tr("新增", "Added")
    }
}

/// Owns only a private temporary checkout. Local imports are never deleted.
final class SkillCheckout: Sendable {
    let root: URL
    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false,
                                               attributes: [.posixPermissions: 0o700])
    }
    deinit { try? FileManager.default.removeItem(at: root) }

    struct Tree: Decodable, Sendable {
        let sha: String
        let truncated: Bool
        let tree: [Entry]
        struct Entry: Decodable, Sendable {
            let path: String
            let mode: String
            let sha: String
            let size: Int?
        }
    }

    struct RateLimited: Error {}

    private static func validate(_ response: URLResponse, url: URL) throws {
        let status = (response as? HTTPURLResponse)?.statusCode
        guard status == 200, response.url?.host == url.host else {
            if status == 403 || status == 429 {
                if url.host == "api.github.com" && (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "X-RateLimit-Remaining") == "0" {
                    throw RateLimited()
                }
                throw SkillFailure(L10n.tr("GitHub 限制了请求，请稍后重试。", "GitHub rate limit reached. Try again later."))
            }
            throw SkillFailure(L10n.tr("请检查公开仓库及文件路径。", "Check the public repository and file path.") + " HTTP " + String(status ?? 0))
        }
    }

    static func validate(_ source: SkillSource) throws {
        let parts = source.repository.components(separatedBy: "/")
        let validPart = { (s: String) in
            !s.isEmpty && ![".", "..", ".git"].contains(s.lowercased()) && !s.hasPrefix("-") &&
            s.utf8.allSatisfy { (48...57).contains($0) || (65...90).contains($0) ||
                (97...122).contains($0) || [45, 46, 95].contains($0) }
        }
        let requested = source.path.components(separatedBy: "/")
        guard parts.count == 2, parts.allSatisfy(validPart), parts.allSatisfy({ !$0.hasPrefix(".") }),
              source.repository.utf8.count < 200, source.path.utf8.count < 2048,
              source.ref.map({ validPart($0) && $0.utf8.count < 256 }) ?? true,
              source.path.isEmpty || requested.allSatisfy({ component in
                  if component == "*" { return true }
                  return !component.isEmpty && ![".", "..", ".git"].contains(component.lowercased()) &&
                      component.unicodeScalars.allSatisfy {
                          CharacterSet.alphanumerics.contains($0) || "-_. ".unicodeScalars.contains($0)
                      }
              })
        else { throw SkillFailure(L10n.tr("请填写 GitHub 的所有者/仓库和相对目录。", "Use a GitHub owner/repository and a relative folder.")) }

    }

    static func session() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpMaximumConnectionsPerHost = 6
        config.urlCredentialStorage = nil
        config.timeoutIntervalForRequest = 25
        config.timeoutIntervalForResource = 90
        return URLSession(configuration: config)
    }

    static func loadTree(_ repository: String, ref: String, session: URLSession) async throws -> Tree {
        let api = URL(string: "https://api.github.com/repos/")!
            .appendingPathComponent(repository + "/git/trees/" + ref)
            .appending(queryItems: [URLQueryItem(name: "recursive", value: "1")])
        let (data, response) = try await session.data(from: api)
        try validate(response, url: api)
        return try JSONDecoder().decode(Tree.self, from: data)
    }

    private actor TransferLimit {
        private var remaining = 256 * 1024 * 1024
        func reserve(_ count: Int) throws {
            guard count >= 0 && count <= remaining else {
                throw SkillFailure(L10n.tr("Skill 大小超过 256 MB。", "Skill exceeds 256 MB."))
            }
            remaining -= count
        }
    }

    // GitHub lists blob IDs in its tree response. Match those IDs locally to
    // avoid downloading thousands of unchanged files. No local data is sent.
    fileprivate static func blobID(_ data: Data) -> String {
        var hash = Insecure.SHA1()
        hash.update(data: Data("blob \(data.count)\0".utf8))
        hash.update(data: data)
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }

    struct Plan: Sendable {
        let source: SkillSource
        let revision: String
        let prefix: String
        let files: [Tree.Entry]
    }

    static func plan(_ source: SkillSource, index: SkillIndex) async throws -> Plan {
        try Task.checkCancellation()
        try Self.validate(source)
        let requested = source.path.components(separatedBy: "/")
        let tree = try await index.tree(for: source)
        let invalid = SkillFailure(L10n.tr("目录不完整、包含链接或超出限制。请改用本地文件夹。", "Incomplete, linked or oversized tree. Use a local folder."))
        guard !tree.truncated, tree.sha.count == 40, tree.sha.allSatisfy(\.isHexDigit) else { throw invalid }

        var resolved = source
        if requested.contains("*") {
            let matches = tree.tree.compactMap { entry -> String? in
                guard entry.path.hasSuffix("/SKILL.md") || entry.path == "SKILL.md" else { return nil }
                let path = entry.path.components(separatedBy: "/")
                guard path.count == requested.count + 1, path.last == "SKILL.md",
                      zip(path, requested).allSatisfy({ $1 == "*" || $0 == $1 }) else { return nil }
                return path.dropLast().joined(separator: "/")
            }
            guard matches.count == 1, let match = matches.first else {
                throw SkillFailure(L10n.tr("无法唯一匹配 Skill，请输入准确的仓库目录。", "Specify an exact repository folder for this skill."))
            }
            resolved.path = match
        }
        let prefix = resolved.path.isEmpty ? "" : resolved.path + "/"
        let files = tree.tree.filter { $0.path.hasPrefix(prefix) && $0.mode != "040000" }
        guard files.contains(where: { $0.path == prefix + "SKILL.md" }) else {
            throw SkillFailure(L10n.tr("该目录没有 SKILL.md，请核对路径。", "No SKILL.md at that path."))
        }
        guard files.count <= 9000 else { throw invalid }
        var budget = 256 * 1024 * 1024
        for file in files {
            try Task.checkCancellation()
            let size = file.size ?? 0  // Git ls-tree without blobs omits the size.
            guard ["100644", "100755"].contains(file.mode), size >= 0, size <= budget,
                  file.path.components(separatedBy: "/").allSatisfy({
                      !$0.isEmpty && ![".", "..", ".git"].contains($0.lowercased()) && !$0.contains("\0")
                  }) else { throw invalid }
            budget -= size
        }

        return Plan(source: resolved, revision: tree.sha, prefix: prefix, files: files)
    }

    func fetch(_ plan: Plan, local: URL? = nil, index: SkillIndex) async throws {
        let session = index.session
        let invalid = SkillFailure(L10n.tr("下载的 Skill 文件与仓库记录不符。", "Downloaded skill files do not match the repository."))
        // Pin every blob to the tree we just inspected, even if HEAD moves.
        let base = URL(string: "https://raw.githubusercontent.com/")!
            .appendingPathComponent(plan.source.repository + "/" + plan.revision)
        let limit = TransferLimit()
        let concurrency = index.fileConcurrency
        try await withThrowingTaskGroup(of: Void.self) { group in
            for (index, file) in plan.files.enumerated() {
                try Task.checkCancellation()
                if index >= concurrency { try await group.next() }
                let relative = String(file.path.dropFirst(plan.prefix.count))
                let existing = local?.appendingPathComponent(relative)
                let target = root.appendingPathComponent(relative)
                try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                group.addTask {
                    try Task.checkCancellation()
                    let data: Data
                    if let existing, existing.path == existing.resolvingSymlinksInPath().path,
                       let info = try? existing.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                       info.isRegularFile == true, let count = info.fileSize, count <= 256 * 1024 * 1024,
                       file.size == nil || count == file.size,
                       let bytes = try? Data(contentsOf: existing), Self.blobID(bytes) == file.sha {
                        try await limit.reserve(bytes.count)
                        data = bytes
                    } else {
                        let url = base.appendingPathComponent(file.path)
                        let (temp, response) = try await session.download(from: url)
                        defer { try? FileManager.default.removeItem(at: temp) }
                        try Self.validate(response, url: url)
                        guard let count = try temp.resourceValues(forKeys: [.fileSizeKey]).fileSize,
                              file.size == nil || count == file.size else { throw invalid }
                        try await limit.reserve(count)
                        data = try Data(contentsOf: temp)
                        guard Self.blobID(data) == file.sha else { throw invalid }
                    }
                    try Task.checkCancellation()
                    try data.write(to: target, options: .withoutOverwriting)
                    if file.mode == "100755" {
                        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: target.path)
                    }
                }
            }
            try await group.waitForAll()
        }
    }
}

/// A fresh index per user-initiated check pins all skills from the same
/// repository to one revision. Cache failures as well as successes.
actor SkillIndex {
    nonisolated let session = SkillCheckout.session()
    nonisolated let batch: Bool
    nonisolated var fileConcurrency: Int { batch ? 2 : 5 }
    private var requests = [String: Task<SkillCheckout.Tree, Error>]()
    private var limited = false
    private var cancelled = false

    init(batch: Bool = false) { self.batch = batch }

    deinit { session.invalidateAndCancel() }

    func cancel() {
        guard !cancelled else { return }
        cancelled = true
        for task in requests.values { task.cancel() }
        requests.removeAll()
        session.invalidateAndCancel()
    }

    func tree(for source: SkillSource) async throws -> SkillCheckout.Tree {
        try Task.checkCancellation()
        guard !cancelled else { throw CancellationError() }
        try SkillCheckout.validate(source)
        let ref = source.ref ?? "HEAD"
        let key = source.repository.lowercased() + "/" + ref
        // Publish the task before the first suspension. Caching just its
        // result allows simultaneous checks to fetch different revisions.
        let request: Task<SkillCheckout.Tree, Error>
        if let existing = requests[key] {
            request = existing
        } else {
            request = Task {
                try Task.checkCancellation()
                do {
                    if limited { throw SkillCheckout.RateLimited() }
                    return try await SkillCheckout.loadTree(source.repository, ref: ref, session: session)
                } catch is SkillCheckout.RateLimited {
                    limited = true
                    try Task.checkCancellation()
                    return try await SkillGitTree.load(source)
                }
            }
            requests[key] = request
        }

        // A single inspection owns its request. In a batch, cancellation is
        // coordinated by the parent to avoid cancelling another skill's read.
        return try await withTaskCancellationHandler {
            let value = try await request.value
            try Task.checkCancellation()
            return value
        } onCancel: {
            if !self.batch { request.cancel() }
        }
    }
}

struct SkillReview: Sendable, Identifiable {
    let id = UUID()
    let skill: InstalledSkill
    let source: SkillSource?
    let checkout: SkillCheckout?
    let folder: URL
    let manifest: SkillManifest
    let before: [String: String]
    let after: [String: String]
    let changes: [SkillChange]
}

enum SkillUpdater {
    private static var fm: FileManager { FileManager.default }
    private static func sourceKey(_ url: URL) -> String { "skillSource:" + url.path }

    static func savedSource(for url: URL) -> SkillSource? {
        guard let data = UserDefaults.standard.data(forKey: sourceKey(url)) else { return nil }
        return try? JSONDecoder().decode(SkillSource.self, from: data)
    }

    static func saveSource(_ source: SkillSource, for url: URL) throws {
        try SkillCheckout.validate(source)
        UserDefaults.standard.set(try JSONEncoder().encode(source), forKey: sourceKey(url))
    }

    /// A nil size denotes a directory. Both checks and update-time snapshots
    /// use the same traversal rules, including hidden files and empty folders.
    @discardableResult
    private static func walk(_ root: URL, inspect: (URL, String, Int?, Int) throws -> Bool) throws -> Bool {
        let invalid = SkillFailure(L10n.tr("更新已暂停。目录内含链接、仓库、特殊文件、不可读项目或超过 256 MB。", "Update paused. Check for links, repositories, special files, unreadable entries or a folder over 256 MB."))
        var count = 0
        var size = 0
        func visit(_ directory: URL, _ prefix: String) throws -> Bool {
            guard prefix.utf8.count < 2048 else { throw invalid }
            for item in try fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) {
                try Task.checkCancellation()
                let name = item.lastPathComponent
                let path = prefix + name
                let attributes = try fm.attributesOfItem(atPath: item.path)
                count += 1
                guard name.lowercased() != ".git", count <= 10_000 else { throw invalid }
                switch attributes[.type] as? FileAttributeType {
                case .typeDirectory:
                    guard try inspect(item, path + "/", nil, 0), try visit(item, path + "/") else { return false }
                case .typeRegular:
                    let bytes = (attributes[.size] as? NSNumber)?.intValue ?? 0
                    guard bytes >= 0, bytes <= 256 * 1024 * 1024 - size else { throw invalid }
                    size += bytes
                    let executable = ((attributes[.posixPermissions] as? NSNumber)?.intValue ?? 0) & 0o111
                    if try !inspect(item, path, bytes, executable) { return false }
                default: throw invalid
                }
            }
            return true
        }
        return try visit(root, "")
    }

    static func snapshot(_ root: URL) throws -> [String: String] {
        var files = [String: String]()
        try walk(root) { item, path, size, executable in
            if size != nil {
                let digest = SHA256.hash(data: try Data(contentsOf: item, options: .mappedIfSafe))
                files[path] = "\(executable):" + Data(digest).base64EncodedString()
            } else {
                files[path] = "directory"
            }
            return true
        }
        return files
    }

    // Avoid building a second on-disk copy and hashing it again when the
    // installed files, permissions and directory structure already match.
    private static func matches(_ root: URL, plan: SkillCheckout.Plan) throws -> Bool {
        var expected = [String: SkillCheckout.Tree.Entry]()
        var folders = Set<String>()
        for file in plan.files {
            try Task.checkCancellation()
            let path = String(file.path.dropFirst(plan.prefix.count))
            guard expected.updateValue(file, forKey: path) == nil else { return false }
            for i in path.indices where path[i] == "/" { folders.insert(String(path[...i])) }
        }
        let same = try walk(root) { url, path, size, executable in
            guard let size else { return folders.remove(path) != nil }
            guard let file = expected.removeValue(forKey: path),
                  file.size == nil || file.size == size,
                  executable == (file.mode == "100755" ? 0o111 : 0) else { return false }
            let bytes = try Data(contentsOf: url, options: .mappedIfSafe)
            return SkillCheckout.blobID(bytes) == file.sha
        }
        return same && folders.isEmpty && expected.isEmpty
    }

    private static func validateTarget(_ skill: InstalledSkill) throws {
        try Task.checkCancellation()
        guard !skill.readOnly, SkillLibrary.mayReplace(skill.directory) else {
            throw SkillFailure(L10n.tr("这个 Skill 由其他工具管理，无法直接替换。", "This skill is managed externally."))
        }
    }

    static func prepareIfChanged(_ skill: InstalledSkill, source: SkillSource? = nil,
                                 index: SkillIndex = SkillIndex()) async throws -> SkillReview? {
        try validateTarget(skill)
        let plan = try await SkillCheckout.plan(source ?? skill.source, index: index)
        if try matches(skill.directory, plan: plan),
           SkillManifest(directory: skill.directory)?.name == skill.manifest.name { return nil }
        let checkout = try SkillCheckout()
        try await checkout.fetch(plan, local: skill.directory, index: index)
        let review = try compare(skill, candidate: checkout.root, source: plan.source, checkout: checkout)
        return review.changes.isEmpty ? nil : review
    }

    static func prepareLocal(_ skill: InstalledSkill, local: URL) async throws -> SkillReview {
        try validateTarget(skill)
        let candidate = local.resolvingSymlinksInPath()
        let target = skill.directory.standardizedFileURL.path + "/"
        guard !target.hasPrefix(candidate.path + "/"), !(candidate.path + "/").hasPrefix(target) else {
            throw SkillFailure(L10n.tr("更新来源与安装目录不能重叠。", "The source and installed skill must not overlap."))
        }
        return try compare(skill, candidate: candidate, source: nil, checkout: nil)
    }

    private static func compare(_ skill: InstalledSkill, candidate: URL, source: SkillSource?, checkout: SkillCheckout?) throws -> SkillReview {
        guard let manifest = SkillManifest(directory: candidate),
              manifest.name == skill.manifest.name, !manifest.name.isEmpty,
              SkillManifest(directory: skill.directory)?.name == manifest.name else {
            throw SkillFailure(L10n.tr("未找到 SKILL.md，或文件中的 name 与本机不一致。", "Missing SKILL.md or a different skill name."))
        }
        try Task.checkCancellation()
        let before = try snapshot(skill.directory)
        let after = try snapshot(candidate)
        if before.contains(where: { path, value in
            let file = path.split(separator: "/").last?.lowercased() ?? ""
            return [".env", ".env.local"].contains(file) && after[path] != value
        }) {
            throw SkillFailure(L10n.tr("更新会覆盖或移除本机环境配置。请保留配置并手动合并。", "Update would overwrite local environment settings. Preserve them and merge manually."))
        }
        let changes = Set(before.keys).union(after.keys).sorted().compactMap { path -> SkillChange? in
            guard before[path] != after[path] else { return nil }
            var change = SkillChange(path: path, old: before[path] != nil, new: after[path] != nil)
            if let lhs = before[path], let rhs = after[path], !path.hasSuffix("/") {
                if lhs.split(separator: ":").last == rhs.split(separator: ":").last {
                    change.permissionsOnly = true
                } else if lhs.split(separator: ":").first == rhs.split(separator: ":").first,
                          let a = normalizedText(skill.directory.appendingPathComponent(path)),
                          let b = normalizedText(candidate.appendingPathComponent(path)) {
                    change.lineEndingsOnly = a == b
                }
            }
            return change
        }
        return SkillReview(skill: skill, source: source, checkout: checkout, folder: candidate, manifest: manifest,
                           before: before, after: after, changes: changes)
    }

    private static func normalizedText(_ url: URL) -> Data? {
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size < 2_000_000,
              let text = try? String(contentsOf: url, encoding: .utf8), !text.contains("\0") else { return nil }
        var normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
        if normalized.hasSuffix("\n") { normalized.removeLast() }
        return Data(normalized.utf8)
    }

    static func lastBackup(for directory: URL) -> URL? {
        guard let path = UserDefaults.standard.string(forKey: "skillBackup:" + directory.path) else { return nil }
        let url = URL(fileURLWithPath: path).standardizedFileURL
        let legacy = SkillLibrary.home.appendingPathComponent("Library/Application Support/Mac Sai/Skill Backups")
        guard [backups, legacy].contains(where: { url.path.hasPrefix($0.path + "/") }),
              fm.fileExists(atPath: url.path) else { return nil }
        return url
    }

    static var backups: URL {
        SkillLibrary.home.appendingPathComponent("Library/Application Support/Mac Manager/Skill Backups")
    }

    // Stage on the destination volume and exchange both directories atomically.
    // Fail closed on concurrent changes. A verified copy stays outside all skill roots.
    static func apply(_ review: SkillReview) throws -> URL {
        let target = review.skill.directory
        let changed = SkillFailure(L10n.tr("目录内容有变化，请重新检查。", "Files changed. Check again before updating."))
        guard !review.changes.isEmpty, !review.skill.readOnly, SkillLibrary.mayReplace(target),
              (try? review.folder.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false,
              try snapshot(target) == review.before, try snapshot(review.folder) == review.after else { throw changed }
        let parent = target.deletingLastPathComponent()
        let stage = parent.appendingPathComponent(".macmanager-" + UUID().uuidString)
        let backup = backups.appendingPathComponent(UUID().uuidString).appendingPathComponent(target.lastPathComponent)
        try fm.createDirectory(at: backup.deletingLastPathComponent(), withIntermediateDirectories: true,
                               attributes: [.posixPermissions: 0o700])
        try fm.copyItem(at: target, to: backup)
        var swapped = false
        defer { if !swapped { try? fm.removeItem(at: stage) } }
        try fm.copyItem(at: review.folder, to: stage)
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: stage.path)
        guard try snapshot(backup) == review.before, try snapshot(stage) == review.after,
              SkillLibrary.mayReplace(target), try snapshot(target) == review.before else { throw changed }
        guard renamex_np(target.path, stage.path, UInt32(RENAME_SWAP)) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        swapped = true
        // Never discard an unreviewed edit that arrived during the swap.
        if (try? snapshot(stage)) == review.before {
            try? fm.removeItem(at: stage)
        } else {
            throw SkillFailure(L10n.tr("更新时检测到并发修改，原目录保留在 ", "Concurrent edit during update. Previous folder retained at ") + stage.path)
        }
        UserDefaults.standard.set(backup.path, forKey: "skillBackup:" + target.path)
        if let source = review.source, let data = try? JSONEncoder().encode(source) {
            UserDefaults.standard.set(data, forKey: sourceKey(target))
        }
        return backup
    }
}
