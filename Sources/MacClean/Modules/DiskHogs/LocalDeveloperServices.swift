import CryptoKit
import Darwin
import Foundation
import MacCleanKit
import Observation
import Security

/// Only fixed, foreground processes explicitly approved by the user. The
/// manager never adopts another process or sends a signal to a PID from disk.
@MainActor
@Observable
final class LocalDeveloperServices {
    static let shared = LocalDeveloperServices()

    enum Action: Sendable { case start, stop, restart, enableLogin, disableLogin }

    struct Status {
        let managed, running, loginEnabled, busy: Bool
        let reason: String?
        var canStart: Bool { !running && !busy && reason == nil }
        var canStop: Bool { managed && !busy }
        var canRestart: Bool { canStop && reason == nil }
        var canEnableLogin: Bool { !loginEnabled && !busy && reason == nil && (!running || managed) }
    }

    private enum Service: String, Sendable, CaseIterable {
        case mysql = "MySQL", redis = "Redis", nginx = "Nginx", minio = "MinIO", nacos = "Nacos"

        var command: String {
            switch self {
            case .mysql: "mysqld"
            case .redis: "redis-server"
            case .nginx: "nginx"
            case .minio: "minio"
            case .nacos: "java"
            }
        }

        var configuration: String {
            switch self {
            case .mysql: "my.cnf"
            case .redis: "redis.conf"
            case .nginx: "conf/nginx.conf"
            case .minio: "config/minio.env"
            case .nacos: "conf/application.properties"
            }
        }

        var conflicts: Set<String> {
            switch self {
            case .mysql: ["mysqld", "mysqld_safe", "mariadbd"]
            case .redis: ["redis-server", "valkey-server"]
            case .nginx: ["nginx", "openresty"]
            case .minio: ["minio"]
            case .nacos: [] // Compare the running JAR, never just the Java executable.
            }
        }

        var allowedRoots: [String] {
            ["Documents/development tools", "Developer/Tools"].map {
                MCConstants.home.appending(path: $0).appending(path: rawValue.lowercased()).path
            }
        }
    }

    /// Inode and change timestamps identify the exact files the user approved.
    /// No configuration text, environment secrets or launch arguments are stored.
    private struct Stamp: Codable, Equatable, Sendable {
        let device: dev_t
        let inode: ino_t
        let changed, nanos: Int
        let size: off_t

        init?(_ path: String, directory: Bool, owner: uid_t = getuid()) {
            var s = stat()
            guard lstat(path, &s) == 0, s.st_uid == owner, s.st_ino != 0,
                  s.st_mode & S_IFMT == (directory ? S_IFDIR : S_IFREG),
                  s.st_mode & (S_IWGRP | S_IWOTH | S_ISUID | S_ISGID) == 0,
                  directory || (s.st_size > 0 && s.st_nlink == 1) else { return nil }
            device = s.st_dev
            inode = s.st_ino
            // A database can create its own files in a directory while running.
            changed = directory ? 0 : s.st_ctimespec.tv_sec
            nanos = directory ? 0 : s.st_ctimespec.tv_nsec
            size = directory ? 0 : s.st_size
        }
    }

    private struct Approval: Codable, Equatable, Sendable {
        let stamps: [Stamp]
        let codeHash: Data
    }

    // Kept in memory for one request. The UI may store only the digest.
    // The login Approval format and the launch-time recheck remain separate.
    private struct PendingLaunch: Encodable {
        let serviceID: String
        let launcher: String
        let version: String?
        let distributionVersion: String?
        let executable: String
        let configuration: String
        let arguments: [String]
        let approval: Approval
    }

    private struct Plan: Sendable {
        let service: Service
        let root: String
        static let javaHome = "/Library/Java/JavaVirtualMachines/jdk-17.jdk/Contents/Home"
        var executable: String {
            service == .nacos ? Self.javaHome + "/bin/java" : root + "/bin/" + service.command
        }
        var requiresProbe: Bool { service == .nacos || service == .minio }
        var endpoint: LocalServiceEndpoint? {
            guard requiresProbe else { return nil }
            return LocalServiceEndpoint(configuration: configuration, minio: service == .minio)
        }
        var configuration: String { root + "/" + service.configuration }

        init?(root: String) {
            guard let service = Service.allCases.first(where: { $0.allowedRoots.contains(root) }) else { return nil }
            self.service = service
            self.root = root
        }

