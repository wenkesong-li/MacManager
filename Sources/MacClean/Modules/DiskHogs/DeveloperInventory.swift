import Darwin
import Foundation
import MacCleanKit

/// Read-only discovery. Version metadata comes from disk, never by running a discovered binary.
struct DeveloperInventory: Sendable {
    enum Kind: String, CaseIterable, Sendable { case installed, installer, cache }

    struct Entry: Identifiable, Sendable {
        let url: URL
        let name: String
        let kind: Kind
        let version: String?
        let source: String
        let bytes: UInt64
        let partial: Bool
        let modified: Date?
        let bundleID: String?
        let file: FileItem?
        let location: DeveloperCleanup.Location?
        var id: String { url.path }
    }

    private struct Target: Sendable {
        let url: URL
        let name: String
        let kind: Kind
        let version: String?
        let source: String
        let bundleID: String?
    }

    private static let home = MCConstants.home
    private static let downloads = ["Downloads", "Desktop", "下载"].map { home.appending(path: $0) }
    private static let cacheFolders: [(path: String, name: String, bundle: String?)] = [
        ("Library/Developer/Xcode/DerivedData", "Xcode · DerivedData", "com.apple.dt.Xcode"),
        ("Library/Caches/Homebrew/downloads", "Homebrew", nil),
        ("Library/Caches/pip", "pip", nil),
        (".cache/pip", "pip", nil),
        (".npm/_cacache", "npm", nil),
        ("Library/Caches/Yarn", "Yarn", nil),
        ("Library/Caches/go-build", "Go", nil),
        (".cache/go-build", "Go", nil),
        (".cargo/registry/cache", "Cargo", nil),
        (".gradle/caches", "Gradle", nil),
        ("Library/Caches/org.swift.swiftpm", "Swift Package Manager", nil),
        ("Library/Caches/com.apple.dt.Xcode", "Xcode", "com.apple.dt.Xcode")
    ]
    private static let editors = [
        ("Code", "com.microsoft.VSCode"), ("Code - Insiders", "com.microsoft.VSCodeInsiders"),
        ("Cursor", "com.todesktop.230313mzl4w4u92"), ("Windsurf", "com.exafunction.windsurf")
    ]
    private static let editorCaches = ["CachedData", "CachedExtensionVSIXs", "Code Cache", "GPUCache"]
    private static let jetBrains = MCConstants.userCaches.appending(path: "JetBrains")
    private static let jetCaches = ["caches", "index", "indices", "compile-server"]

    private static func installerName(_ url: URL) -> Bool {
        switch url.pathExtension.lowercased() {
        case "dmg", "pkg", "mpkg", "xip": true
        case "zip": developerArchive(url.deletingPathExtension().lastPathComponent)
        default: false
        }
    }

    /// Keep scan and cleanup policy in sync. A package path must be a direct
    /// download or in one visible subdirectory, never inside another bundle.
    static func isRemovablePath(_ url: URL, kind: Kind) -> Bool {
        guard url.isFileURL, url.path == url.standardizedFileURL.path,
              !url.lastPathComponent.hasPrefix(".") else { return false }
        let parent = url.deletingLastPathComponent()
        switch kind {
        case .installed: return false
        case .installer:
            guard installerName(url) else { return false }
            return downloads.contains {
                parent.path == $0.path || (parent.deletingLastPathComponent().path == $0.path
                    && visibleSubfolder(parent))
            }
        case .cache:
            if cacheFolders.contains(where: { home.appending(path: $0.path).path == url.path }) { return true }
            if editorCaches.contains(url.lastPathComponent),
               editors.contains(where: { MCConstants.userAppSupport.appending(path: $0.0).path == parent.path }) {
                return true
            }
            return jetCaches.contains(url.lastPathComponent) && parent.deletingLastPathComponent().path == jetBrains.path
                && jetProduct(parent)
        }
    }

    private static func jetProduct(_ url: URL) -> Bool {
        let name = url.lastPathComponent
        return ["IntelliJIdea", "IdeaIC", "PyCharm", "WebStorm", "GoLand", "CLion", "DataGrip",
                "DataSpell", "PhpStorm", "Rider", "RubyMine", "RustRover", "Aqua"].contains { name.hasPrefix($0) }
    }

