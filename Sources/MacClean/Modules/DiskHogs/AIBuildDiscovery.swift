import CManagerArchive
import Darwin
import Foundation
import MacCleanKit

/// Scans known generated outputs, never an entire project or an AI conversation directory.
/// Call on a worker task. Cleanup rediscovery uses the same path and grouping rules.
enum AIBuildDiscovery {
    enum Kind: String, CaseIterable, Sendable { case package, build, cache }

    struct Candidate: Identifiable, Equatable, Sendable {
        let url: URL
        let kind: Kind
        let project: String
        let source: String
        let version: String?
        let latestVersion: String?
        let bundleID: String?
        let latestURL: URL?
        let projectRoot: URL?

        var id: String { url.path }
        var isProtected: Bool { kind == .package && (version == nil || version == latestVersion) }
    }

    private static let home = MCConstants.home
    private static let outputs: Set<String> = [".build", "build", "dist", "dist-electron", "release", "releases",
                                               "out", "artifacts", "packages-out", "installers"]
    private static let ignored: Set<String> = ["node_modules", "vendor", "Pods", "Carthage", "venv", "__pycache__",
                                              "src", "Sources", "Tests", "tests", "target", "assets", "public",
                                              "docs", "data", "Library", "Contents", "DerivedData", "fixtures",
                                              "sessions", "backups", "outputs", "resources", "Resources"]
    private static let versionFolder = #"(?i)^(?:windows|win|macos|mac|linux|release)[-_]v?[0-9]+(?:\.[0-9]+){1,3}$"#

    static func acceptsRoot(_ root: URL) -> Bool {
        root.isFileURL && root.path == root.standardizedFileURL.path && root.path != home.path &&
            !root.pathComponents.contains(where: { [".git", ".Trash", "sessions", "archived_sessions",
                                                    "node_modules", "Library", ".ssh", ".claude"].contains($0) }) &&
            (try? root.resourceValues(forKeys: [.volumeIsLocalKey]))?.volumeIsLocal == true
    }

    static func discover(folders: [URL] = []) -> [Candidate] {
        var scan = Scan()
        scan.caches()
        scan.temporaryBuilds()
        let defaults = ["Documents/project", "Documents/Codex", ".codex/worktrees"].map { home.appending(path: $0) }
        for root in folders + defaults {
            guard !Task.isCancelled else { return [] }
            guard acceptsRoot(root), scan.directory(root)
            else { continue }
            scan.walk(root, depth: 0)
        }
        guard !Task.isCancelled else { return [] }
        return scan.results()
    }

    private struct Scan {
        let excluded = FolderExclusionPreferences.paths
        var visited: Set<String> = []
        var items: [String: Candidate] = [:]
        var packages: [String: Package] = [:]
        var packageChecks = 0

        func skipped(_ url: URL) -> Bool {
            excluded.contains { PathExclusion.isInside(url.path, root: $0) }
        }

        // No symlink in any path component, including a selected root or a build-directory alias.
        func matches(_ url: URL, type: mode_t) -> Bool {
            var s = stat()
            return !Task.isCancelled && !skipped(url) && fstatat(AT_FDCWD, url.path, &s, AT_SYMLINK_NOFOLLOW_ANY) == 0 &&
                s.st_mode & S_IFMT == type && s.st_uid == getuid()
        }

        func directory(_ url: URL) -> Bool { matches(url, type: S_IFDIR) }

        /// Bound work per folder. Ignore unreadable or excessively large listings rather
        /// than judging the newest version from a partial list of filenames.
        func children(_ url: URL) -> [String] {
            guard !Task.isCancelled, !skipped(url) else { return [] }
            let fd = open(url.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC)
            guard fd >= 0 else { return [] }
            guard let stream = fdopendir(fd) else { close(fd); return [] }
            defer { closedir(stream) }
            var names: [String] = []
            while !Task.isCancelled && names.count < 4096 {
                errno = 0
                guard let entry = readdir(stream) else { return errno == 0 ? names.sorted() : [] }
                let length = Int(entry.pointee.d_namlen)
                let name = withUnsafeBytes(of: &entry.pointee.d_name) {
                    String(bytes: $0.prefix(length), encoding: .utf8)
                }
                guard let name, name != ".", name != ".." else { continue }
                names.append(name)
            }
            return []
        }

        mutating func add(_ url: URL, project: String, source: String, root: URL? = nil,
                          kind: Kind = .build, owner: String? = nil) {
            guard !PathExclusion.isExcluded(url, by: excluded), directory(url) else { return }
            items[url.path] = Candidate(url: url, kind: kind, project: project,
                                        source: source, version: nil, latestVersion: nil, bundleID: owner,
                                        latestURL: nil, projectRoot: root)
        }

