import AppKit
import Darwin
import MacCleanKit

enum AIBuildInventory {
    typealias Candidate = AIBuildDiscovery.Candidate
    typealias Location = DeveloperCleanup.Location

    struct Entry: Identifiable, Sendable {
        let candidate: Candidate
        let file: FileItem
        let location: Location?
        let retained: Location?
        let audit: DeveloperInventory.BuildAudit?
        let modified: Date
        let bytes: UInt64
        let partial: Bool
        let lock: String?

        var id: String { candidate.id }
        var canMove: Bool { lock == nil && location != nil && !partial && !candidate.isProtected && !candidate.inspectOnly }
        var sizeLabel: String { (partial ? "≥ " : "") + FileSizeFormatter.format(bytes) }
        var oldPackage: Bool { candidate.kind == .package && !candidate.isProtected }
        var name: String {
            candidate.kind == .package ? file.name : candidate.project
        }
    }

    struct Report: Sendable {
        let entries: [Entry]
        let directoryCount: Int
        let incompleteCount: Int
    }

    @MainActor
    private static func activeApps() -> Set<String> {
        Set(NSWorkspace.shared.runningApplications.compactMap { $0.isTerminated ? nil : $0.bundleIdentifier?.lowercased() })
    }

    private static func measure(_ candidate: Candidate, active: Set<String>) -> Entry? {
        let url = URL(fileURLWithPath: candidate.url.path, isDirectory: candidate.kind != .package)
        guard !Task.isCancelled, (try? SafetyGuard().validatePath(url)) != nil,
              let location = Location(url), let file = TargetedScanner.fileItem(at: url),
              !file.isSymlink, file.inode != 0, file.isDirectory == (candidate.kind != .package),
              var modified = file.modificationDate else { return nil }
        var audit: DeveloperInventory.BuildAudit?
        var bytes = file.allocatedSize
        var partial = false
        var lock: String?
        let retained = candidate.latestURL.flatMap { Location($0) }
        if file.isDirectory {
            guard let result = DeveloperInventory.measureBuildDirectory(url) else { return nil }
            bytes = result.bytes
            audit = result.audit
            partial = result.partial
            modified = max(modified, result.audit.newest)
            if result.protected {
                lock = L10n.tr("含保留文件", "Protected contents")
            } else if partial {
                lock = L10n.tr("统计不完整", "Incomplete scan")
            } else if candidate.inspectOnly {
                lock = L10n.tr("仅供查看", "View only")
            } else if let id = candidate.bundleID?.lowercased(),
                      active.contains(where: { $0 == id || $0.hasPrefix(id + ".") }) {
                lock = L10n.tr("应用运行中", "App running")
            } else if modified.timeIntervalSinceNow > -600 {
                lock = L10n.tr("10 分钟内有写入", "Written in the last 10 min")
            }
        } else if candidate.isProtected {
            lock = L10n.tr("保留最新版", "Keep latest")
        } else if retained == nil || candidate.latestURL?.path == url.path {
            lock = L10n.tr("未核实保留版", "Latest unverified")
        }
        guard !Task.isCancelled else { return nil }
        if Location(url) != location { lock = L10n.tr("扫描中有变化", "Changed during scan") }
        return Entry(candidate: candidate, file: file, location: location, retained: retained, audit: audit,
                     modified: modified, bytes: bytes, partial: partial, lock: lock)
    }

    static func scan(folders: [URL], full: Bool, progress: @escaping @Sendable (Int, Int) -> Void) async -> Report {
        let discovery = AIBuildDiscovery.discover(folders: folders, full: full) { count in progress(count, 0) }
        let candidates = discovery.candidates
        let active = await activeApps()
        return await withTaskGroup(of: Entry?.self) { group in
            var incomplete = discovery.incompleteCount
            var next = candidates.makeIterator()
            var results: [Entry] = []
            var count = 0
            for _ in 0..<4 {
                guard let item = next.next() else { break }
                group.addTask(priority: .utility) { measure(item, active: active) }
            }
            for await item in group {
                if Task.isCancelled {
                    group.cancelAll()
                    return Report(entries: [], directoryCount: discovery.directoryCount, incompleteCount: incomplete)
                }
                if let item {
                    if item.bytes > 0 || item.partial { results.append(item) }
                    if item.partial { incomplete += 1 }
                } else {
                    incomplete += 1
                }
                count += 1
                if count % 8 == 0 || count == candidates.count { progress(count, candidates.count) }
                if let item = next.next() {
                    group.addTask(priority: .utility) { measure(item, active: active) }
                }
            }
            results.sort { lhs, rhs in
                if lhs.canMove != rhs.canMove { return lhs.canMove }
                if lhs.oldPackage != rhs.oldPackage { return lhs.oldPackage }
                if lhs.bytes != rhs.bytes { return lhs.bytes > rhs.bytes }
                return lhs.id < rhs.id
            }
            return Report(entries: results, directoryCount: discovery.directoryCount, incompleteCount: incomplete)
        }
    }