    private static func visibleSubfolder(_ url: URL) -> Bool {
        !url.lastPathComponent.hasPrefix(".") && url.pathExtension.isEmpty
    }

    private static let tools = [
        "xcode", "swift playgrounds", "visual studio code", "vscode", "vscodium", "sublime text",
        "intellij idea", "intellijidea", "ideaiu", "ideaic", "pycharm", "webstorm", "goland", "phpstorm",
        "clion", "datagrip", "rider", "rustrover", "jetbrains toolbox", "android studio", "android-studio",
        "cursor", "zed", "windsurf", "antigravity", "codex", "iterm", "iterm2", "warp", "ghostty",
        "alacritty", "kitty", "docker", "orbstack", "postman", "insomnia", "apifox", "dbeaver",
        "tableplus", "sequel ace", "sourcetree", "github desktop", "gitkraken", "fork", "tower",
        "openjdk", "jdk", "node", "python", "golang", "flutter", "rustup", "devtoys", "charles",
        "proxyman", "wireshark", "simulator", "微信开发者工具", "navicat", "netcatty", "flyenv",
        "cc switch", "t3 code", "zcode", "deepseek harness", "xcodegen", "sublime merge", "gitfox"
    ]

    private static func installerVersion(_ url: URL) -> String? {
        let stem = url.deletingPathExtension().lastPathComponent
        let pattern = #"(?<![a-zA-Z0-9.])[vV]?[0-9]{1,4}(?:\.[0-9]{1,6}){1,3}(?![a-zA-Z0-9.])"#
        guard let match = stem.range(of: pattern, options: .regularExpression) else { return nil }
        return "≈ " + stem[match].trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
    }

    private static func developerArchive(_ name: String) -> Bool {
        // A project named "python-notes.zip" or "node-backup.zip" is not an installer.
        let lower = name.lowercased()
        return developmentTool(lower) && ["darwin", "macos", "mac-", "osx", "arm64", "aarch64",
                                            "x86_64", "universal", "apple-silicon"].contains(where: lower.contains)
    }

    private static func developmentTool(_ name: String) -> Bool {
        let lower = name.lowercased()
        return tools.contains { tool in
            guard lower.hasPrefix(tool) else { return false }
            guard let next = lower.dropFirst(tool.count).first else { return true }
            return !next.isLetter
        }
    }

    private static func metadata(_ url: URL) -> stat? {
        var info = stat()
        guard fstatat(AT_FDCWD, url.path, &info, AT_SYMLINK_NOFOLLOW_ANY) == 0,
              info.st_mode & S_IFMT != S_IFLNK else { return nil }
        return info
    }

