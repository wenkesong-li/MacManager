import Foundation
import Darwin
import MacCleanKit

public struct ProjectJunkScanner: Sendable {
    public init() {}

    static let walkShare = 0.4
    static let junkNames = ProjectJunkFinder.candidateNames
    private static let metadata: Set<URLResourceKey> = [
        .isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey, .isPackageKey, .contentModificationDateKey
    ]

    public func scan(
        root: URL,
        maxDepth: Int = 6,
        onProgress: (@Sendable (Double) -> Void)? = nil
    ) -> [ProjectJunkItem] {
        guard !Task.isCancelled, Self.isAllowedRoot(root) else { return [] }
        let exclusions = FolderExclusionPreferences.paths
        let nodes = discover(in: root, depth: maxDepth, exclusions: exclusions)
        guard !Task.isCancelled else { return [] }
        let matches = ProjectJunkFinder.find(nodes: nodes)
        onProgress?(Self.walkShare)
        if matches.isEmpty { onProgress?(1) }

        var output: [ProjectJunkItem] = []
        for (offset, item) in matches.enumerated() {
            guard !Task.isCancelled else { return [] }
            let folder = URL(filePath: item.path, directoryHint: .isDirectory)
            if CleanFilter.isActionable(folder, excludedFolders: exclusions), Self.realDirectory(item.path) {
                let size = Self.directoryBytes(folder)
                guard !Task.isCancelled else { return [] }
                output.append(ProjectJunkItem(path: item.path, projectPath: item.projectPath,
                                              kind: item.kind, bytes: size, projectModified: item.projectModified))
            }
            let fraction = Double(offset + 1) / Double(matches.count)
            onProgress?(Self.walkShare + (1 - Self.walkShare) * fraction)
        }
        return output.sorted(by: ProjectJunkFinder.precedes)
    }

    static func isAllowedRoot(_ root: URL) -> Bool {
        guard root.isFileURL else { return false }
        let resolved = normalized(root.resolvingSymlinksInPath())
        let system = ["/System", "/Library", "/Applications", "/usr", "/bin", "/sbin", "/opt",
                      normalized(FileManager.default.homeDirectoryForCurrentUser) + "/Library"]
        return resolved != "/" && !system.contains { PathExclusion.isInside(resolved, root: $0) }
    }

    static func normalized(_ url: URL) -> String {
        let path = url.standardizedFileURL.path(percentEncoded: false)
        return path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
    }

    public func asScanResults(_ items: [ProjectJunkItem]) -> [ScanResult] {
        guard !items.isEmpty else { return [] }
        let files = items.map { item in
            let url = URL(filePath: item.path, directoryHint: .isDirectory)
            return FileItem(url: url, name: url.lastPathComponent, size: item.bytes,
                            allocatedSize: item.bytes, isDirectory: true)
        }
        return [ScanResult(category: .projectJunk, items: files, autoSelect: false)]
    }

    /// List each project once. Retain only manifests and repository boundaries,
    /// and never walk dependencies just to collect their child names.
    private func discover(in root: URL, depth: Int, exclusions: [String]) -> [ProjectTreeNode] {
        let fm = FileManager.default
        let library = Self.normalized(fm.homeDirectoryForCurrentUser) + "/Library"
        var pending = [(root, 0)]
        var nodes: [ProjectTreeNode] = []
        while let (folder, level) = pending.popLast() {
            guard !Task.isCancelled else { return [] }
            let path = Self.normalized(folder)
            guard level < depth, path != library,
                  !exclusions.contains(where: { PathExclusion.isInside(path, root: $0) }),
                  let children = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(Self.metadata))
            else { continue }

            var markers: [String] = []
            var rules: [String] = []
            for entry in children {
                guard !Task.isCancelled else { return [] }
                let name = entry.lastPathComponent
                if name == ".git" { markers.append(name); continue }
                guard let values = try? entry.resourceValues(forKeys: Self.metadata),
                      values.isSymbolicLink != true else { continue }
                if values.isRegularFile == true {
                    if ProjectJunkFinder.manifestNames.contains(name) { markers.append(name) }
                    if name == ".gitignore" { rules = Self.readIgnore(entry) }
                    continue
                }
                guard values.isDirectory == true, values.isPackage != true else { continue }
                if Self.junkNames.contains(name) {
                    let candidate = Self.normalized(entry)
                    guard !PathExclusion.isExcluded(path: candidate, by: exclusions) else { continue }
                    let venv = (name == "venv" || name == ".venv") && Self.hasConfig(entry)
                    nodes.append(ProjectTreeNode(path: candidate, bytes: 0, modified: values.contentModificationDate,
                                                 childNames: venv ? ["pyvenv.cfg"] : []))
                } else if !name.hasPrefix("."), level + 1 < depth {
                    pending.append((entry, level + 1))
                }
            }
            let date = try? folder.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            nodes.append(ProjectTreeNode(path: path, bytes: 0, modified: date,
                                         childNames: markers, gitignoreLines: rules))
        }
        return nodes
    }

    private static func hasConfig(_ folder: URL) -> Bool {
        var info = stat()
        return lstat(folder.appending(path: "pyvenv.cfg").path(percentEncoded: false), &info) == 0
            && info.st_mode & S_IFMT == S_IFREG
    }

    private static func realDirectory(_ path: String) -> Bool {
        var info = stat()
        return lstat(path, &info) == 0 && info.st_mode & S_IFMT == S_IFDIR
    }

    private static func readIgnore(_ url: URL) -> [String] {
        let fd = Darwin.open(url.path(percentEncoded: false), O_RDONLY | O_CLOEXEC | O_NONBLOCK | O_NOFOLLOW)
        guard fd >= 0 else { return [] }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        let limit = 256 * 1024
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              let bytes = try? handle.read(upToCount: limit + 1), bytes.count <= limit,
              let text = String(data: bytes, encoding: .utf8) else { return [] }
        return text.split(whereSeparator: \.isNewline).map(String.init)
    }

    static func directoryBytes(_ url: URL) -> UInt64 {
        let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey, .isRegularFileKey, .linkCountKey, .isSymbolicLinkKey]
        guard let files = FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys)) else { return 0 }
        var links = HardLinkTracker()
        var bytes: UInt64 = 0
        for case let file as URL in files {
            if Task.isCancelled { return 0 }
            guard let info = try? file.resourceValues(forKeys: keys), info.isRegularFile == true,
                  info.isSymbolicLink != true, links.shouldCount(file, linkCount: info.linkCount) else { continue }
            let (sum, overflow) = bytes.addingReportingOverflow(UInt64(clamping: info.totalFileAllocatedSize ?? 0))
            bytes = overflow ? .max : sum
        }
        return bytes
    }
}
