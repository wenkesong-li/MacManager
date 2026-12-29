import Darwin
import Foundation
import MacCleanKit

/// Version discovery is read-only. In particular, running even "tool --version"
/// can execute plug-ins, shell initialization hooks or project build scripts.
struct ToolchainInventory: Sendable {
    private typealias Tool = ToolchainTool
    private struct Identity: Hashable {
        let tool: Tool
        let device: dev_t
        let inode: ino_t
    }
    private var seen: Set<Identity> = []
    private var found: [ToolchainCandidate] = []

    static func scan() async -> [ToolchainCandidate] {
        await withTaskGroup(of: [ToolchainCandidate].self) { group in
            group.addTask(priority: .utility) {
                var inventory = Self()
                return inventory.collect()
            }
            return await group.next() ?? []
        }
    }

    private mutating func collect() -> [ToolchainCandidate] {
        let home = MCConstants.home
        let environment = ProcessInfo.processInfo.environment
        let local = URL(filePath: "/usr/local")
        let library = URL(filePath: "/Library")
        for folder in [library, home.appending(path: "Library")] {
            versions(in: folder.appending(path: "Java/JavaVirtualMachines"), tool: .java, source: "JDK")
        }
        for prefix in ["/opt/homebrew/Cellar", "/usr/local/Cellar"] {
            for formula in children(URL(filePath: prefix)) {
                guard let tool = Self.identify(formula.lastPathComponent) else { continue }
                for keg in children(formula) {
                    if Task.isCancelled { return [] }
                    add(keg, tool: tool, source: "Homebrew", keg: true)
                }
            }
        }

        let managed: [(String, Tool, String)] = [
            (".nvm/versions/node", .node, "nvm"), (".volta/tools/image/node", .node, "Volta"),
            ("Library/Application Support/fnm/node-versions", .node, "fnm"),
            (".local/share/fnm/node-versions", .node, "fnm"),
            (".pyenv/versions", .python, "pyenv"), (".local/share/uv/python", .python, "uv"),
            (".rbenv/versions", .ruby, "rbenv"), (".rvm/rubies", .ruby, "RVM"),
            (".jenv/versions", .java, "jenv"), ("sdk", .go, "Go SDK"), (".gvm/gos", .go, "gvm")
        ]
        for (relative, tool, source) in managed {
            versions(in: home.appending(path: relative), tool: tool, source: source)
        }
        for (relative, source) in [(".sdkman/candidates", "SDKMAN!"), (".asdf/installs", "asdf"),
                                   (".local/share/mise/installs", "mise")] {
            for folder in children(home.appending(path: relative)) {
                if let tool = Self.identify(folder.lastPathComponent) {
                    versions(in: folder, tool: tool, source: source)
                }
            }
        }
        versions(in: library.appending(path: "Frameworks/Python.framework/Versions"), tool: .python, source: "Python.org")
        versions(in: library.appending(path: "Developer/CommandLineTools/Library/Frameworks/Python3.framework/Versions"),
                 tool: .python, source: "Apple CLT")
        versions(in: library.appending(path: "PostgreSQL"), tool: .postgres, source: "PostgreSQL")
        versions(in: URL(filePath: "/Applications/Postgres.app/Contents/Versions"), tool: .postgres, source: "Postgres.app")
        add(local.appending(path: "go"), tool: .go, source: "Go SDK")
        for folder in children(local) where folder.lastPathComponent.hasPrefix("mysql") {
            add(folder, tool: .mysql, source: "MySQL")
        }

        let extra = UserDefaults.standard.stringArray(forKey: "developerRuntimeFolders") ?? []
        let folders = ["Documents/development tools", "Developer/Tools"].map { home.appending(path: $0) }
        for location in folders + extra.filter({ $0.hasPrefix("/") }).map({ URL(filePath: $0) }) {
            if Task.isCancelled { return [] }
            let root = location.lastPathComponent == "bin" ? location.deletingLastPathComponent() : location
            guard root.path != "/", root != home else { continue }
            let source = L10n.tr("开发目录", "Developer folder")
            inspect(root, source: source)
            for child in children(root) {
                if Task.isCancelled { return [] }
                let name = child.lastPathComponent
                if let tool = Self.identify(name) {
                    add(child, tool: tool, source: source)
                    versions(in: child, tool: tool, source: source)
                } else if name.contains(where: \.isNumber) || child.pathExtension == "jdk" {
                    inspect(child, source: source)
                }
            }
        }
        for (key, tool) in [("JAVA_HOME", Tool.java), ("MAVEN_HOME", .maven), ("M2_HOME", .maven),
                            ("GRADLE_HOME", .gradle), ("GOROOT", .go), ("MYSQL_HOME", .mysql)] {
            if let path = environment[key], path.hasPrefix("/") {
                add(URL(filePath: path), tool: tool, source: key)
            }
        }
        // Recognize installations already on the GUI process's PATH without
        // reading dotfiles, adding a shim directory or prepending /usr/bin.
        for path in (environment["PATH"] ?? "").split(separator: ":").prefix(64) where path.hasSuffix("/bin") && path.hasPrefix("/") {
            let root = URL(filePath: String(path)).deletingLastPathComponent()
            if root.path != "/usr" && !root.path.hasPrefix("/System/") {
                inspect(root, source: "PATH")
            }
        }
        guard !Task.isCancelled else { return [] }
        return found.sorted { a, b in
            if a.tool != b.tool { return a.tool.rawValue < b.tool.rawValue }
            let order = a.version.compare(b.version, options: .numeric)
            return order == .orderedSame ? a.home.path < b.home.path : order == .orderedDescending
        }
    }