        init?(_ item: DeveloperRuntime) {
            self.init(root: item.root.path)
            guard item.isService, item.root.isFileURL, item.name == service.rawValue,
                  let binary = item.executable, binary.isFileURL else { return nil }
            if service == .nacos {
                guard [root + "/bin/startup.sh", root + "/target/nacos-server.jar"].contains(binary.path) else { return nil }
            } else if binary.path != executable { return nil }
        }

        func arguments(_ endpoint: LocalServiceEndpoint?) -> [String] {
            switch service {
            case .mysql:
                return ["--defaults-file=" + configuration, "--basedir=" + root, "--datadir=" + root + "/data",
                        "--skip-daemonize", "--bind-address=127.0.0.1", "--loose-mysqlx-bind-address=127.0.0.1"]
            case .redis:
                return [configuration, "--dir", root + "/data", "--daemonize", "no", "--supervised", "no",
                        "--bind", "127.0.0.1", "--protected-mode", "yes"]
            case .nginx:
                return ["-p", root + "/", "-c", configuration, "-g", "daemon off;"]
            case .minio:
                guard let endpoint else { return [] }
                return ["server", root + "/data", "--address", "127.0.0.1:\(endpoint.api)",
                        "--console-address", "127.0.0.1:\(endpoint.console)", "--quiet"]
            case .nacos:
                guard let endpoint else { return [] }
                return ["-Xms256m", "-Xmx768m", "--add-opens=java.base/java.lang=ALL-UNNAMED",
                        "--add-opens=java.base/java.lang.reflect=ALL-UNNAMED",
                        "--add-opens=java.base/java.util=ALL-UNNAMED",
                        "-Dnacos.home=" + root, "-Dnacos.standalone=true", "-Dnacos.deployment.type=merged",
                        "-Duser.home=" + root + "/work", "-Djava.io.tmpdir=" + root + "/work",
                        "-Dloader.path=plugins,plugins/health,plugins/cmdb,plugins/selector",
                        "-Dnacos.remote.grpc.listen.ip=127.0.0.1", "-jar", "target/nacos-server.jar",
                        "--spring.config.additional-location=file:./conf/", "--logging.config=./conf/nacos-logback.xml",
                        "--server.address=127.0.0.1", "--nacos.inetutils.ip-address=127.0.0.1",
                        "--nacos.console.address=127.0.0.1", "--nacos.server.main.port=\(endpoint.api)",
                        "--nacos.console.port=\(endpoint.console)"]
            }
        }

        /// Only read the explicitly selected server's configuration at approval
        /// and launch. A directory listing should not need any credentials.
        func validationProblem() -> String? {
            if requiresProbe && endpoint == nil {
                return service == .minio
                    ? L10n.tr("请检查 config/minio.env 的账号、密码和本机端口，文件权限应为 600。",
                              "Check credentials and local ports in config/minio.env. It must be private (600).")
                    : L10n.tr("请检查 conf/application.properties 的端口和文件权限（600）。",
                              "Check ports and file permissions (600) in conf/application.properties.")
            }
            return nil
        }

        func stamps() -> [Stamp]? {
            guard geteuid() != 0, getuid() == geteuid(),
                  URL(fileURLWithPath: root).resolvingSymlinksInPath().path == root,
                  FileManager.default.isExecutableFile(atPath: executable),
                  FileManager.default.isReadableFile(atPath: configuration) else { return nil }
            var result: [Stamp] = []
            var folders = [root, root + "/bin"]
            switch service {
            case .mysql: folders += [root + "/data", root + "/data/mysql"]
            case .redis: folders += [root + "/data"]
            case .nginx: folders += [root + "/conf", root + "/logs"]
            case .minio: folders += [root + "/config", root + "/data"]
            case .nacos: folders += [root + "/conf", root + "/target", root + "/plugins", root + "/data",
                                      root + "/logs", root + "/work"]
            }
            for path in folders {
                guard let directory = Stamp(path, directory: true) else { return nil }
                result.append(directory)
            }
            if service == .nacos {
                guard URL(fileURLWithPath: executable).resolvingSymlinksInPath().path == executable,
                      let jar = Stamp(root + "/target/nacos-server.jar", directory: false),
                      let jvm = Stamp(Self.javaHome + "/lib/server/libjvm.dylib", directory: false, owner: 0)
                else { return nil }
                result += [jar, jvm]
                // A replacement plugin or a new Spring/logback configuration
                // must invalidate automatic startup, including nested plugins.
                var queue = [root + "/conf", root + "/plugins"]
                while let folder = queue.popLast() {
                    guard let entries = try? FileManager.default.contentsOfDirectory(atPath: folder),
                          entries.count + result.count < 512 else { return nil }
                    for name in entries.sorted() {
                        let path = folder + "/" + name
                        if let child = Stamp(path, directory: true) {
                            result.append(child)
                            queue.append(path)
                        } else if let file = Stamp(path, directory: false) {
                            result.append(file)
                        } else { return nil }
                    }
                }
            }
            guard let binary = Stamp(executable, directory: false, owner: service == .nacos ? 0 : getuid()),
                  let config = Stamp(configuration, directory: false) else { return nil }
            return result + [binary, config]
        }

