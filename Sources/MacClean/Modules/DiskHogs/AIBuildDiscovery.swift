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
        var projectRoot: URL?
        var inspectOnly = false

        var id: String { url.path }
        var isProtected: Bool { kind == .package && (version == nil || version == latestVersion) }
    }

    struct Result: Sendable {
        let candidates: [Candidate]
        let directoryCount: Int
        let incompleteCount: Int
    }

    private static let home = MCConstants.home
    private static let defaults = ["Documents/project", "Documents/Codex", ".codex/worktrees"]
    private static let extended = [
        "Projects", "Developer", "Code", "IdeaProjects", "Workspace", "GitHub", "Documents/Code",
        "Documents/Projects", "Documents/GitHub", "Documents/Workspace", "Documents/zcode",
        ".claude/worktrees", ".cursor/worktrees", ".trae/worktrees", ".trae-cn/worktrees",
        ".zcode/worktrees", ".codebuddy/worktrees", ".gemini/antigravity/scratch"
    ]
    private static let outputs: Set<String> = [".build", "build", "dist", "dist-electron", "release", "releases",
                                               "out", "artifacts", "packages-out", "installers"]
    private static let reserved: Set<String> = [
        ".git", ".svn", ".hg", ".trash", ".trashes", ".ssh", ".gnupg", ".aws", ".kube", "library",
        "sessions", "archived_sessions", "conversations", "conversations_archive", "memories", "models",
        "node_modules", "vendor", "pods", "carthage", "venv", "__pycache__", "backups", "secrets"
    ]
    private static let ignored = reserved.union(["tests", "target", "assets", "public", "data", "contents",
                                                "deriveddata", "fixtures", "outputs", "resources"])
    private static let quickIgnored = ignored.union(["src", "sources", "docs"])
    private static let versionFolder = #"(?i)^(?:windows|win|macos|mac|linux|release)[-_]v?[0-9]+(?:\.[0-9]+){1,3}$"#
    private static let versionNumber = #"(?i)^v?[0-9]{1,6}(?:\.[0-9]{1,6}){1,3}$"#

    static func acceptsRoot(_ root: URL) -> Bool {
        guard root.isFileURL, root.path == root.standardizedFileURL.path, root.path != home.path,
              root.pathComponents.count >= 3, !root.pathComponents.contains(where: { reserved.contains($0.lowercased()) })
        else { return false }
        // A CLI home contains history and credentials. Only its named working tree is a project root.
        for component in [".codex", ".claude", ".cursor", ".gemini", ".zcode", ".trae", ".trae-cn", ".codebuddy"]
            where root.pathComponents.contains(component) {
            guard (defaults + extended).contains(where: {
                $0.hasPrefix(component + "/") && PathExclusion.isInside(root.path, root: home.appending(path: $0).path)
            }) else { return false }
        }
        return (try? root.resourceValues(forKeys: [.volumeIsLocalKey]))?.volumeIsLocal == true
    }

    static func discover(folders: [URL], full: Bool, progress: @escaping @Sendable (Int) -> Void = { _ in }) -> Result {
        let scan = Scan(full: full, progress: progress)
        scan.caches()
        scan.temporaryBuilds()
        let roots = (defaults + (full ? extended : [])).map { home.appending(path: $0) }
        for root in folders + roots {
            if Task.isCancelled { break }
            guard scan.directory(root), acceptsRoot(root) else {
                if folders.contains(root) && !scan.skipped(root) { scan.incomplete.insert(root.path) }
                continue
            }
            scan.walk(root, depth: 0)
        }
        return Result(candidates: Task.isCancelled ? [] : scan.results(), directoryCount: scan.visited.count,
                      incompleteCount: scan.incomplete.count)
    }

    // Confined to the discovery worker. No URLs are enumerated on the main actor.
    private final class Scan {
        let full: Bool
        let progress: @Sendable (Int) -> Void
        let excluded = FolderExclusionPreferences.paths
        var visited: Set<HardLinkTracker.Identity> = []
        var incomplete: Set<String> = []
        var items: [String: Candidate] = [:]
        var checkouts: Set<String> = []
        var packages: [String: Package] = [:]
        var packageChecks = 0

        init(full: Bool, progress: @escaping @Sendable (Int) -> Void) {
            self.full = full
            self.progress = progress
        }

        func skipped(_ url: URL) -> Bool {
            excluded.contains { PathExclusion.isInside(url.path, root: $0) }
        }

        // No symlink in any component, including added roots and cache aliases.
        func metadata(_ url: URL) -> stat? {
            guard !Task.isCancelled, !skipped(url) else { return nil }
            var value = stat()
            guard fstatat(AT_FDCWD, url.path, &value, AT_SYMLINK_NOFOLLOW_ANY) == 0 else {
                if errno != ENOENT && errno != ENOTDIR && errno != ELOOP { incomplete.insert(url.path) }
                return nil
            }
            guard value.st_flags & UInt32(SF_DATALESS) == 0 else {
                incomplete.insert(url.path)
                return nil
            }
            return value.st_uid == getuid() ? value : nil
        }

        func matches(_ url: URL, type: mode_t) -> Bool {
            guard let info = metadata(url) else { return false }
            return info.st_mode & S_IFMT == type
        }

        func directory(_ url: URL) -> Bool { matches(url, type: S_IFDIR) }

        // Project walks only need directory names and a handful of manifest names.
        // A full scan streams arbitrarily large listings without buffering source filenames.
        static let markers: Set<String> = [".git", "pom.xml", "build.gradle", "build.gradle.kts", "package.json",
            "Cargo.toml", "Package.swift", "pyproject.toml", "setup.py", "requirements.txt"]
        func children(_ url: URL, project: Bool = false) -> [String] {
            guard !Task.isCancelled, !skipped(url) else { return [] }
            let fd = open(url.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC)
            guard fd >= 0 else {
                if errno != ENOENT && errno != ENOTDIR && errno != ELOOP { incomplete.insert(url.path) }
                return []
            }
            guard let stream = fdopendir(fd) else { close(fd); incomplete.insert(url.path); return [] }
            defer { closedir(stream) }
            var names: [String] = []
            while !Task.isCancelled {
                errno = 0
                guard let entry = readdir(stream) else {
                    if errno == 0 { return names.sorted() }
                    incomplete.insert(url.path)
                    return []
                }
                let type = Int32(entry.pointee.d_type)
                if type == DT_LNK { continue }
                let length = Int(entry.pointee.d_namlen)
                let name = withUnsafeBytes(of: &entry.pointee.d_name) {
                    String(bytes: $0.prefix(length), encoding: .utf8)
                }
                guard let name else { incomplete.insert(url.path); continue }
                guard name != ".", name != ".." else { continue }
                if project && type != DT_DIR && type != DT_UNKNOWN && !Self.markers.contains(name) { continue }
                if !full && names.count >= 4096 {
                    incomplete.insert(url.path)
                    return []
                }
                names.append(name)
            }
            return []
        }

        func add(_ url: URL, project: String, source: String, root: URL? = nil,
                 kind: Kind = .build, owner: String? = nil, inspectOnly: Bool = false) {
            guard !PathExclusion.isExcluded(url, by: excluded), directory(url) else { return }
            items[url.path] = Candidate(url: url, kind: kind, project: project,
                                        source: source, version: nil, latestVersion: nil, bundleID: owner,
                                        latestURL: nil, projectRoot: root, inspectOnly: inspectOnly)
        }

        func caches() {
            var apps = [
                ("Codex", "Codex", "com.openai.codex"), ("Claude", "Claude", "com.anthropic.claudefordesktop"),
                ("Cursor", "Cursor", "com.todesktop.230313mzl4w4u92"),
                ("Windsurf", "Windsurf", "com.exafunction.windsurf"),
                ("Antigravity", "Antigravity", "com.google.antigravity"),
                ("DeepSeek Harness", "@deepseek-ai/dsh-desktop", "com.deepseek.dsh")
            ]
            if full {
                apps += [("ZCode", "ZCode", "dev.zcode.app"), ("T3 Code", "t3code-v2", "com.t3tools.t3code"),
                         ("Kiro", "Kiro", "dev.kiro.desktop"), ("Trae", "Trae", "com.trae.app"),
                         ("Trae CN", "Trae CN", "com.trae.app.cn"), ("Qoder", "Qoder", "com.qoder.ide")]
                // Standalone CLI and editor caches can include generated indexes needed
                // by background processes. Show their sizes but do not offer removal.
                for (tool, path) in [
                    ("Codex", ".codex/cache"), ("Codex", ".cache/codex"), ("Codex", "Library/Caches/com.openai.codex/fsCachedData"),
                    ("Claude", ".claude/cache"), ("Claude", ".cache/claude-cli"), ("Claude", ".cache/claude"),
                    ("Cursor", ".cursor/cache"), ("Windsurf", ".windsurf/cache"), ("Gemini", ".gemini/cache"),
                    ("Antigravity", ".gemini/antigravity/cache"), ("Antigravity", ".gemini/antigravity-cli/cache"),
                    ("Antigravity", "Library/Caches/antigravity/python"), ("ZCode", ".zcode/v2/cache"),
                    ("CodeBuddy", ".codebuddy/cache"), ("GitHub Copilot", ".copilot/cache"),
                    ("OpenCode", ".cache/opencode"), ("Continue", ".continue/cache")
                ] {
                    add(home.appending(path: path), project: tool, source: "~/" + path, kind: .cache, inspectOnly: true)
                }
            }
            for (name, relative, id) in apps {
                let app = MCConstants.userAppSupport.appending(path: relative)
                let caches = MCConstants.userCaches.appending(path: relative)
                var roots = [app]
                if full {
                    roots += [caches, app.appending(path: "Default"), caches.appending(path: "Default")]
                    if name == "ZCode" { roots.append(app.appending(path: "session")) }
                    if name == "Codex" {
                        for path in ["component_crx_cache", "extensions_crx_cache"] {
                            add(app.appending(path: path), project: name, source: path,
                                kind: .cache, owner: id, inspectOnly: true)
                        }
                        roots += [app.appending(path: "codex-browser-app"), caches.appending(path: "codex-browser-app")]
                    }
                } else if name == "Codex" {
                    roots += [app.appending(path: "Default"), caches.appending(path: "Default")]
                }
                for base in roots where directory(base) {
                    webCaches(base, app: name, owner: id)
                    guard full else { continue }
                    let partitions = base.appending(path: "Partitions")
                    for child in children(partitions) where !child.hasPrefix(".") {
                        let partition = partitions.appending(path: child)
                        if directory(partition) { webCaches(partition, app: name, owner: id) }
                    }
                }
            }

            let derived = MCConstants.xcodeDerivedData
            for name in children(derived) where name.range(of: #"-[a-z]{28}$"#, options: .regularExpression) != nil {
                let project = derived.appending(path: name)
                let info = project.appending(path: "info.plist")
                guard matches(info, type: S_IFREG) else { continue }
                let root = xcodeRoot(info)
                for path in ["Build/Intermediates.noindex", "Index.noindex"] {
                    add(project.appending(path: path), project: root?.lastPathComponent ?? String(name.dropLast(29)),
                        source: "Xcode · DerivedData", root: root, owner: "com.apple.dt.Xcode")
                }
            }
        }

        func webCaches(_ base: URL, app: String, owner: String) {
            // Never add the profile, partition, user storage or cookies themselves.
            var paths = ["Code Cache", "GPUCache", "Cache/Cache_Data", "DawnGraphiteCache",
                         "DawnWebGPUCache", "GraphiteDawnCache", "GPUPersistentCache"]
            if full { paths += ["CachedData", "CachedProfilesData", "ShaderCache", "GrShaderCache"] }
            for path in paths {
                add(base.appending(path: path), project: app, source: path, kind: .cache, owner: owner)
            }
        }

        // Only read Xcode's bounded mapping metadata. A project name alone isn't
        // sufficient to associate a derived directory with a local checkout.
        func xcodeRoot(_ info: URL) -> URL? {
            let fd = open(info.path, O_RDONLY | O_NOFOLLOW_ANY | O_CLOEXEC | O_NONBLOCK)
            guard fd >= 0 else { return nil }
            defer { close(fd) }
            var value = stat()
            guard fstat(fd, &value) == 0, value.st_mode & S_IFMT == S_IFREG, value.st_uid == getuid(),
                  value.st_size > 0, value.st_size <= 65_536 else { return nil }
            var data = Data(count: Int(value.st_size))
            guard data.withUnsafeMutableBytes({ read(fd, $0.baseAddress, $0.count) }) == value.st_size,
                  let dict = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
                  let path = dict["WorkspacePath"] as? String, path.hasPrefix("/"), !path.contains("\0") else { return nil }
            let workspace = URL(filePath: path, directoryHint: .isDirectory)
            let root = workspace.deletingLastPathComponent()
            guard ["xcodeproj", "xcworkspace"].contains(workspace.pathExtension), directory(workspace),
                  directory(root), AIBuildDiscovery.acceptsRoot(root) else { return nil }
            return root
        }

        func temporaryBuilds() {
            let roots = [URL(filePath: "/private/tmp"), FileManager.default.temporaryDirectory.resolvingSymlinksInPath()]
            for root in roots {
                for name in children(root) {
                    guard !Task.isCancelled else { return }
                    let mm = name.range(of: #"^mm-[0-9][A-Za-z0-9]*-[A-Za-z0-9]{6,12}$"#, options: .regularExpression) != nil
                    let staging = full && name.range(of: #"^mm-(?:lid|release)-[0-9]{3,12}\.[A-Za-z0-9]{6,12}$"#,
                                                     options: .regularExpression) != nil
                    guard staging || mm || name.hasPrefix("macmanager-") || name.hasPrefix("codex-build-") else { continue }
                    let folder = root.appending(path: name)
                    guard directory(folder) else { continue }
                    if staging {
                        // These can contain signed packages, rollback apps and QA data.
                        // Report SwiftPM's build directory only, always read-only.
                        for relative in [".build", "build/.build", "project/.build", "repo/.build", "app/.build"] {
                            add(folder.appending(path: relative), project: "Mac Manager", source: "SwiftPM · " + relative,
                                root: folder, inspectOnly: true)
                        }
                        continue
                    }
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

        func walk(_ root: URL, depth: Int) {
            guard let device = metadata(root)?.st_dev else { return }
            let skipNames = full ? ignored : quickIgnored
            var pending = [(root, depth)]
            while let (folder, level) = pending.popLast() {
                guard !Task.isCancelled else { return }
                if !full && visited.count >= 4500 {
                    incomplete.insert(folder.path)
                    return
                }
                guard let info = metadata(folder), info.st_mode & S_IFMT == S_IFDIR, info.st_dev == device,
                      visited.insert(.init(device: UInt64(UInt32(bitPattern: device)), inode: info.st_ino)).inserted
                else { continue }
                if visited.count == 1 || visited.count.isMultiple(of: 64) { progress(visited.count) }
                if level == 0 && outputs.contains(folder.lastPathComponent) {
                    output(folder, project: folder.deletingLastPathComponent())
                    continue
                }

                let names = children(folder, project: true)
                if names.contains(".git"), let marker = metadata(folder.appending(path: ".git")),
                   [S_IFREG, S_IFDIR].contains(marker.st_mode & S_IFMT) {
                    checkouts.insert(folder.path)
                }
                products(folder, names: Set(names))
                for name in names.reversed() {
                    guard !Task.isCancelled else { return }
                    if Self.markers.contains(name) { continue }
                    let child = folder.appending(path: name, directoryHint: .isDirectory)
                    if outputs.contains(name) || ((name.contains("-") || name.contains("_")) &&
                        name.range(of: versionFolder, options: .regularExpression) != nil) {
                        if directory(child) { output(child, project: folder) }
                        continue
                    }
                    if full && [".claude", ".cursor", ".codex"].contains(name) {
                        pending.append((child.appending(path: "worktrees"), level + 1))
                    }
                    guard !name.hasPrefix("."), !skipNames.contains(name.lowercased()),
                          !["app", "framework", "bundle", "xcodeproj", "xcworkspace", "photoslibrary",
                            "playground", "xcarchive", "pkg"].contains(child.pathExtension.lowercased())
                    else { continue }
                    if !full && level >= 6 {
                        if !skipped(child) { incomplete.insert(folder.path) }
                    } else {
                        pending.append((child, level + 1))
                    }
                }
            }
        }

        // Project-local tool caches are opt-in for inspection only. A directory may be
        // checked in or contain hand-written files despite a conventional cache name.
        func projectCaches(_ root: URL, names: Set<String>, project: String) {
            let tools = [(".codex", "Codex"), (".claude", "Claude"), (".cursor", "Cursor"),
                         (".windsurf", "Windsurf"), (".gemini", "Gemini"), (".trae", "Trae"),
                         (".zcode", "ZCode"), (".codebuddy", "CodeBuddy"), (".continue", "Continue"),
                         (".opencode", "OpenCode"), (".copilot", "Copilot"), (".antigravity", "Antigravity")]
            for (tool, name) in tools where names.contains(tool) || names.contains(".cache") {
                for relative in [tool + "/cache", tool + "/.cache", ".cache/" + tool.dropFirst()] {
                    add(root.appending(path: relative), project: project, source: name,
                        root: root, kind: .cache, inspectOnly: true)
                }
            }
            for name in names where name.hasPrefix(".aider.tags.cache") {
                add(root.appending(path: name), project: project, source: "Aider",
                    root: root, kind: .cache, inspectOnly: true)
            }
        }

        func products(_ root: URL, names: Set<String>) {
            let parent = root.deletingLastPathComponent().lastPathComponent
            let project = root.lastPathComponent == "app" && parent.hasPrefix("mm-") ? "MacManager" : root.lastPathComponent
            func marker(_ name: String) -> Bool {
                names.contains(name) && matches(root.appending(path: name), type: S_IFREG)
            }
            if full {
                projectCaches(root, names: names, project: project)
                if marker("pyproject.toml") || marker("requirements.txt") || marker("setup.py") {
                    for name in [".mypy_cache", ".ruff_cache", ".pytest_cache", "__pycache__"] where names.contains(name) {
                        add(root.appending(path: name), project: project, source: "Python", root: root, inspectOnly: true)
                    }
                }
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
                if full {
                    for (path, source) in [(".nuxt/cache", "Nuxt"), (".angular/cache", "Angular"),
                                           ("node_modules/.cache/babel-loader", "Babel"), (".parcel-cache", "Parcel"),
                                           (".nx/cache", "Nx"), (".vite", "Vite"), (".svelte-kit/generated", "SvelteKit")] {
                        add(root.appending(path: path), project: project, source: source, root: root, inspectOnly: true)
                    }
                }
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

        func output(_ dir: URL, project: URL, nested: Bool = false) {
            for name in children(dir) where !name.hasPrefix(".") {
                guard !Task.isCancelled else { return }
                let url = dir.appending(path: name)
                if !nested && (name.range(of: versionFolder, options: .regularExpression) != nil ||
                    (full && name.range(of: versionNumber, options: .regularExpression) != nil)) && directory(url) {
                    output(url, project: project, nested: true)
                } else if full && !nested && dir.lastPathComponent == ".build" &&
                            ["release", "releases"].contains(name) && directory(url) {
                    output(url, project: project)
                } else {
                    collect(url, root: project, group: dir.path)
                }
            }
        }

        func collect(_ url: URL, root: URL?, group: String) {
            guard !Task.isCancelled, packages[url.path] == nil,
                  let pkg = Package(url, root: root, group: group),
                  matches(url, type: S_IFREG) else { return }
            if !full && packageChecks >= 512 { incomplete.insert(group); return }
            packageChecks += 1
            guard pkg.isDistribution() else { return }
            packages[url.path] = pkg
        }

        func results() -> [Candidate] {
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
            var identities = Set<HardLinkTracker.Identity>()
            return items.values.sorted { $0.id < $1.id }.compactMap { item in
                guard !parents.contains(item.id), let info = metadata(item.url),
                      identities.insert(.init(device: UInt64(UInt32(bitPattern: info.st_dev)), inode: info.st_ino)).inserted
                else { return nil }
                // A multi-module project should appear once. Worktrees use .git
                // files and submodules retain their own nearest checkout.
                var result = item
                if var root = item.projectRoot {
                    while root.path.count > 1 {
                        if checkouts.contains(root.path) {
                            result.projectRoot = root
                            break
                        }
                        root.deleteLastPathComponent()
                    }
                }
                return result
            }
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
            if parent == version || (parent.hasSuffix(version) &&
               (parent.range(of: versionFolder, options: .regularExpression) != nil || parent == "v" + version || parent == "V" + version) &&
               parent.dropLast(version.count).last.map({ "-_vV".contains($0) }) == true) {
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