    private static func children(_ url: URL) -> [URL] {
        guard !Task.isCancelled, let info = metadata(url), info.st_mode & S_IFMT == S_IFDIR else { return [] }
        return (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [],
                                                            options: .skipsHiddenFiles)) ?? []
    }

    private static func read(_ url: URL) -> Data? {
        let fd = open(url.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW_ANY | O_NONBLOCK)
        guard fd >= 0 else { return nil }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_size > 0,
              info.st_size <= 2_097_152 else { return nil }
        return try? handle.read(upToCount: Int(info.st_size))
    }

    private static func plist(_ url: URL) -> [String: Any] {
        guard let data = read(url) else { return [:] }
        return (try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]) ?? [:]
    }

    private static func version(_ text: String?) -> String? {
        guard let value = text?.trimmingCharacters(in: .whitespacesAndNewlines), value.count < 96,
              value.contains(where: \.isNumber), !value.contains(where: \.isNewline) else { return nil }
        return value
    }

    // Some non-development apps ship with the developer-tools category in Info.plist.
    private static let categoryExceptions: Set<String> = [
        "com.tencent.qq", "com.soda.music", "org.openvpn.client.app",
        "io.github.clash-verge-rev.clash-verge-rev"
    ]

    static func isDeveloperApp(_ url: URL) -> Bool { app(url) != nil }

    private static func app(_ url: URL) -> Target? {
        guard url.pathExtension.lowercased() == "app", let package = metadata(url), package.st_mode & S_IFMT == S_IFDIR else { return nil }
        let info = plist(url.appending(path: "Contents/Info.plist"))
        let bundle = info["CFBundleIdentifier"] as? String
        let name = url.deletingPathExtension().lastPathComponent
        let identifier = bundle?.lowercased() ?? ""
        guard !categoryExceptions.contains(identifier) else { return nil }
        let knownTool = identifier.hasPrefix("com.jetbrains.") || identifier == "com.openai.codex" || developmentTool(name)
        guard knownTool || info["LSApplicationCategoryType"] as? String == "public.app-category.developer-tools" else { return nil }
        let release = version(info["CFBundleShortVersionString"] as? String) ?? version(info["CFBundleVersion"] as? String)
        return Target(url: url, name: name, kind: .installed, version: release,
                      source: knownTool ? L10n.tr("开发应用", "Developer apps") : L10n.tr("系统分类", "App category"),
                      bundleID: bundle)
    }

    private static func discover() -> [Target] {
        var targets: [Target] = []
        for root in [URL(filePath: "/Applications"), home.appending(path: "Applications")] + downloads {
            let download = downloads.contains { $0.path == root.path }
            func collect(_ url: URL) {
                if download {
                    guard installerName(url), let info = metadata(url), info.st_mode & S_IFMT == S_IFREG else { return }
                    targets.append(Target(url: url, name: url.lastPathComponent, kind: .installer,
                                          version: installerVersion(url), source: root.lastPathComponent, bundleID: nil))
                } else if let application = app(url) { targets.append(application) }
            }
            for url in children(root) {
                if Task.isCancelled { return [] }
                collect(url)
                if visibleSubfolder(url) {
                    for child in children(url) {
                        if Task.isCancelled { return [] }
                        collect(child)
                    }
                }
            }
        }

        func cache(_ url: URL, _ name: String, _ bundle: String? = nil) {
            guard let info = metadata(url), info.st_mode & S_IFMT == S_IFDIR else { return }
            targets.append(Target(url: url, name: name, kind: .cache, version: nil,
                                  source: url.lastPathComponent, bundleID: bundle))
        }
        for entry in cacheFolders { cache(home.appending(path: entry.path), entry.name, entry.bundle) }
        // Maven can contain unpublished local artifacts: report only.
        cache(home.appending(path: ".m2/repository"), L10n.tr("Maven 本地仓库", "Maven local repository"))
        for (name, bundle) in editors {
            for folder in editorCaches {
                cache(MCConstants.userAppSupport.appending(path: "\(name)/\(folder)"), "\(name) · \(folder)", bundle)
            }
        }
        for product in children(jetBrains) where jetProduct(product) {
            for folder in jetCaches {
                cache(product.appending(path: folder), "\(product.lastPathComponent) · \(folder)")
            }
        }
        targets.append(contentsOf: toolchains())
        return targets
    }

    // The status menu needs executable locations, not recursive disk usage.
    static func quickRuntimes(folders: [URL]) async -> [DeveloperRuntime] {
        let installed = toolchains().map {
            Entry(url: $0.url, name: $0.name, kind: .installed, version: $0.version,
                  source: $0.source, bytes: 0, partial: true, modified: nil, bundleID: nil, file: nil, location: nil)
        }
        return await DeveloperRuntime.scan(inventory: installed, folders: folders)
    }

    private static func toolchains() -> [Target] {
        var result: [Target] = []
        func add(_ url: URL, _ name: String, _ source: String, _ release: String?) {
            guard let info = metadata(url), info.st_mode & S_IFMT == S_IFDIR else { return }
            result.append(Target(url: url, name: name, kind: .installed, version: version(release),
                                 source: source, bundleID: nil))
        }
        let receipts = ["/Library/Apple/System/Library/Receipts", "/private/var/db/receipts"]
        let clt = receipts.lazy.compactMap { path in
            plist(URL(filePath: path + "/com.apple.pkg.CLTools_Executables.plist"))["PackageVersion"] as? String
        }.first
        add(URL(filePath: "/Library/Developer/CommandLineTools"), "Command Line Tools", "Apple", clt)
        for prefix in ["/opt/homebrew/Cellar", "/usr/local/Cellar"] {
            for formula in children(URL(filePath: prefix)) {
                if Task.isCancelled { return [] }
                for release in children(formula) {
                    add(release, formula.lastPathComponent, "Homebrew", release.lastPathComponent)
                }
            }
        }
        for dir in [URL(filePath: "/Library/Java/JavaVirtualMachines"),
                    home.appending(path: "Library/Java/JavaVirtualMachines"), home.appending(path: ".sdkman/candidates/java")] {
            for jdk in children(dir) {
                let details = read(jdk.appending(path: "Contents/Home/release")) ?? read(jdk.appending(path: "release"))
                let line = details.flatMap { String(data: $0, encoding: .utf8) }?
                    .split(whereSeparator: \.isNewline).first { $0.hasPrefix("JAVA_VERSION=") }
                let label = line.map { String($0.dropFirst(13)).trimmingCharacters(in: CharacterSet(charactersIn: "\"")) }
                add(jdk, jdk.lastPathComponent, "JDK", label)
            }
        }
        for dir in [URL(filePath: "/Library/Developer/Toolchains"), home.appending(path: "Library/Developer/Toolchains")] {
            for swift in children(dir) where swift.pathExtension == "xctoolchain" {
                let info = plist(swift.appending(path: "Info.plist"))
                add(swift, swift.deletingPathExtension().lastPathComponent, "Swift", info["CFBundleShortVersionString"] as? String)
            }
        }
        let go = URL(filePath: "/usr/local/go")
        let goVersion = read(go.appending(path: "VERSION")).flatMap { String(data: $0, encoding: .utf8) }?
            .split(whereSeparator: \.isNewline).first.map(String.init)
        add(go, "Go", "Go SDK", goVersion)
        let locations = [
            (".nvm/versions/node", "Node.js", "nvm"), (".volta/tools/image/node", "Node.js", "Volta"),
            ("Library/Application Support/fnm/node-versions", "Node.js", "fnm"),
            (".pyenv/versions", "Python", "pyenv"), (".rbenv/versions", "Ruby", "rbenv"),
            (".gvm/gos", "Go", "gvm"), ("sdk", "Go", "Go SDK"),
            ("Library/Android/sdk/platforms", "Android", "Android SDK"),
            ("Library/Android/sdk/build-tools", "Android Build Tools", "Android SDK")
        ]
        for (path, name, source) in locations {
            for child in children(home.appending(path: path)) {
                let label = child.lastPathComponent
                guard path != "sdk" || label.hasPrefix("go") else { continue }
                guard label.first?.isNumber == true || ["v", "go", "android-"].contains(where: {
                    label.hasPrefix($0) && label.dropFirst($0.count).first?.isNumber == true
                }) else { continue }
                add(child, name, source, label)
            }
        }
        for python in children(URL(filePath: "/Library/Frameworks/Python.framework/Versions")) {
            add(python, "Python", "Python.org", python.lastPathComponent)
        }
        for rust in children(home.appending(path: ".rustup/toolchains")) {
            let channel = rust.lastPathComponent
            let numeric = channel.split(separator: "-").first.map(String.init)
            add(rust, "Rust · \(channel)", "rustup", numeric?.first?.isNumber == true ? numeric : nil)
        }
        return result
    }

    private final class Links: @unchecked Sendable {
        private let lock = NSLock()
        private var tracker = HardLinkTracker()

        func unique(_ info: stat) -> Bool {
            guard info.st_nlink > 1 else { return true }
            let id = HardLinkTracker.Identity(device: UInt64(UInt32(bitPattern: info.st_dev)), inode: info.st_ino)
            return lock.withLock { tracker.firstSighting(of: id) }
        }
    }

    // For build cleanup, parent timestamps alone miss an in-place write to a
    // nested file. Track metadata while the existing no-follow walker runs.
    struct BuildAudit: Equatable, Sendable {
        var newest = Date.distantPast
        private var digest = 0
        private var count = 0
        private(set) var sensitive = false

        mutating func record(_ name: String, _ info: stat) {
            let modified = Date(timeIntervalSince1970: Double(info.st_mtimespec.tv_sec)
                                + Double(info.st_mtimespec.tv_nsec) / 1e9)
            newest = max(newest, modified)
            var hasher = Hasher()
            hasher.combine(name)
            hasher.combine(info.st_ino)
            hasher.combine(info.st_size)
            hasher.combine(info.st_mtimespec.tv_sec)
            hasher.combine(info.st_mtimespec.tv_nsec)
            hasher.combine(info.st_ctimespec.tv_sec)
            hasher.combine(info.st_ctimespec.tv_nsec)
            digest ^= hasher.finalize()
            count += 1
            let lower = name.lowercased()
            if info.st_uid != getuid() || lower.hasPrefix(".env") || Self.keep.contains(lower)
                || Self.suffixes.contains(where: lower.hasSuffix) {
                sensitive = true
            }
        }

        private static let keep: Set<String> = [
            ".git", ".hg", ".svn", ".ssh", ".codex", ".claude", ".agents", "skill.md", "agents.md",
            "sessions", "worktrees", "appcast.xml", "package.swift", "pom.xml", "cargo.toml", "go.mod",
            "credentials", "auth.json", "cookies", "login data", "history"
        ]
        private static let suffixes = [".pem", ".p12", ".keystore", ".keychain-db", ".mobileprovision",
                                       ".xcarchive", ".dmg", ".pkg", ".ipa", ".delta", ".zip", ".sql", ".jsonl"]
    }

    private struct Measurement {
        var audit: BuildAudit?
        let links: Links
        var bytes: UInt64 = 0
        var partial = false
        var protected = false

        mutating func count(_ info: stat) {
            if links.unique(info) { bytes += UInt64(max(0, info.st_blocks)) * 512 }
        }

        mutating func walk(_ fd: Int32, expected: stat, depth: Int = 0) {
            var current = stat()
            guard depth <= 128, fd >= 0, fstat(fd, &current) == 0,
                  current.st_dev == expected.st_dev, current.st_ino == expected.st_ino,
                  let stream = fdopendir(fd) else {
                if fd >= 0 { close(fd) }
                partial = true
                return
            }
            defer { closedir(stream) }
            while !Task.isCancelled {
                errno = 0
                guard let entry = readdir(stream) else {
                    if errno != 0 { partial = true }
                    break
                }
                let length = Int(entry.pointee.d_namlen)
                let name = withUnsafeBytes(of: &entry.pointee.d_name) {
                    String(bytes: $0.prefix(length), encoding: .utf8)
                }
                guard let name else { partial = true; continue }
                if name == "." || name == ".." { continue }
                if name == ".git" || name == ".svn" || name == ".ssh" || name == ".env" || name == ".npmrc"
                    || name == "LocalHistory" || name.hasSuffix(".xcodeproj") { protected = true }
                var child = stat()
                guard fstatat(fd, name, &child, AT_SYMLINK_NOFOLLOW) == 0,
                      child.st_dev == current.st_dev else { partial = true; continue }
                audit?.record(name, child)
                switch child.st_mode & S_IFMT {
                case S_IFDIR:
                    let nested = openat(fd, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
                    walk(nested, expected: child, depth: depth + 1)
                case S_IFREG: count(child)
                default: continue
                }
            }
        }
    }

    static func measureBuildDirectory(_ url: URL) -> (bytes: UInt64, audit: BuildAudit, partial: Bool, protected: Bool)? {
        guard let info = metadata(url), info.st_mode & S_IFMT == S_IFDIR else { return nil }
        var measurement = Measurement(audit: BuildAudit(), links: Links())
        measurement.walk(open(url.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC), expected: info)
        guard !Task.isCancelled, let audit = measurement.audit else { return nil }
        return (measurement.bytes, audit, measurement.partial, measurement.protected || audit.sensitive)
    }

    private static func measure(_ target: Target, links: Links) -> Entry? {
        let url = target.url
        guard !Task.isCancelled, let info = metadata(url) else { return nil }
        let removable = isRemovablePath(url, kind: target.kind)
        let original = removable ? DeveloperCleanup.Location(url) : nil
        var size = Measurement(links: links)
        switch info.st_mode & S_IFMT {
        case S_IFREG:
            guard target.kind != .cache else { return nil }
            size.count(info)
        case S_IFDIR:
            guard target.kind != .installer else { return nil }
            size.walk(open(url.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC), expected: info)
        default: return nil
        }
        guard !Task.isCancelled else { return nil }
        var file: FileItem?
        if !size.partial, !size.protected, let original,
           let snapshot = TargetedScanner.fileItem(at: url), !snapshot.isSymlink,
           snapshot.inode == info.st_ino, snapshot.deviceID == info.st_dev, snapshot.modificationDate != nil,
           original == DeveloperCleanup.Location(url) {
            file = snapshot
        }
        return Entry(url: url, name: target.name, kind: target.kind, version: target.version,
                     source: target.source, bytes: size.bytes, partial: size.partial,
                     modified: file?.modificationDate ?? Date(timeIntervalSince1970: Double(info.st_mtimespec.tv_sec)),
                     bundleID: target.bundleID, file: file, location: file == nil ? nil : original)
    }

    /// Supplement installed sizes only for standalone runtimes. A service directory
    /// can include databases, configuration and backups, so it is always read-only.
    static func scanWithRuntimes(folders: [URL], progress: @escaping @Sendable (Int) -> Void)
    async -> (entries: [Entry], runtimes: [DeveloperRuntime]) {
        let links = Links()
        let entries = await scan(links: links, progress: progress)
        guard !Task.isCancelled else { return ([], []) }
        let runtimes = await DeveloperRuntime.scan(inventory: entries, folders: folders)
        guard !Task.isCancelled else { return ([], []) }
        var paths = entries.map { $0.url.path }
        var extra: [Target] = []
        for runtime in runtimes.sorted(by: { $0.root.path.count < $1.root.path.count }) {
            let path = runtime.root.path
            guard runtime.root.pathComponents.count >= 4, path != MCConstants.home.path,
                  !paths.contains(where: { $0 == path || path.hasPrefix($0 + "/") || $0.hasPrefix(path + "/") }),
                  !["/System/", "/usr/bin/", "/bin/"].contains(where: path.hasPrefix) else { continue }
            paths.append(path)
            extra.append(Target(url: runtime.root, name: runtime.name, kind: .installed,
                                version: runtime.version, source: runtime.source, bundleID: nil))
        }
        let measured = await measureAll(extra, links: links) { progress(entries.count + $0) }
        return (entries + measured, runtimes)
    }

    private static func scan(links: Links, progress: @escaping @Sendable (Int) -> Void) async -> [Entry] {
        let targets = await withTaskGroup(of: [Target].self) { group in
            group.addTask(priority: .utility) { discover() }
            return await group.next() ?? []
        }
        return await measureAll(targets, links: links, progress: progress)
    }

    private static func measureAll(_ targets: [Target], links: Links,
                                   progress: @escaping @Sendable (Int) -> Void) async -> [Entry] {
        var seen = Set<HardLinkTracker.Identity>()
        let unique = targets.filter { target in
            guard !Task.isCancelled, let info = metadata(target.url) else { return false }
            return seen.insert(.init(device: UInt64(UInt32(bitPattern: info.st_dev)), inode: info.st_ino)).inserted
        }
        return await withTaskGroup(of: Entry?.self) { group in
            var iterator = unique.makeIterator()
            var entries: [Entry] = []
            for _ in 0..<4 {
                guard let target = iterator.next() else { break }
                group.addTask(priority: .utility) { measure(target, links: links) }
            }
            for await entry in group {
                if Task.isCancelled { group.cancelAll(); return [] }
                if let entry { entries.append(entry); progress(entries.count) }
                if let next = iterator.next() {
                    group.addTask(priority: .utility) { measure(next, links: links) }
                }
            }
            return entries.sorted { $0.url.path < $1.url.path }
        }
    }
}