        mutating func caches() {
            // Explicit regenerable subfolders only. No profiles, cookies, storage, models or plugins.
            let apps = [
                ("Codex", "Codex", "com.openai.codex"), ("Claude", "Claude", "com.anthropic.claudefordesktop"),
                ("Cursor", "Cursor", "com.todesktop.230313mzl4w4u92"),
                ("Windsurf", "Windsurf", "com.exafunction.windsurf"),
                ("Antigravity", "Antigravity", "com.google.antigravity"),
                ("DeepSeek Harness", "@deepseek-ai/dsh-desktop", "com.deepseek.dsh")
            ]
            for (name, relative, id) in apps {
                let root = MCConstants.userAppSupport.appending(path: relative)
                var roots = [root]
                if name == "Codex" {
                    roots += [root.appending(path: "Default"), MCConstants.userCaches.appending(path: "Codex/Default")]
                }
                for base in roots {
                    for path in ["Code Cache", "GPUCache", "Cache/Cache_Data", "DawnGraphiteCache",
                                 "DawnWebGPUCache", "GraphiteDawnCache", "GPUPersistentCache"] {
                        add(base.appending(path: path), project: name, source: path, kind: .cache, owner: id)
                    }
                }
            }
            let derived = home.appending(path: "Library/Developer/Xcode/DerivedData")
            for name in children(derived) where name.range(of: #"-[a-z]{28}$"#, options: .regularExpression) != nil {
                let project = derived.appending(path: name)
                guard matches(project.appending(path: "info.plist"), type: S_IFREG) else { continue }
                for path in ["Build/Intermediates.noindex", "Index.noindex"] {
                    add(project.appending(path: path), project: String(name.dropLast(29)),
                        source: "Xcode · DerivedData", owner: "com.apple.dt.Xcode")
                }
            }
        }