        private var nativeBinary: Bool {
            let fd = open(executable, O_RDONLY | O_NOFOLLOW_ANY | O_NONBLOCK | O_CLOEXEC)
            guard fd >= 0 else { return false }
            defer { close(fd) }
            var magic: UInt32 = 0
            guard read(fd, &magic, 4) == 4 else { return false }
            return [0xfeedfacf, 0xcffaedfe, 0xcafebabe, 0xbebafeca, 0xcafebabf, 0xbfbafeca].contains(magic)
        }

        private func validIdentifier(_ identifier: String, fields: [String: Any]) -> Bool {
            switch service {
            case .minio:
                // The Go linker also signs arm64 release binaries as a.out.
                return identifier == "a.out" || identifier == "minio" || identifier.hasPrefix("minio-")
            case .nacos:
                return identifier == "com.oracle.java.java" &&
                    fields[kSecCodeInfoTeamIdentifier as String] as? String == "VB5E2TV963"
            default:
                return identifier == service.command || identifier.hasPrefix(service.command + "-")
            }
        }

        func approval() -> Approval? {
            guard let before = stamps(), nativeBinary, validationProblem() == nil else { return nil }
            var code: SecStaticCode?
            var info: CFDictionary?
            let url = URL(fileURLWithPath: executable)
            // Homebrew's native binaries often carry ad-hoc signatures. Verify
            // code integrity and bind the approval to the actual CodeDirectory.
            guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code,
                  SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSCheckAllArchitectures), nil) == errSecSuccess,
                  SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
                  let fields = info as? [String: Any],
                  let identifier = fields[kSecCodeInfoIdentifier as String] as? String,
                  validIdentifier(identifier, fields: fields),
                  let hash = fields[kSecCodeInfoUnique as String] as? Data, !hash.isEmpty,
                  stamps() == before else { return nil }
            return Approval(stamps: before, codeHash: hash)
        }
    }

    private static let preference = "approvedLocalDeveloperServices.v1"
    private var login: [String: Approval] = {
        guard let data = UserDefaults.standard.data(forKey: LocalDeveloperServices.preference) else { return [:] }
        return (try? JSONDecoder().decode([String: Approval].self, from: data)) ?? [:]
    }()
    private var children: [String: Process] = [:]
    private var consoles: [String: URL] = [:]

    var hasManagedWork: Bool { !changing.isEmpty || children.values.contains { $0.isRunning } }

    func managedPID(for item: DeveloperRuntime) -> pid_t? {
        guard let plan = Plan(item), let child = children[plan.root], child.isRunning,
              child.processIdentifier > 1 else { return nil }
        return child.processIdentifier
    }

    func consoleURL(for item: DeveloperRuntime) -> URL? {
        guard children[item.root.path]?.isRunning == true else { return nil }
        return consoles[item.root.path]
    }
    private var changing = Set<String>()
    @ObservationIgnored private var pending: [String: PendingLaunch] = [:]
    @ObservationIgnored private var shuttingDown = false
    @ObservationIgnored private var handledLogin = false
    private(set) var revision = 0
    private(set) var lastMessage: String?

    private init() {}

    // Only for display. The action path still validates the executable,
    // configuration and file identities independently on every launch.
    private var unavailableRoots = Set<String>()
    private(set) var missingLoginPaths: [String] = []

    func refreshAvailability(for items: [DeveloperRuntime]) async {
        let approved = login
        let result = await Task.detached(priority: .utility) {
            var roots = Set(items.filter(\.isService).map { $0.root.path })
            roots.formUnion(approved.keys)
            var invalid = Set<String>()
            var missing = [String]()
            for root in roots {
                let stamps = Plan(root: root)?.stamps()
                if stamps == nil { invalid.insert(root) }
                if let saved = approved[root], saved.stamps != stamps { missing.append(root) }
            }
            return (invalid, missing.sorted())
        }.value
        unavailableRoots = result.0
        missingLoginPaths = result.1.filter { login[$0] == approved[$0] }
    }

    func removeMissingLogin(_ path: String) {
        guard missingLoginPaths.contains(path), let saved = login[path] else { return }
        Task {
            let missing = await Task.detached(priority: .userInitiated) {
                Plan(root: path)?.stamps() != saved.stamps
            }.value
            guard missing, login[path] == saved else { return }
            setLogin(nil, root: path)
        }
    }

    private func setLogin(_ approval: Approval?, root: String) {
        login[root] = approval
        missingLoginPaths.removeAll { $0 == root }
        if let data = try? JSONEncoder().encode(login) {
            UserDefaults.standard.set(data, forKey: Self.preference)
        }
        revision &+= 1
    }

    /// A status badge only needs the live child, not a scan of launch files.
    func isManaging(_ item: DeveloperRuntime) -> Bool {
        children[item.root.path]?.isRunning == true
    }

    func status(for item: DeveloperRuntime) -> Status {
        let root = item.root.path
        let managed = isManaging(item)
        let busy = changing.contains(item.name) || shuttingDown
        let reason: String?
        if let plan = Plan(item) {
            if unavailableRoots.contains(root) {
                reason = plan.service == .nacos
                    ? L10n.tr("请检查 Oracle JDK 17、Nacos 安装目录、插件和文件权限。", "Check Oracle JDK 17, Nacos installation, plugins and permissions.")
                    : L10n.tr("请检查程序、配置、数据目录和权限。", "Check the executable, configuration, data directories and permissions.")
            } else if !managed && item.running {
                reason = L10n.tr("该服务由其他工具启动，请在原工具中管理。", "This service is managed by another tool.")
            } else {
                reason = nil
            }
        } else {
            reason = L10n.tr("请使用原安装工具管理此服务。", "Use the original installer to manage this service.")
        }
        return Status(managed: managed, running: managed || item.running, loginEnabled: login[root] != nil,
                      busy: busy, reason: reason)
    }

    struct LaunchDetails {
        let path: String
        var configuration: String?
        var summary: String?
        var endpoint: LocalServiceEndpoint?
        var arguments: [String] = []
    }

    /// Called once when the confirmation sheet is created, before any launch.
    func launchDescription(for item: DeveloperRuntime) async -> LaunchDetails? {
        pending[item.id] = nil
        guard let plan = Plan(item), let launcher = item.executable else { return nil }
        let (issue, verified, endpoint) = await Task.detached(priority: .userInitiated) {
            (plan.validationProblem(), plan.approval(), plan.endpoint)
        }.value
        guard !shuttingDown, !Task.isCancelled else { return nil }
        if let issue {
            lastMessage = issue
            return nil
        }
        guard let approval = verified else {
            lastMessage = L10n.tr("未能验证程序签名、配置或路径，无法启动。", "Could not verify the signature, configuration or paths.")
            return nil
        }
        pending[item.id] = PendingLaunch(
            serviceID: item.id, launcher: launcher.path, version: item.version, distributionVersion: item.distributionVersion,
            executable: plan.executable, configuration: plan.configuration, arguments: plan.arguments(endpoint), approval: approval
        )
        if let endpoint {
            let method = endpoint.minio
                ? L10n.tr("MinIO 直接读取账号配置，数据目录为 data。", "MinIO reads its credentials file directly and serves the data directory.")
                : L10n.tr("使用 JDK 17 单机启动，沿用现有配置和数据。", "Standalone mode with JDK 17, using existing configuration and data.")
            return LaunchDetails(path: plan.executable, configuration: plan.configuration,
                                 summary: method, endpoint: endpoint)
        }
        let notice = plan.service == .nginx
            ? L10n.tr("监听范围由 Nginx 配置决定。", "The Nginx configuration determines the listening addresses.")
            : L10n.tr("仅监听本机地址 127.0.0.1。", "Listens on 127.0.0.1 only.")
        return LaunchDetails(path: plan.executable, configuration: plan.configuration,
                             summary: notice, arguments: plan.arguments(nil))
    }

    func discardConfirmation(for item: DeveloperRuntime) { pending[item.id] = nil }

    /// Call immediately after launchDescription. This reads only the verified
    /// snapshot, never the credentials file or a second code-signature check.
    func confirmationIdentity(for item: DeveloperRuntime) -> String? {
        guard item.isService, item.root.isFileURL, let launcher = item.executable, launcher.isFileURL,
              let request = pending[item.id], !request.arguments.isEmpty, request.launcher == launcher.path,
              request.version == item.version, request.distributionVersion == item.distributionVersion else { return nil }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        guard let data = try? encoder.encode(request) else { return nil }
        return "local-v1." + Data(SHA256.hash(data: data)).base64EncodedString()
    }

    private func report(_ text: String) -> String {
        lastMessage = text
        revision &+= 1
        return text
    }

    func perform(_ action: Action, for item: DeveloperRuntime) async -> String {
        let root = item.root.path
        let approval = pending.removeValue(forKey: item.id)?.approval
        if action == .disableLogin {
            setLogin(nil, root: root)
            return report(L10n.tr("已取消登录时启动。", "Login startup disabled."))
        }
        guard let plan = Plan(item) else { return report(status(for: item).reason ?? item.name) }
        return await apply(action, plan: plan, approval: approval)
    }

    func startAtLogin() async {
        guard !handledLogin, Bundle.main.bundleIdentifier == MCConstants.bundleIdentifier,
              LaunchAtLoginManager.shared.refreshStatus() else { return }
        handledLogin = true
        for root in login.keys.sorted() {
            guard !shuttingDown && !Task.isCancelled else { return }
            guard let plan = Plan(root: root), let approval = login[root] else { continue }
            _ = await apply(.start, plan: plan, approval: approval, atLogin: true)
        }
    }

    private func apply(_ action: Action, plan: Plan, approval: Approval?, atLogin: Bool = false) async -> String {
        let name = plan.service.rawValue
        let root = plan.root
        let busy = L10n.tr("服务正在操作或应用即将退出。", "Service busy or the app is closing.")
        guard !shuttingDown, !AppOperationActivity.shared.isPreparingUpdate,
              changing.insert(name).inserted else { return report(busy) }
        defer { changing.remove(name) }
        guard let token = try? await AppOperationActivity.shared.begin() else { return report(busy) }
        defer { AppOperationActivity.shared.end(token) }

        if action == .stop { return report(await stop(plan)) }
        let changed = L10n.tr("程序或配置无法验证或已变动，请重新确认。", "Program or configuration changed or failed verification. Confirm again.")
        guard let approval, await Task.detached(priority: .userInitiated, operation: { plan.approval() }).value == approval else {
            return report(name + " · " + changed)
        }
        guard !shuttingDown, !Task.isCancelled, !AppOperationActivity.shared.isPreparingUpdate else { return report(busy) }
        let conflict = L10n.tr("检测到同类服务或无法确认运行状态，请刷新后重试。", "A similar service was found or its status is unknown. Refresh and retry.")
        if action == .enableLogin {
            guard LaunchAtLoginManager.shared.refreshStatus() else {
                return report(L10n.tr("请先在设置中开启 Mac Manager 的登录启动。", "Enable Mac Manager at login in Settings first."))
            }
            guard !login.keys.contains(where: { $0 != root && Plan(root: $0)?.service == plan.service }) else {
                return report(L10n.tr("请先关闭此服务其他版本的登录启动。", "Disable login startup for the other version first."))
            }
            if children[root]?.isRunning != true {
                guard await Self.available(plan), !shuttingDown, plan.stamps() == approval.stamps else { return report(conflict) }
            }
            setLogin(approval, root: root)
            return report(L10n.tr("已设置随 Mac Manager 登录启动。", "Will start with Mac Manager at login."))
        }
        if action == .restart {
            guard children[root]?.isRunning == true else {
                return report(L10n.tr("只能重启本应用托管的服务。", "Only managed services can be restarted."))
            }
            let result = await stop(plan)
            guard children[root] == nil else { return report(result) }
        }
        guard !shuttingDown, !Task.isCancelled, !AppOperationActivity.shared.isPreparingUpdate else { return report(busy) }
        guard !atLogin || login[root] == approval else { return report(changed) }
        guard children[root]?.isRunning != true, await Self.available(plan), !shuttingDown, !Task.isCancelled else { return report(name + " · " + conflict) }
        guard plan.stamps() == approval.stamps else { return report(changed) }
        return report(await launch(plan))
    }

    /// Other Java applications can run alongside Nacos. Match this installation.
    nonisolated private static func available(_ plan: Plan, checkPorts: Bool = true) async -> Bool {
        let service = plan.service
        if checkPorts && plan.requiresProbe {
            guard let endpoint = plan.endpoint, await endpoint.portsFree() else { return false }
        }
        if service == .nacos {
            return !DeveloperRuntime.nacosRunning(at: URL(filePath: plan.root))
        }
        let capacity = Int(proc_listallpids(nil, 0))
        guard capacity > 0 else { return false }
        var pids = [pid_t](repeating: 0, count: capacity + 128)
        let bytes = Int32(pids.count * MemoryLayout<pid_t>.stride)
        let count = Int(proc_listallpids(&pids, bytes))
        guard count > 0 && count < pids.count else { return false }
        var name = [CChar](repeating: 0, count: 256)
        var path = [CChar](repeating: 0, count: 4096)
        let conflicts = service.conflicts
        for pid in pids.prefix(count) where pid > 0 {
            if proc_name(pid, &name, UInt32(name.count)) > 0,
               let process = name.withUnsafeBufferPointer({ String(validatingCString: $0.baseAddress!) }),
               conflicts.contains(process.lowercased()) { return false }
            if proc_pidpath(pid, &path, UInt32(path.count)) > 0,
               let executable = path.withUnsafeBufferPointer({ String(validatingCString: $0.baseAddress!) }),
               let basename = executable.split(separator: "/").last,
               conflicts.contains(basename.lowercased()) { return false }
        }
        return true
    }

    private func launch(_ plan: Plan) async -> String {
        let root = plan.root
        let name = plan.service.rawValue
        let process = Process()
        process.executableURL = URL(fileURLWithPath: plan.executable)
        process.currentDirectoryURL = URL(fileURLWithPath: root, isDirectory: true)
        let endpoint = plan.endpoint
        let arguments = plan.arguments(endpoint)
        guard !arguments.isEmpty else {
            return name + " · " + L10n.tr("请检查服务配置。", "Check service configuration.")
        }
        process.arguments = arguments
        var environment = ["HOME": MCConstants.home.path, "PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "LANG": "en_US.UTF-8"]
        if plan.service == .minio {
            environment["MINIO_CONFIG_ENV_FILE"] = plan.configuration
        } else if plan.service == .nacos {
            environment["JAVA_HOME"] = Plan.javaHome
        }
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { [weak self] exited in
            Task { @MainActor in
                guard let self, self.children[root] === exited else { return }
                self.children[root] = nil
                self.consoles[root] = nil
                self.revision &+= 1
                if !self.changing.contains(name) && !self.shuttingDown {
                    self.lastMessage = name + " · " + L10n.tr("进程已退出。", "Process exited.")
                }
            }
        }
        do { try process.run() } catch {
            return name + " · " + L10n.tr("启动失败，请检查权限。", "Launch failed. Check permissions.")
        }
        children[root] = process
        if let endpoint {
            for _ in 0..<(endpoint.minio ? 45 : 150) {
                try? await Task.sleep(for: .milliseconds(350))
                guard !shuttingDown, !Task.isCancelled, process.isRunning, children[root] === process else { break }
                let ready = await endpoint.ready(pid: process.processIdentifier)
                if ready, process.isRunning, children[root] === process, !shuttingDown {
                    consoles[root] = endpoint.consoleURL
                    revision &+= 1
                    return name + " · " + L10n.tr("已就绪", "Ready") + "   API 127.0.0.1:\(endpoint.api)"
                }
            }
            if process.isRunning {
                return name + " · " + L10n.tr("进程仍在运行，但未确认服务就绪。请查看日志或停止后重试。",
                                               "The process is running but not ready. Check logs or stop and retry.")
            }
        } else {
            try? await Task.sleep(for: .seconds(1))
        }
        guard process.isRunning else {
            return name + " · " + L10n.tr("进程已退出，请检查服务配置、端口和日志。", "Process exited. Check configuration, ports and logs.")
        }
        return name + " · " + L10n.tr("进程已启动。", "Process started.")
    }

    private func stop(_ plan: Plan) async -> String {
        let root = plan.root
        guard let process = children[root], process.isRunning else {
            return L10n.tr("没有由本应用启动的进程。", "No process managed by this app.")
        }
        process.terminate()
        for _ in 0..<(plan.service == .nacos ? 450 : 150) where process.isRunning {
            if Task.isCancelled { break }
            try? await Task.sleep(for: .milliseconds(100))
        }
        guard !process.isRunning else {
            return L10n.tr("正在等待服务安全退出，未强制结束。", "Waiting for graceful shutdown. The process was not forced to exit.")
        }
        if children[root] === process { children[root] = nil; consoles[root] = nil }
        return plan.service.rawValue + " · " + L10n.tr("已停止。", "Stopped.")
    }

    func stopAll() {
        shuttingDown = true
        for process in children.values where process.isRunning { process.terminate() }
    }
}

