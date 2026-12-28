import Darwin
import Foundation
import MacCleanKit

/// Discovery never launches installed binaries or sources a shell profile.
/// Shared JVMs are matched to their main JAR, not just a process name.
struct DeveloperRuntime: Identifiable, Sendable {
    let name: String
    let version: String?
    let distributionVersion: String?
    let root: URL
    let executable: URL?
    let source: String
    let isService: Bool
    let running: Bool
    let active: Bool
    var id: String { name + ":" + root.path }

    private struct Tool {
        let name: String
        let commands: [String]
        let service: Bool
        init(_ name: String, _ commands: [String], service: Bool = false) {
            self.name = name
            self.commands = commands
            self.service = service
        }
    }

    private static let tools: [Tool] = [
        Tool("Node.js", ["node"]), Tool("Java", ["java"]), Tool("Python", ["python3", "python"]),
        Tool("Go", ["go"]), Tool("Ruby", ["ruby"]), Tool("Rust", ["rustc"]), Tool("PHP", ["php"]),
        Tool("Bun", ["bun"]), Tool("Deno", ["deno"]), Tool("Dart", ["dart"]), Tool("Flutter", ["flutter"]),
        Tool("Swift", ["swift", "swiftc"]), Tool(".NET", ["dotnet"]),
        Tool("Maven", ["mvn"]), Tool("Gradle", ["gradle"]),
        Tool("MariaDB", ["mariadbd"], service: true), Tool("MySQL", ["mysqld"], service: true),
        Tool("Redis", ["redis-server"], service: true), Tool("PostgreSQL", ["postgres"], service: true),
        Tool("MongoDB", ["mongod"], service: true), Tool("Nginx", ["nginx"], service: true),
        Tool("MinIO", ["minio"], service: true), Tool("Apache HTTP Server", ["httpd"], service: true),
        Tool("Memcached", ["memcached"], service: true), Tool("Caddy", ["caddy"], service: true)
    ]

    private struct Installation {
        let root: URL
        let source: String
        let version: String?
    }

    private struct Identity: Hashable {
        let device: dev_t
        let inode: ino_t

        init?(_ url: URL) {
            var info = stat()
            guard stat(url.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { return nil }
            device = info.st_dev
            inode = info.st_ino
        }
    }

    static func scan(inventory: [DeveloperInventory.Entry], folders: [URL] = []) async -> [DeveloperRuntime] {
        await withTaskGroup(of: [DeveloperRuntime].self) { group in
            group.addTask(priority: .utility) { await discover(inventory, folders: folders) }
            return await group.next() ?? []
        }
    }