        mutating func temporaryBuilds() {
            let roots = [URL(filePath: "/private/tmp"), FileManager.default.temporaryDirectory.resolvingSymlinksInPath()]
            for root in roots {
                for name in children(root) {
                    let mm = name.range(of: #"^mm-[0-9][A-Za-z0-9]*-[A-Za-z0-9]{6,12}$"#, options: .regularExpression) != nil
                    guard mm || name.hasPrefix("macmanager-") || name.hasPrefix("codex-build-") else { continue }
                    let folder = root.appending(path: name)
                    guard directory(folder) else { continue }
                    if mm {
                        let rollback = folder.appending(path: "rollback")
                        for file in children(rollback) where file.hasPrefix("MacManager-") && file.hasSuffix(".dmg") {
                            collect(rollback.appending(path: file), root: nil, group: root.path + "/mm/rollback")
                        }
                    }
                    // A temporary build can contain unrelated working files or recovery copies.
                    // Discover only explicitly named outputs and the checked-out project's products.
                    for relative in ["app", "project", "repo"] {
                        let project = folder.appending(path: relative)
                        if directory(project) { walk(project, depth: 4) }
                    }
                    products(folder, names: Set(children(folder)))
                }
            }
        }

        mutating func walk(_ root: URL, depth: Int) {
            guard !Task.isCancelled, depth <= 6, visited.count < 4500, visited.insert(root.path).inserted else { return }
            let names = children(root)
            products(root, names: Set(names))
            if depth == 0 && outputs.contains(root.lastPathComponent) {
                output(root, project: root.deletingLastPathComponent())
                return
            }
            for name in names {
                guard !Task.isCancelled, visited.count < 4500 else { return }
                let child = root.appending(path: name, directoryHint: .notDirectory)
                if outputs.contains(name) || ((name.contains("-") || name.contains("_")) &&
                    name.range(of: versionFolder, options: .regularExpression) != nil) {
                    if directory(child) { output(child, project: root) }
                } else if depth < 6 && !name.hasPrefix(".") && !ignored.contains(name) &&
                            !["app", "framework", "bundle", "xcodeproj", "xcworkspace", "photoslibrary",
                              "playground", "xcarchive", "pkg"].contains(child.pathExtension.lowercased()) &&
                            directory(child) {
                    walk(child, depth: depth + 1)
                }
            }
        }

        mutating func products(_ root: URL, names: Set<String>) {
            let parent = root.deletingLastPathComponent().lastPathComponent
            let project = root.lastPathComponent == "app" && parent.hasPrefix("mm-") ? "MacManager" : root.lastPathComponent
            func marker(_ name: String) -> Bool {
                names.contains(name) && matches(root.appending(path: name), type: S_IFREG)
            }
            if marker("pom.xml") && (directory(root.appending(path: "target/maven-status")) ||
                                     directory(root.appending(path: "target/maven-archiver"))) {
                add(root.appending(path: "target/classes"), project: project, source: "Maven", root: root)
                add(root.appending(path: "target/test-classes"), project: project, source: "Maven", root: root)
            }
            if marker("build.gradle") || marker("build.gradle.kts") {
                for lang in ["java", "kotlin", "groovy", "scala"] {
                    add(root.appending(path: "build/classes/" + lang), project: project, source: "Gradle", root: root)
                }
            }
            if marker("package.json") {
                for (path, source) in [(".next/cache", "Next.js"), ("node_modules/.vite", "Vite"),
                                       ("node_modules/.cache/webpack", "webpack"), (".turbo/cache", "Turborepo")] {
                    add(root.appending(path: path), project: project, source: source, root: root)
                }
            }
            if marker("Cargo.toml") {
                for config in ["debug", "release"] {
                    add(root.appending(path: "target/\(config)/incremental"), project: project, source: "Cargo", root: root)
                }
            }
            if marker("Package.swift") {
                let build = root.appending(path: ".build")
                // SwiftPM with the Swift Build backend uses .build/out rather than
                // an architecture triple. Keep Products, repositories and signed assets.
                if matches(build.appending(path: "manifest.pif"), type: S_IFREG) {
                    for path in ["Intermediates.noindex", "CompilationCache.noindex", "ModuleCache.noindex",
                                 "SDKStatCaches.noindex", "SDKExplicitPrecompiledModules"] {
                        add(build.appending(path: "out/" + path), project: project, source: "SwiftPM", root: root)
                    }
                }
                for triple in children(build) where triple.hasPrefix("arm64-apple-") || triple.hasPrefix("x86_64-apple-") {
                    for config in ["debug", "release"] {
                        let dir = build.appending(path: "\(triple)/\(config)")
                        guard matches(dir.appending(path: "description.json"), type: S_IFREG) else { continue }
                        for name in children(dir) where name.hasSuffix(".build") || ["ModuleCache", "index", "Modules"].contains(name) {
                            add(dir.appending(path: name), project: project, source: "SwiftPM · " + config, root: root)
                        }
                    }
                }
            }
        }

        mutating func output(_ dir: URL, project: URL, nested: Bool = false) {
            for name in children(dir) where !name.hasPrefix(".") {
                guard !Task.isCancelled, packageChecks < 512 else { return }
                let url = dir.appending(path: name)
                if !nested && name.range(of: versionFolder, options: .regularExpression) != nil && directory(url) {
                    output(url, project: project, nested: true)
                } else {
                    collect(url, root: project, group: dir.path)
                }
            }
        }

        mutating func collect(_ url: URL, root: URL?, group: String) {
            guard !Task.isCancelled, packageChecks < 512, packages[url.path] == nil,
                  let pkg = Package(url, root: root, group: group),
                  matches(url, type: S_IFREG) else { return }
            packageChecks += 1
            guard pkg.isDistribution() else { return }
            packages[url.path] = pkg
        }

        mutating func results() -> [Candidate] {
            for group in Dictionary(grouping: packages.values, by: \.family).values {
                guard let latest = group.max(by: {
                    $0.number == $1.number ? $0.url.path < $1.url.path : $0.number.lexicographicallyPrecedes($1.number)
                }) else { continue }
                for entry in group {
                    // Tied numeric versions (1.2, 1.2.0, ...) are all retained.
                    let keep = entry.number == latest.number ? entry : latest
                    let url = entry.url
                    items[url.path] = Candidate(url: url, kind: .package,
                                                project: entry.root?.lastPathComponent ?? "MacManager",
                                                source: url.pathExtension.uppercased(), version: entry.version,
                                                latestVersion: keep.version, bundleID: nil, latestURL: keep.url,
                                                projectRoot: entry.root)
                }
            }
            // An explicitly added parent and child may overlap. Prefer retaining the
            // parent directory whenever it contains independently recognised items.
            var parents: Set<String> = []
            for item in items.values {
                var url = item.url.deletingLastPathComponent()
                while url.path.count > 1 {
                    if items[url.path] != nil { parents.insert(url.path) }
                    url.deleteLastPathComponent()
                }
            }
            return items.values.filter { !parents.contains($0.id) }.sorted { $0.id < $1.id }
        }
    }

    private struct Package {
        let url: URL
        let root: URL?
        let version: String
        let number: [Int]
        let family: String