extension LocalDeveloperServices {
    private typealias Issue = LocalServicePorts.Problem
    private typealias Edit = @Sendable (String, Data) throws -> (text: String, ports: [Int])

    func withAccountChange(for item: DeveloperRuntime, perform: () async throws -> Void) async throws {
        guard !shuttingDown, let plan = Plan(item), [.mysql, .nacos].contains(plan.service),
              isManaging(item), changing.insert(item.name).inserted else { throw Issue.busy }
        defer { changing.remove(item.name) }
        try await perform()
    }

    func supportsPorts(for item: DeveloperRuntime) -> Bool {
        Plan(item) != nil && LocalServicePorts.Format(rawValue: item.name) != nil
    }

    func loadPorts(for item: DeveloperRuntime) async throws -> LocalServicePorts {
        guard let plan = Plan(item), let format = LocalServicePorts.Format(rawValue: item.name) else { throw Issue.unsupported }
        return try await Self.inspect(plan) { text, revision in
            try LocalServicePorts.Document(text, format: format).current(revision: revision)
        }
    }

    func savePorts(for item: DeveloperRuntime, original: LocalServicePorts, port: Int, console: Int?) async throws -> String {
        guard let format = LocalServicePorts.Format(rawValue: item.name) else { throw Issue.unsupported }
        return try await updateConfiguration(for: item, message: L10n.tr("端口已保存。", "Ports saved.")) { text, revision in
            guard revision == original.revision else { throw Issue.changed }
            let document = try LocalServicePorts.Document(text, format: format)
            guard port != original.port || console != original.console else {
                throw Issue(L10n.tr("端口未变化。", "No port changes."))
            }
            return try document.updating(port: port, console: console)
        }
    }