    private static func discover(_ inventory: [DeveloperInventory.Entry], folders: [URL]) async -> [DeveloperRuntime] {
        let environment = ProcessInfo.processInfo.environment
        let path = (environment["PATH"] ?? "").split(separator: ":").filter { $0.hasPrefix("/") }
            .map { URL(filePath: String($0)) }
        let running = processes()
        let installations = candidates(inventory, folders: folders)
        var rows: [DeveloperRuntime] = []
        var seen = Set<Identity>()
        for tool in tools {
            if Task.isCancelled { return [] }
            var preferred = path.lazy.compactMap { match(tool, in: $0) }.first
            if tool.name == "Java", let home = environment["JAVA_HOME"], home.hasPrefix("/") {
                preferred = match(tool, in: URL(filePath: home).appending(path: "bin")) ?? preferred
            }
            if tool.name == "Node.js", preferred == nil {
                preferred = defaultNode(installations)
            }
            let preferredID = preferred.flatMap(Identity.init)
            for install in installations {
                if Task.isCancelled { return [] }
                let root = install.root
                let dirs: [String]
                switch tool.name {
                case "Java": dirs = ["Contents/Home/bin", "libexec/openjdk.jdk/Contents/Home/bin", "bin"]
                case "Node.js": dirs = ["bin", "installation/bin"]
                case "Swift": dirs = ["usr/bin", "bin"]
                case "Gradle", "Maven": dirs = ["libexec/bin", "bin"]
                case ".NET": dirs = ["", "bin"]
                case "MinIO": dirs = ["bin", ""]
                default: dirs = ["bin", "sbin"]
                }
                guard let command = dirs.lazy.compactMap({ match(tool, in: root.appending(path: $0)) }).first,
                      let identity = Identity(command) else { continue }
                // MariaDB provides a mysqld compatibility alias.
                if tool.name == "MySQL", isExecutable(root.appending(path: "bin/mariadbd")) { continue }
                guard seen.insert(identity).inserted else { continue }
                let packageVersion = install.source == "Apple" ? nil : install.version
                let release = versions(tool.name, at: root, command: command, package: packageVersion)
                rows.append(Self(name: tool.name, version: release.version, distributionVersion: release.distribution,
                                 root: root, executable: command,
                                 source: install.source, isService: tool.service,
                                 running: running.contains(identity), active: preferredID == identity))
            }
            // Include real PATH-only installations, but skip Apple launch shims,
            // embedded application helpers, and shell wrappers (not installations).
            if let command = preferred?.resolvingSymlinksInPath(), let identity = preferredID,
               !seen.contains(identity), !command.path.hasPrefix("/usr/bin/"),
               !command.path.hasPrefix("/usr/sbin/"), !command.path.hasPrefix("/System/"),
               !command.path.contains(".app/"),
               nativeExecutable(command) {
                let root = command.deletingLastPathComponent().deletingLastPathComponent()
                seen.insert(identity)
                let release = versions(tool.name, at: root, command: command)
                rows.append(Self(name: tool.name, version: release.version, distributionVersion: release.distribution,
                                 root: root, executable: command, source: "PATH", isService: tool.service,
                                 running: running.contains(identity), active: true))
            }
        }
        for candidate in installations {
            if Task.isCancelled { return [] }
            let jar = candidate.root.appending(path: "target/nacos-server.jar")
            let script = candidate.root.appending(path: "bin/startup.sh")
            guard let fingerprint = Identity(jar), isExecutable(script), seen.insert(fingerprint).inserted else { continue }
            let release = await nacosVersion(jar)
            rows.append(Self(name: "Nacos", version: release, distributionVersion: nil, root: candidate.root, executable: script,
                             source: candidate.source, isService: true, running: nacosRunning(at: candidate.root), active: false))
        }
        // Keep related versions adjacent, and frequently used runtimes above
        // the fold even on machines with many Java and Maven installations.
        let order = ["Node.js", "MySQL", "Redis", "PostgreSQL", "Python", "Java", "Go"]
        return rows.sorted {
            if $0.name != $1.name {
                let a = order.firstIndex(of: $0.name) ?? order.count
                let b = order.firstIndex(of: $1.name) ?? order.count
                return a == b ? $0.name < $1.name : a < b
            }
            if $0.active != $1.active { return $0.active }
            return $0.root.path.localizedStandardCompare($1.root.path) == .orderedDescending
        }
    }

    private static func nacosVersion(_ jar: URL) async -> String? {
        let member = "META-INF/MANIFEST.MF"
        let info = await BoundedProcess.run("/usr/bin/unzip", ["-Z", "-l", jar.path, member], timeout: .seconds(2))
        let lines = info.stdoutText.split(whereSeparator: \.isNewline)
        guard !Task.isCancelled, info.succeeded, lines.count == 1,
              let size = lines[0].split(whereSeparator: \.isWhitespace).dropFirst(3).first.flatMap({ Int($0) }),
              (1...65_536).contains(size) else { return nil }
        let manifest = await BoundedProcess.run("/usr/bin/unzip", ["-p", jar.path, member], timeout: .seconds(2))
        guard manifest.succeeded, manifest.stdoutData.count == size else { return nil }
        let contents = manifest.stdoutText
        let title = field("Implementation-Title:", in: contents)
        let fallback = title?.lowercased().contains("nacos") == true
            ? title?.split(separator: " ").last.map(String.init) : nil
        guard let version = field("Implementation-Version:", in: contents) ?? fallback, version.count < 96,
              version.range(of: #"^[0-9]+(?:[.][0-9]+)+(?:[-+._][A-Za-z0-9._-]+)?$"#, options: .regularExpression) != nil else { return nil }
        return version
    }

    private static func processes() -> Set<Identity> {
        var result = Set<Identity>()
        _ = anyProcess { pid, binary in
            if binary.lastPathComponent == "minio", serviceArgument(pid, java: false) != .server { return false }
            if let identity = Identity(binary) { result.insert(identity) }
            return false
        }
        return result
    }

    /// FlyEnv launches a relative target/nacos-server.jar after changing
    /// directory. A foreground launch can instead supply an absolute JAR path.
    static func nacosRunning(at root: URL) -> Bool {
        guard let target = Identity(root.appending(path: "target/nacos-server.jar")) else { return false }
        return anyProcess { pid, binary in
            guard binary.lastPathComponent == "java", case .jar(let argument) = serviceArgument(pid, java: true) else { return false }
            if argument.hasPrefix("/") { return Identity(URL(filePath: argument)) == target }
            var paths = proc_vnodepathinfo()
            let size = Int32(MemoryLayout.size(ofValue: paths))
            guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &paths, size) == size else { return false }
            let path = withUnsafeBytes(of: &paths.pvi_cdir.vip_path) {
                String(bytes: $0.prefix { $0 != 0 }, encoding: .utf8)
            }
            guard let path, path.hasPrefix("/") else { return false }
            let cwd = URL(filePath: path, directoryHint: .isDirectory)
            return Identity(URL(filePath: argument, relativeTo: cwd)) == target
        }
    }

