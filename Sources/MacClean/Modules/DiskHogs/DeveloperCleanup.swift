import AppKit
import Darwin
import MacCleanKit

enum DeveloperCleanup {
    /// Captured alongside FileItem. Parent timestamps are deliberately omitted:
    /// moving a sibling from the same batch must not invalidate this entry.
    struct Location: Equatable, Sendable {
        private struct Node: Equatable, Sendable {
            let device: dev_t
            let inode: ino_t
            let generation: UInt32
            let birthSeconds: Int
            let birthNanos: Int
        }

        private let chain: [Node]
        private let size: off_t
        private let modifiedSeconds: Int
        private let modifiedNanos: Int
        private let changedSeconds: Int
        private let changedNanos: Int

        init?(_ url: URL) {
            // Standardizing adds a trailing slash to existing directories.
            // Compare filesystem paths so both URL spellings use the same parent chain.
            let path = url.path
            guard url.isFileURL, path.hasPrefix("/"), path != "/", !path.contains("\0"),
                  url.standardizedFileURL.path == path else { return nil }
            var nodes: [Node] = []
            var current = ""
            var info = stat()
            for part in path.split(separator: "/") {
                guard part != ".", part != ".." else { return nil }
                current += "/" + part
                guard lstat(current, &info) == 0, info.st_ino != 0 else { return nil }
                let type = info.st_mode & S_IFMT
                guard type == S_IFDIR || (current == path && type == S_IFREG) else { return nil }
                nodes.append(Node(device: info.st_dev, inode: info.st_ino, generation: info.st_gen,
                                  birthSeconds: info.st_birthtimespec.tv_sec, birthNanos: info.st_birthtimespec.tv_nsec))
            }
            guard current == path, info.st_uid == getuid() else { return nil }
            chain = nodes
            size = info.st_size
            modifiedSeconds = info.st_mtimespec.tv_sec
            modifiedNanos = info.st_mtimespec.tv_nsec
            changedSeconds = info.st_ctimespec.tv_sec
            changedNanos = info.st_ctimespec.tv_nsec
        }
    }

    static func moveToTrash(_ entries: [DeveloperInventory.Entry], engine: CleaningEngine) async -> String {
        var moved = 0
        var failed = 0
        var reasons: [String] = []
        var seen: Set<String> = []
        func note(_ name: String, _ reason: String) {
            if reasons.count < 4 { reasons.append("\(name) · \(reason)") }
        }

        for entry in entries {
            if Task.isCancelled || AppOperationActivity.shared.isPreparingUpdate {
                note(entry.name, L10n.tr("操作已中止", "Operation interrupted"))
                break
            }
            switch entry.kind {
            case .installed:
                note(entry.name, L10n.tr("已安装的开发工具仅供查看", "Installed tools are read-only"))
                continue
            case .cache, .installer: break
            }

            guard !entry.partial, let file = entry.file, let location = entry.location,
                  file.url == entry.url, !file.isSymlink, file.inode != 0,
                  DeveloperInventory.isRemovablePath(entry.url, kind: entry.kind),
                  seen.insert(entry.id).inserted else {
                note(entry.name, L10n.tr("重复、未完整扫描或不在清理范围内", "Duplicate, incomplete scan or unsupported path"))
                continue
            }
            do {
                try SafetyGuard().validatePath(file.url)
            } catch {
                note(entry.name, error.localizedDescription)
                continue
            }
            if case .cache = entry.kind, await isInUse(entry) {
                note(entry.name, L10n.tr("请先退出相关应用再重试", "Quit the associated application first"))
                continue
            }

            // A fresh URL avoids reading NSURL resource values cached at scan time.
            let url = URL(fileURLWithPath: file.url.path, isDirectory: file.isDirectory)
            guard location == Location(url), let current = TargetedScanner.fileItem(at: url),
                  !current.isSymlink, current.isDirectory == file.isDirectory,
                  current.deviceID == file.deviceID, current.inode == file.inode,
                  current.creationDate == file.creationDate, current.size == file.size,
                  let modified = file.modificationDate, current.modificationDate == modified,
                  entry.modified == nil || entry.modified == modified else {
                note(entry.name, L10n.tr("文件或上级目录已变动，请刷新", "Item or parent changed. Refresh the list."))
                continue
            }

            // Validate one entry at a time, including after a prior system prompt.
            let result = await CleanActions.executeUserClean(items: [file], selectedItems: [file.url], engine: engine)
            if result.removedCount == 1 {
                moved += 1
            } else if let error = result.errors.first {
                failed += 1
                note(entry.name, error.error)
            } else if !result.wasCancelled {
                note(entry.name, L10n.tr("文件已不存在或无法移动", "File missing or unavailable"))
            }
            if result.wasCancelled {
                note(entry.name, L10n.tr("操作已取消", "Operation cancelled"))
                break
            }
        }
        let skipped = entries.count - moved - failed
        let summary = L10n.format("已移到废纸篓 \(moved) 项，失败 \(failed) 项，跳过 \(skipped) 项。",
                              "Moved to Trash \(moved), failed \(failed), skipped \(skipped).")
        return ([summary] + reasons).joined(separator: "\n")
    }

    @MainActor
    private static func isInUse(_ entry: DeveloperInventory.Entry) -> Bool {
        let jetBrains = entry.url.pathComponents.contains("JetBrains")
        let expected = entry.bundleID?.lowercased()
        return NSWorkspace.shared.runningApplications.contains { app in
            guard !app.isTerminated, let id = app.bundleIdentifier?.lowercased() else { return false }
            if jetBrains && id.hasPrefix("com.jetbrains.") { return true }
            guard let expected, !expected.isEmpty else { return false }
            return id == expected || id.hasPrefix(expected + ".")
        }
    }
}