    func inspectCredentialConfiguration(for item: DeveloperRuntime,
                                        inspect: @escaping @Sendable (String) throws -> Bool) async throws -> Bool {
        guard let plan = Plan(item), [.redis, .minio].contains(plan.service) else { throw Issue.unsupported }
        return try await Self.inspect(plan) { text, _ in try inspect(text) }
    }

    func updateCredentialConfiguration(for item: DeveloperRuntime,
                                       edit: @escaping @Sendable (String) throws -> String) async throws -> String {
        guard let plan = Plan(item), [.redis, .minio].contains(plan.service) else { throw Issue.unsupported }
        return try await updateConfiguration(for: item, message: L10n.tr("密码已保存。", "Password saved.")) { text, _ in
            (try edit(text), [])
        }
    }

    private func updateConfiguration(for item: DeveloperRuntime, message: String, edit: @escaping Edit) async throws -> String {
        guard let plan = Plan(item) else { throw Issue.unsupported }
        guard !item.running, !isManaging(item) else { throw Issue.running }
        let activity = AppOperationActivity.shared
        guard !shuttingDown, !activity.isPreparingUpdate, changing.insert(item.name).inserted else { throw Issue.busy }
        defer { changing.remove(item.name) }
        let token = try await activity.begin()
        defer { activity.end(token) }
        guard !shuttingDown, !isManaging(item) else { throw Issue.busy }
        try await Self.writeChanges(plan, edit: edit)
        pending[item.id] = nil
        let requiresLogin = login[plan.root] != nil
        if requiresLogin { setLogin(nil, root: plan.root) }
        return report(message + (requiresLogin
            ? L10n.tr(" 原登录自启授权已失效，请重新开启。", " Enable launch at login again to approve this configuration.")
            : ""))
    }