    private static func anyProcess(_ matches: (pid_t, URL) -> Bool) -> Bool {
        let count = max(512, Int(proc_listallpids(nil, 0)) + 128)
        var pids = [pid_t](repeating: 0, count: count)
        let n = proc_listallpids(&pids, Int32(count * MemoryLayout<pid_t>.stride))
        var buffer = [CChar](repeating: 0, count: 4096)
        for pid in pids.prefix(max(0, Int(n))) where pid > 0 {
            if Task.isCancelled { break }
            let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
            guard length > 0, let path = buffer.withUnsafeBufferPointer({ String(validatingCString: $0.baseAddress!) }),
                  path.hasPrefix("/") else { continue }
            if matches(pid, URL(filePath: path)) { return true }
        }
        return false
    }

    private enum ServiceArgument: Equatable { case jar(String), server }

    /// Inspect only this user's java/minio process. KERN_PROCARGS2 contains
    /// NUL-delimited argv and an environment. Never convert the buffer to
    /// text, traverse past argc, or retain options, environment or secrets.
    private static func serviceArgument(_ pid: pid_t, java: Bool) -> ServiceArgument? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout.size(ofValue: info))
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size,
              info.pbi_uid == geteuid(), info.pbi_ruid == getuid() else { return nil }
        var query = [CTL_KERN, KERN_PROCARGS2, pid]
        let capacity = min(1_048_576, max(0, sysconf(_SC_ARG_MAX)))
        guard capacity > MemoryLayout<Int32>.size else { return nil }
        let raw = UnsafeMutableRawBufferPointer.allocate(byteCount: capacity, alignment: MemoryLayout<Int32>.alignment)
        defer {
            _ = memset_s(raw.baseAddress, capacity, 0, capacity)
            raw.deallocate()
        }
        var length = capacity
        guard sysctl(&query, 3, raw.baseAddress, &length, nil, 0) == 0,
              length > MemoryLayout<Int32>.size, length <= capacity else { return nil }
        let argc = Int(raw.load(as: Int32.self))
        guard argc >= 2, argc <= length,
              let end = raw[MemoryLayout<Int32>.size..<length].firstIndex(of: 0) else { return nil }
        var index = end
        while index < length, raw[index] == 0 { index += 1 }
        var skipValue = false
        var expectJar = false
        for number in 0..<argc {
            guard index < length, let terminator = raw[index..<length].firstIndex(of: 0) else { return nil }
            let token = raw[index..<terminator]
            index = terminator + 1
            if number == 0 || skipValue { skipValue = false; continue }
            if expectJar {
                let name = "nacos-server.jar"
                guard token.elementsEqual(name.utf8) || token.suffix(name.utf8.count + 1).elementsEqual(("/" + name).utf8),
                      let path = String(bytes: token, encoding: .utf8) else { return nil }
                return .jar(path)
            }
            if !java, token.elementsEqual("server".utf8) { return .server }
            // Stop at an unrelated main class, another JAR or a non-server
            // subcommand. A later "-jar" may be application data.
            guard token.first == 45 else { return nil }
            if java, token.elementsEqual("-jar".utf8) { expectJar = true; continue }
            let options = java ? ["-cp", "-classpath", "--class-path", "-p", "--module-path", "--upgrade-module-path",
                                  "--add-opens", "--add-exports", "--add-reads", "--add-modules", "--limit-modules",
                                  "--patch-module", "--enable-native-access"] : ["--config-dir", "--certs-dir", "-C", "-S"]
            skipValue = options.contains { token.elementsEqual($0.utf8) }
            if java, token.elementsEqual("-m".utf8) || token.starts(with: "--module=".utf8) { return nil }
        }
        return nil
    }

    private static func match(_ tool: Tool, in directory: URL) -> URL? {
        for name in tool.commands {
            let url = directory.appending(path: name)
            if isExecutable(url) { return url }
        }
        return nil
    }

    private static func isExecutable(_ url: URL) -> Bool {
        FileManager.default.isExecutableFile(atPath: url.path) && Identity(url) != nil
    }

    private static func defaultNode(_ installations: [Installation]) -> URL? {
        let alias = MCConstants.home.appending(path: ".nvm/alias/default")
        guard var value = text(alias)?.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        if value.hasPrefix("v") { value.removeFirst() }
        guard !value.isEmpty, value.allSatisfy({ $0.isNumber || $0 == "." }) else { return nil }
        return installations.filter { install in
            guard install.source == "nvm" else { return false }
            let label = install.root.lastPathComponent
            return label == "v" + value || label.hasPrefix("v" + value + ".")
        }.sorted { $0.root.path.localizedStandardCompare($1.root.path) == .orderedDescending }
        .first?.root.appending(path: "bin/node")
    }

    private static func candidates(_ inventory: [DeveloperInventory.Entry], folders: [URL]) -> [Installation] {
        var list = inventory.filter { $0.kind == .installed && $0.url.pathExtension != "app" }
            .map { Installation(root: $0.url, source: $0.source, version: $0.version) }
        let custom = L10n.tr("自定义目录", "Custom folder")
        let home = MCConstants.home
        let development = home.appending(path: "Documents/development tools")
        let locations = [development, home.appending(path: "Developer/Tools"),
                         home.appending(path: ".sdkman/candidates"), URL(filePath: "/opt/local")]
        var visited = Set(list.map { $0.root.resolvingSymlinksInPath().path })
        func add(_ location: URL) {
            let url = location.resolvingSymlinksInPath()
            guard visited.insert(url.path).inserted, isDirectory(url) else { return }
            let name = url.lastPathComponent
            let normalized = name.lowercased()
            let release = normalized.hasPrefix("apache-maven-") ? String(name.dropFirst("apache-maven-".count)) : nil
            list.append(Installation(root: url, source: custom, version: release))
        }
        for location in locations + folders where location.isFileURL && isDirectory(location) {
            let dir = location.lastPathComponent.lowercased() == "bin" ? location.deletingLastPathComponent() : location
            if dir.path != development.path { add(dir) }
            for child in children(dir).prefix(256) {
                if Task.isCancelled { return [] }
                guard isDirectory(child), child.pathExtension != "app" else { continue }
                add(child)
                let name = child.lastPathComponent.lowercased()
                if ["maven", "gradle", "jdk", "java", "mysql", "redis", "node", "nodejs", "go",
                    "python", "rust", "postgresql", "php", "nginx", "nacos", "minio"].contains(name) {
                    for release in children(child).prefix(96) where release.lastPathComponent.contains(where: \.isNumber) {
                        add(release)
                    }
                }
            }
        }
        for dir in ["/usr/local/mysql", "/usr/local/share/dotnet", "/Library/PostgreSQL"] {
            let url = URL(filePath: dir)
            add(url)
            if dir == "/Library/PostgreSQL" { for child in children(url) { add(child) } }
        }
        for dir in [".bun", ".deno", ".dotnet"] { add(home.appending(path: dir)) }
        return list
    }

    private static func isDirectory(_ url: URL) -> Bool {
        var info = stat()
        return stat(url.path, &info) == 0 && info.st_mode & S_IFMT == S_IFDIR
    }

    private static func children(_ url: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [],
                                                      options: .skipsHiddenFiles)) ?? []
    }

    private static func data(_ url: URL, limit: Int = 262_144) -> Data? {
        let fd = open(url.path, O_RDONLY | O_NONBLOCK | O_CLOEXEC | O_NOFOLLOW)
        guard fd >= 0 else { return nil }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? file.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { return nil }
        return try? file.read(upToCount: limit)
    }

    private static func nativeExecutable(_ url: URL) -> Bool {
        guard let magic = data(url, limit: 4), magic.count == 4 else { return false }
        return [0xfeedfacf, 0xcffaedfe, 0xcafebabe, 0xbebafeca, 0xcafebabf]
            .contains(magic.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self).bigEndian })
    }

    private static func text(_ url: URL) -> String? {
        data(url).flatMap { String(data: $0, encoding: .utf8) }
    }

    private static func field(_ prefix: String, in text: String) -> String? {
        guard let line = text.split(whereSeparator: \.isNewline).first(where: { $0.hasPrefix(prefix) }) else { return nil }
        return String(line.dropFirst(prefix.count)).trimmingCharacters(in: CharacterSet(charactersIn: " \t\""))
    }

    private static func versions(_ name: String, at root: URL, command: URL, package: String? = nil)
        -> (version: String?, distribution: String?) {
        guard name == "MySQL" else { return (package ?? readVersion(name, at: root, command: command), nil) }

        // The installed server and its update package can have different version
        // strings. Read their own macros rather than stripping a dotted component.
        for path in ["include/mysql/mysql_version.h", "include/mysql_version.h"] {
            guard let header = text(root.appending(path: path)) else { continue }
            func macro(_ key: String) -> String? {
                for line in header.split(whereSeparator: \.isNewline) {
                    let fields = line.split(whereSeparator: \.isWhitespace)
                    guard fields.count >= 3, fields[0] == "#define", fields[1] == key else { continue }
                    let value = fields[2].trimmingCharacters(in: CharacterSet(charactersIn: "\""))
                    if value.first?.isNumber == true, value.count < 96 { return value }
                }
                return nil
            }
            guard let server = macro("MYSQL_SERVER_VERSION") else { continue }
            let update = macro("MYSQL_SERVER_VERSION_WITH_UPDATE") ?? readVersion(name, at: root, command: command) ?? package
            return (server, update == server ? nil : update)
        }
        // A package receipt alone is not evidence of a particular server build.
        return (nil, readVersion(name, at: root, command: command) ?? package)
    }

    private static func readVersion(_ name: String, at root: URL, command: URL) -> String? {
        if let bytes = data(root.appending(path: "sbom.spdx.json")),
           let manifest = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any],
           let packages = manifest["packages"] as? [[String: Any]],
           let item = packages.first(where: { ($0["name"] as? String)?.lowercased() == name.lowercased() }),
           let version = item["versionInfo"] as? String, version.count < 96 { return version }
        switch name {
        case "MariaDB":
            for path in ["include/mysql/mysql_version.h", "include/mysql_version.h"] {
                guard let header = text(root.appending(path: path)) else { continue }
                if let release = field("#define MYSQL_SERVER_VERSION_WITH_UPDATE ", in: header)
                    ?? field("#define MYSQL_SERVER_VERSION ", in: header) { return release }
            }
        case "Java":
            for path in ["Contents/Home/release", "release"] {
                if let release = text(root.appending(path: path)) { return field("JAVA_VERSION=", in: release) }
            }
        case "Node.js":
            if let header = text(root.appending(path: "include/node/node_version.h")) {
                let parts = ["MAJOR", "MINOR", "PATCH"].compactMap { field("#define NODE_\($0)_VERSION ", in: header) }
                if parts.count == 3 { return parts.joined(separator: ".") }
            }
        case "Go":
            return text(root.appending(path: "VERSION"))?.split(whereSeparator: \.isNewline).first.map(String.init)
        case "Swift":
            // The Apple Command Line Tools receipt reports a package build,
            // not the compiler version. Use the bundled SwiftPM module header.
            let module = root.appending(path: "usr/lib/swift/pm/PluginAPI/PackagePlugin.swiftmodule")
            for interface in children(module) where interface.pathExtension == "swiftinterface" {
                if let header = text(interface),
                   let line = field("// swift-compiler-version: Apple Swift version ", in: header),
                   let version = line.split(separator: " ").first, version.first?.isNumber == true {
                    return String(version)
                }
            }
        case "Maven", "Gradle":
            let prefix = name.lowercased() + "-core-"
            for folder in ["lib", "libexec/lib"] {
                for jar in children(root.appending(path: folder)) where jar.pathExtension == "jar" {
                    let file = jar.deletingPathExtension().lastPathComponent
                    if file.hasPrefix(prefix), file.dropFirst(prefix.count).first?.isNumber == true {
                        return String(file.dropFirst(prefix.count))
                    }
                }
            }
        case "MinIO":
            // MinIO ships a release timestamp in its executable. Read just that
            // marker with a bounded map; do not run 'minio --version'.
            var info = stat()
            guard stat(command.path, &info) == 0, info.st_size < 160_000_000,
                  let binary = try? Data(contentsOf: command, options: .alwaysMapped) else { return nil }
            let marker = Data("RELEASE.".utf8)
            var start = 0
            while !Task.isCancelled, start < binary.count, let range = binary.range(of: marker, in: start..<binary.count) {
                start = range.upperBound
                if let version = String(data: binary[range.lowerBound...].prefix(28), encoding: .utf8),
                   version.range(of: #"^RELEASE\.\d{4}-\d{2}-\d{2}T\d{2}-\d{2}-\d{2}Z$"#, options: .regularExpression) != nil {
                    return version
                }
            }
        default: break
        }
        return nil
    }
}