    private static func identify(_ name: String) -> Tool? {
        let base = name.lowercased().prefix { $0 != "@" }
        switch base {
        case "openjdk", "jdk", "java": return .java
        case "mysql", "mysql-client": return .mysql
        case "node", "nodejs": return .node
        case "python", "python3": return .python
        case "go", "golang": return .go
        case "maven", "apache-maven": return .maven
        case "redis": return .redis
        case "php": return .php
        case "ruby": return .ruby
        case "gradle": return .gradle
        case "postgres", "postgresql", "libpq": return .postgres
        default: return nil
        }
    }

    private mutating func inspect(_ folder: URL, source: String) {
        for tool in Tool.allCases {
            if Task.isCancelled { return }
            add(folder, tool: tool, source: source)
        }
    }

    private mutating func versions(in folder: URL, tool: Tool, source: String) {
        for root in children(folder) {
            if Task.isCancelled { return }
            add(root, tool: tool, source: source)
        }
    }

    private mutating func add(_ base: URL, tool: Tool, source: String, keg: Bool = false) {
        guard !Task.isCancelled else { return }
        let layouts: [String]
        switch tool {
        case .java: layouts = ["Contents/Home", "libexec/openjdk.jdk/Contents/Home", ""]
        case .node: layouts = ["installation", ""]
        case .python where keg:
            // Older versioned formulae expose python3 in the embedded
            // framework; the unversioned symlink at the keg root is optional.
            let stem = "Frameworks/Python.framework/Versions"
            let versions = children(base.appending(path: stem)).map(\.lastPathComponent).filter {
                $0.range(of: #"\A3\.[0-9]{1,3}\z"#, options: .regularExpression) != nil
            }
            layouts = [""] + versions.map { stem + "/" + $0 }
        case .maven, .gradle, .go: layouts = ["libexec", ""]
        default: layouts = [""]
        }
        for layout in layouts {
            let folder = layout.isEmpty ? base : base.appending(path: layout)
            let file = folder.appending(path: "bin/" + tool.command)
            var info = stat()
            guard stat(file.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
                  info.st_mode & (S_IWOTH | S_ISUID | S_ISGID) == 0, info.st_size > 4,
                  info.st_uid == 0 || info.st_uid == getuid(),
                  FileManager.default.isExecutableFile(atPath: file.path) else { continue }
            let identity = Identity(tool: tool, device: info.st_dev, inode: info.st_ino)
            if seen.contains(identity) { return }
            let home = folder.resolvingSymlinksInPath().standardizedFileURL
            if keg && !layout.isEmpty && !home.path.hasPrefix(base.resolvingSymlinksInPath().path + "/") { continue }
            let bin = home.appending(path: "bin")
            let executable = bin.appending(path: tool.command)
            let binary = executable.resolvingSymlinksInPath()
            guard !home.path.contains(":"), home.path.rangeOfCharacter(from: .controlCharacters) == nil,
                  binary.path.hasPrefix(home.path + "/"), !binary.path.hasPrefix("/usr/bin/"),
                  !binary.path.hasPrefix("/System/"), validCommand(binary, tool: tool) else { continue }
            if tool == .java && !FileManager.default.isExecutableFile(atPath: bin.appending(path: "javac").path) { continue }
            // mise may ship binaries without development headers. Accept a version
            // directory only below the dedicated install root, never an arbitrary folder.
            let managed = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".local/share/mise/installs")
            let fromMise = source == "mise" && base.deletingLastPathComponent().deletingLastPathComponent().path == managed.path
                && home.path.hasPrefix(managed.path + "/")
            let exact = fromMise ? release(base.resolvingSymlinksInPath().lastPathComponent) : nil
            guard let release = version(tool, at: home, keg: keg ? base : nil) ?? exact else { continue }
            seen.insert(identity)
            found.append(ToolchainCandidate(tool: tool, version: release, home: home, bin: bin,
                                            executable: executable, source: source))
            return
        }
    }

    private func validCommand(_ file: URL, tool: Tool) -> Bool {
        guard let header = read(file, count: 4), header.count == 4 else { return false }
        if tool == .maven || tool == .gradle {
            guard header.starts(with: [0x23, 0x21]), let text = text(file) else { return false }
            return !text.contains("@@HOMEBREW_")
        }
        let magic = header.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self).bigEndian }
        return [0xfeedfacf, 0xcffaedfe, 0xcafebabe, 0xbebafeca, 0xcafebabf, 0xbfbafeca].contains(magic)
    }

    private func version(_ tool: Tool, at home: URL, keg: URL?) -> String? {
        func header(_ paths: [String], _ key: String) -> String? {
            for path in paths {
                guard let file = text(home.appending(path: path)), let value = macro(key, in: file),
                      let version = release(value) else { continue }
                return version
            }
            return nil
        }
        switch tool {
        case .java:
            let line = text(home.appending(path: "release"))?.split(whereSeparator: \.isNewline)
                .first { $0.hasPrefix("JAVA_VERSION=") }
            guard let line else { return nil }
            let value = line.dropFirst("JAVA_VERSION=".count).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            if value.range(of: #"\A[1-9][0-9]{0,2}\z"#, options: .regularExpression) != nil { return value }
            return release(value)
        case .mysql:
            // The update package may have a fourth component even when the
            // client/server reports three. Never infer this from the keg name.
            guard !FileManager.default.fileExists(atPath: home.appending(path: "bin/mariadbd").path) else { return nil }
            let result = header(["include/mysql/mysql_version.h", "include/mysql_version.h"], "MYSQL_SERVER_VERSION")
            return result?.lowercased().contains("mariadb") == true ? nil : result
        case .node:
            if let file = text(home.appending(path: "include/node/node_version.h")) {
                let values = ["MAJOR", "MINOR", "PATCH"].compactMap { macro("NODE_\($0)_VERSION", in: file) }
                if values.count == 3 { return release(values.joined(separator: ".")) }
            }
        case .go:
            if let line = text(home.appending(path: "VERSION"))?.split(whereSeparator: \.isNewline).first,
               line.hasPrefix("go"), let value = release(String(line.dropFirst(2))) { return value }
        case .maven, .gradle:
            let prefix = tool.rawValue + "-core-"
            for jar in children(home.appending(path: "lib")) where jar.pathExtension == "jar" {
                let stem = jar.deletingPathExtension().lastPathComponent
                if stem.hasPrefix(prefix), let value = release(String(stem.dropFirst(prefix.count))) { return value }
            }
            return nil
        case .python:
            let paths = children(home.appending(path: "include")).filter { $0.lastPathComponent.hasPrefix("python") }
                .map { "include/" + $0.lastPathComponent + "/patchlevel.h" }
            if let value = header(paths, "PY_VERSION") { return value }
        case .postgres:
            if let value = header(["include/pg_config.h", "include/server/pg_config.h",
                                   "include/postgresql/server/pg_config.h", "include/postgresql/pg_config.h"],
                                  "PG_VERSION") { return value }
        case .php:
            if let value = header(["include/php/main/php_version.h", "include/main/php_version.h"], "PHP_VERSION") { return value }
        case .redis:
            if let value = header(["src/version.h", "include/redis/version.h"], "REDIS_VERSION") { return value }
        case .ruby:
            for folder in children(home.appending(path: "include")) where folder.lastPathComponent.hasPrefix("ruby-") {
                if let file = text(folder.appending(path: "ruby/version.h")), let value = macro("RUBY_VERSION", in: file),
                   let version = release(value) { return version }
            }
        }
        let root = keg ?? home
        if let data = read(root.appending(path: "sbom.spdx.json")),
           let manifest = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let first = (manifest["packages"] as? [[String: Any]])?.first,
           let name = first["name"] as? String, Self.identify(name) == tool,
           let version = first["versionInfo"] as? String, let value = release(version) { return value }
        if let keg, let data = read(keg.appending(path: "INSTALL_RECEIPT.json")),
           let receipt = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let source = receipt["source"] as? [String: Any], let versions = source["versions"] as? [String: Any],
           let stable = versions["stable"] as? String, keg.lastPathComponent.split(separator: "_").first == stable[...] {
            return release(stable)
        }
        return nil
    }

    private func macro(_ name: String, in text: String) -> String? {
        for line in text.split(whereSeparator: \.isNewline) where line.contains(name) {
            let fields = line.split(whereSeparator: \.isWhitespace)
            if fields.count >= 3 && fields[0] == "#define" && fields[1] == name { return String(fields[2]) }
        }
        return nil
    }

    private func release(_ raw: String) -> String? {
        let value = raw.trimmingCharacters(in: CharacterSet(charactersIn: "\" \t"))
        guard value.utf8.count < 96,
              value.range(of: #"^[0-9]+(?:\.[0-9]+)+(?:[+_.-]?[A-Za-z0-9][A-Za-z0-9+_.-]*)?$"#,
                          options: .regularExpression) != nil else { return nil }
        return value
    }

    private func children(_ root: URL) -> [URL] {
        guard !Task.isCancelled else { return [] }
        let entries = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [],
                                                                    options: .skipsHiddenFiles)) ?? []
        return Array(entries.prefix(512))
    }

    private func text(_ file: URL) -> String? {
        read(file).flatMap { String(data: $0, encoding: .utf8) }
    }

    static func nvmDefault(in home: URL) -> String? {
        let file = home.appending(path: ".nvm/alias/default")
        guard let data = Self().read(file, count: 4096) else { return nil }
        return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "v"))
    }

    private func read(_ url: URL, count: Int = 262_144) -> Data? {
        guard !Task.isCancelled else { return nil }
        let descriptor = open(url.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard descriptor >= 0 else { return nil }
        defer { close(descriptor) }
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_size > 0,
              count == 4 || info.st_size <= count else { return nil }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: false)
        return try? handle.read(upToCount: count)
    }
}