    /// Run all file and signature checks off the main actor. Only an explicit
    /// editor request reaches here, never a row in the inventory.
    nonisolated private static func inspect<T: Sendable>(
        _ plan: Plan, operation: @Sendable (String, Data) throws -> T
    ) async throws -> T {
        try Task.checkCancellation()
        guard let approval = plan.approval() else { throw Issue.changed }
        let file = try ConfigurationFile(plan)
        guard plan.stamps() == approval.stamps else { throw Issue.changed }
        return try operation(file.text, try revision(of: approval))
    }

    nonisolated private static func revision(of approval: Approval) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return Data(SHA256.hash(data: try encoder.encode(approval)))
    }

    nonisolated private static func writeChanges(_ plan: Plan, edit: Edit) async throws {
        try Task.checkCancellation()
        guard let approval = plan.approval() else { throw Issue.changed }
        let file = try ConfigurationFile(plan)
        guard plan.stamps() == approval.stamps else { throw Issue.changed }
        let replacement = try edit(file.text, try revision(of: approval))
        if !replacement.ports.isEmpty, !(await LocalServiceEndpoint.portsFree(replacement.ports)) {
            for port in replacement.ports {
                try Task.checkCancellation()
                let free = replacement.ports.count == 1 ? false : await LocalServiceEndpoint.portsFree([port])
                if !free {
                    throw Issue(L10n.format("端口 \(port) 已被占用或无法确认可用。", "Port \(port) is in use or unavailable."))
                }
            }
            throw Issue(L10n.tr("端口状态已变化，请重试。", "Port availability changed. Try again."))
        }
        // The previous port may belong to another program. Only the newly
        // selected endpoints must be free, but the target must be stopped.
        guard await available(plan, checkPorts: false) else { throw Issue.running }
        try Task.checkCancellation()
        try file.replace(with: replacement.text, plan: plan, approval: approval)
    }

    private struct ConfigurationFile {
        private static let limit = 524_288
        let text: String

        init(_ plan: Plan) throws {
            let fd = open(plan.configuration, O_RDONLY | O_CLOEXEC | O_NONBLOCK | O_NOFOLLOW_ANY)
            guard fd >= 0 else { throw Issue.changed }
            let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
            defer { try? handle.close() }
            var info = stat()
            guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1,
                  info.st_uid == geteuid(), info.st_mode & (S_IWGRP | S_IWOTH) == 0, info.st_size > 0,
                  info.st_size <= Self.limit, let bytes = try handle.read(upToCount: Self.limit + 1),
                  bytes.count == info.st_size, !bytes.contains(0), let value = String(data: bytes, encoding: .utf8)
            else { throw Issue.unsupported }
            text = value
        }

        func replace(with replacement: String, plan: Plan, approval: Approval) throws {
            let bytes = Data(replacement.utf8)
            guard !bytes.isEmpty, bytes.count <= Self.limit, !bytes.contains(0),
                  !bytes.elementsEqual(text.utf8) else { throw Issue.unsupported }
            // Stage outside conf/ so Nacos never sees the temporary file and
            // its complete approval can be compared again before publishing.
            let root = open(plan.root, O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC)
            guard root >= 0 else { throw Issue.changed }
            defer { close(root) }
            let target = URL(fileURLWithPath: plan.configuration)
            let directory = open(target.deletingLastPathComponent().path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC)
            guard directory >= 0 else { throw Issue.changed }
            defer { close(directory) }
            let temp = ".manager-" + UUID().uuidString
            let fd = openat(root, temp, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
            guard fd >= 0 else { throw CocoaError(.fileWriteNoPermission) }
            defer { unlinkat(root, temp, 0) }
            let writer = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
            try writer.write(contentsOf: bytes)
            try writer.synchronize()
            try writer.close()
            if plan.requiresProbe && LocalServiceEndpoint(configuration: plan.root + "/" + temp, minio: plan.service == .minio) == nil {
                throw Issue.unsupported
            }
            guard plan.stamps() == approval.stamps, let expected = approval.stamps.last else { throw Issue.changed }
            var now = stat()
            guard fstatat(directory, target.lastPathComponent, &now, AT_SYMLINK_NOFOLLOW) == 0,
                  now.st_dev == expected.device, now.st_ino == expected.inode,
                  now.st_ctimespec.tv_sec == expected.changed, now.st_ctimespec.tv_nsec == expected.nanos,
                  now.st_mode & S_IWUSR != 0 else { throw Issue.changed }
            try Task.checkCancellation()
            guard renameat(root, temp, directory, target.lastPathComponent) == 0 else {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
        }
    }
}