    /// Only the current user's open paths and process names are inspected.
    /// No command arguments, file contents or persistent process logs.
    private struct Usage {
        var paths = Set<String>()
        var builds = Set<String>()
        private static let compilers = ["swift", "xcodebuild", "xcbuild", "clang", "cargo", "rustc", "cmake",
                                        "make", "ninja", "java", "gradle", "mvn", "node", "vite", "go", "esbuild"]

        static func snapshot() async -> Usage? {
            let result = await BoundedProcess.run("/usr/sbin/lsof", ["-nP", "-a", "-u", String(getuid()), "-F0pcfn"],
                                                  timeout: .seconds(6))
            guard case .exited(0, let data, _) = result, !data.isEmpty else { return nil }
            var usage = Usage()
            var building = false
            var cwd = false
            for token in data.split(separator: 0) {
                let field = token.drop(while: { $0 == 10 })
                switch field.first {
                case 112: building = false; cwd = false // p
                case 99: // c
                    let name = String(decoding: field.dropFirst(), as: UTF8.self).lowercased()
                    building = compilers.contains(where: name.hasPrefix)
                case 102: cwd = field.dropFirst().elementsEqual("cwd".utf8) // f
                case 110 where field.dropFirst().first == 47: // n/
                    let path = SafetyGuard.canonicalizeMacOSFirmlinks(String(decoding: field.dropFirst(), as: UTF8.self))
                    usage.paths.insert(path)
                    if cwd && building { usage.builds.insert(path) }
                default: break
                }
            }
            return usage.paths.isEmpty ? nil : usage
        }

        func busy(_ candidate: Candidate) -> Bool {
            let path = SafetyGuard.canonicalizeMacOSFirmlinks(candidate.url.path)
            if paths.contains(path) { return true }
            if candidate.kind != .package {
                let prefix = path + "/"
                if paths.contains(where: { $0.hasPrefix(prefix) }) { return true }
            }
            guard let root = candidate.projectRoot else { return false }
            return builds.contains { PathExclusion.isInside($0, root: root.path) }
        }
    }

    static func moveToTrash(_ entries: [Entry], folders: [URL], full: Bool, engine: CleaningEngine,
                            progress: @escaping @Sendable (Int) -> Void) async -> String {
        let candidates = AIBuildDiscovery.discover(folders: folders, full: full).candidates
        let current = Dictionary(candidates.map { ($0.id, $0) }, uniquingKeysWith: { lhs, _ in lhs })
        var seen = Set<String>()
        var moved = 0
        var failed = 0
        var reasons: [String] = []
        var usage: Usage?
        var checked = Date.distantPast
        func skip(_ message: String) { if reasons.count < 3 { reasons.append(message) } }

        for (index, entry) in entries.enumerated() {
            guard !Task.isCancelled, !AppOperationActivity.shared.isPreparingUpdate else { break }
            progress(index + 1)
            guard entry.canMove, seen.insert(entry.id).inserted,
                  let candidate = current[entry.id], candidate == entry.candidate, !candidate.isProtected else {
                skip(entry.name + L10n.tr(" · 清理范围已变化", " · No longer eligible"))
                continue
            }
            if Date().timeIntervalSince(checked) > 2 {
                usage = await Usage.snapshot()
                checked = Date()
            }
            guard let usage else {
                skip(L10n.tr("无法确认文件占用，已停止清理。", "Unable to verify open files. Cleanup stopped."))
                break
            }
            guard !usage.busy(candidate) else {
                skip(entry.name + L10n.tr(" · 正在使用", " · In use"))
                continue
            }
            guard let now = measure(candidate, active: await activeApps()), now.canMove,
                  now.retained == entry.retained, now.location == entry.location, now.audit == entry.audit,
                  now.bytes == entry.bytes, now.file.inode == entry.file.inode, now.modified == entry.modified,
                  !Task.isCancelled, !AppOperationActivity.shared.isPreparingUpdate else {
                skip(entry.name + L10n.tr(" · 文件已变化或正在使用", " · Changed or busy"))
                continue
            }
            let result = await CleanActions.executeUserClean(items: [now.file], selectedItems: [now.file.url], engine: engine)
            moved += result.removedCount
            if let error = result.errors.first {
                failed += 1
                skip(entry.name + " · " + error.error)
            }
            if result.wasCancelled { break }
        }
        let skipped = entries.count - moved - failed
        let summary = L10n.format("已移到废纸篓 \(moved) 项，跳过 \(skipped) 项，失败 \(failed) 项。",
                              "Moved to Trash \(moved), skipped \(skipped), failed \(failed).")
        return ([summary] + reasons).joined(separator: "\n")
    }
}