        init?(_ url: URL, root: URL?, group: String) {
            let ext = url.pathExtension.lowercased()
            guard ["dmg", "pkg", "msi", "exe", "zip"].contains(ext) else { return nil }
            let stem = url.deletingPathExtension().lastPathComponent
            let pattern = #"(?i)(?<=[-_ .])v?[0-9]{1,6}(?:\.[0-9]{1,6}){1,3}(?=[-_ ]|$)"#
            guard let range = stem.range(of: pattern, options: .regularExpression),
                  stem[..<range.lowerBound].contains(where: \.isLetter),
                  stem.range(of: #"(?i)(?:^|[-_ .])(backup|source|src|project|data|export|archive|snapshot|备份|源码)(?:$|[-_ .])"#,
                             options: .regularExpression) == nil else { return nil }
            let suffix = stem[range.upperBound...]
            let allowed = #"(?i)^(?:[-_ ](?:macos|mac|darwin|win|win32|win64|windows|arm64|aarch64|amd64|x64|x86_64|universal|intel|setup|portable|installer))*$"#
            guard suffix.range(of: allowed, options: .regularExpression) != nil || suffix.isEmpty else { return nil }
            self.url = url
            self.root = root
            version = String(stem[range].drop(while: { $0 == "v" || $0 == "V" }))
            let parts = version.split(separator: ".").compactMap { Int($0) }
            number = parts + Array(repeating: 0, count: 4 - parts.count)
            // Normalize only the immediate release folder when its version exactly
            // matches the filename. Different projects, platforms and formats stay separate.
            var directory = group
            let parent = url.deletingLastPathComponent().lastPathComponent
            if parent.range(of: versionFolder, options: .regularExpression) != nil && parent.hasSuffix(version),
               let preceding = parent.dropLast(version.count).last, "-_vV".contains(preceding) {
                directory = String(group.dropLast(version.count)) + "#"
            }
            family = directory + "/" + stem.replacingCharacters(in: range, with: "#") + "." + ext
        }

        // An extension and a version in the name do not establish that a file is an installer.
        func isDistribution() -> Bool {
            let fd = open(url.path, O_RDONLY | O_NOFOLLOW_ANY | O_NONBLOCK | O_CLOEXEC)
            guard fd >= 0 else { return false }
            defer { close(fd) }
            var info = stat()
            guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_uid == getuid(),
                  info.st_size > 512 else { return false }
            let ext = url.pathExtension.lowercased()
            var bytes = [UInt8](repeating: 0, count: 8)
            guard pread(fd, &bytes, 8, ext == "dmg" ? info.st_size - 512 : 0) == 8 else { return false }
            switch ext {
            case "dmg": return bytes.starts(with: "koly".utf8)
            case "pkg": return bytes.starts(with: "xar!".utf8)
            case "exe": return bytes.starts(with: "MZ".utf8)
            case "msi": return bytes == [0xd0, 0xcf, 0x11, 0xe0, 0xa1, 0xb1, 0x1a, 0xe1]
            case "zip": return bytes.starts(with: [0x50, 0x4b, 3, 4]) && binaryArchive(fd)
            default: return false
            }
        }

        // Only inspect headers. Never extract or execute any project content.
        private func binaryArchive(_ fd: Int32) -> Bool {
            guard let reader = archive_read_new() else { return false }
            defer { archive_read_free(reader) }
            guard mm_archive_open_reader(reader, fd) == 0 else { return false }
            var binary = false
            for _ in 0..<12_000 {
                guard !Task.isCancelled else { return false }
                var pointer: OpaquePointer?
                let status = archive_read_next_header(reader, &pointer)
                if status == 1 { return binary }
                guard status == 0, let header = pointer, mm_archive_is_zip(reader) != 0,
                      archive_entry_is_encrypted(header) == 0, let raw = mm_archive_path(header),
                      let path = String(validatingCString: raw) else { return false }
                let parts = path.split(separator: "/")
                guard !parts.contains(".."), !parts.contains(".git"), !parts.contains(".env"),
                      !parts.contains(".svn"), !parts.contains(".ssh") else { return false }
                if mm_archive_kind(header) == 1 {
                    if parts.count == 4 && parts[0].hasSuffix(".app") && parts[1] == "Contents" && parts[2] == "MacOS" {
                        binary = true
                    } else if parts.count <= 2, let file = parts.last, file.lowercased().hasSuffix(".exe"),
                              url.lastPathComponent.lowercased().hasPrefix(file.dropLast(4).lowercased()) {
                        binary = true
                    } else if parts.count == 1 && [".py", ".swift", ".cs", ".cpp", ".js", ".kt", ".go", ".java"]
                                .contains(where: path.lowercased().hasSuffix) {
                        return false
                    } else if parts.first?.hasSuffix(".app") != true &&
                                (parts.contains("src") || parts.contains("Sources") || parts.contains("node_modules")) {
                        return false
                    }
                }
                guard archive_read_data_skip(reader) == 0 else { return false }
            }
            return false
        }
    }
}
