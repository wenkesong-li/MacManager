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
        case mysql = "MySQL", redis = "Redis", nginx = "Nginx"

        var command: String {
            switch self {
            case .mysql: "mysqld"
            case .redis: "redis-server"
            case .nginx: "nginx"
            }
        }

        var configuration: String {
            switch self {
            case .mysql: "my.cnf"
            case .redis: "redis.conf"
            case .nginx: "conf/nginx.conf"
            }
        }

        var conflicts: Set<String> {
            switch self {
            case .mysql: ["mysqld", "mysqld_safe", "mariadbd"]
            case .redis: ["redis-server", "valkey-server"]
            case .nginx: ["nginx", "openresty"]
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

        init?(_ path: String, directory: Bool) {
            var s = stat()
            guard lstat(path, &s) == 0, s.st_uid == getuid(), s.st_ino != 0,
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

    private struct Plan: Sendable {
        let service: Service
        let root: String
        var executable: String { root + "/bin/" + service.command }
        var configuration: String { root + "/" + service.configuration }

        init?(root: String) {
            guard let service = Service.allCases.first(where: { $0.allowedRoots.contains(root) }) else { return nil }
            self.service = service
            self.root = root
        }

        init?(_ item: DeveloperRuntime) {
            self.init(root: item.root.path)
            guard item.isService, item.root.isFileURL, item.name == service.rawValue,
                  let binary = item.executable, binary.isFileURL, binary.path == executable else { return nil }
        }

        var arguments: [String] {
            switch service {
            case .mysql:
                ["--defaults-file=" + configuration, "--basedir=" + root, "--datadir=" + root + "/data",
                 "--skip-daemonize", "--bind-address=127.0.0.1", "--loose-mysqlx-bind-address=127.0.0.1"]
            case .redis:
                [configuration, "--dir", root + "/data", "--daemonize", "no", "--supervised", "no",
                 "--bind", "127.0.0.1", "--protected-mode", "yes"]
            case .nginx:
                ["-p", root + "/", "-c", configuration, "-g", "daemon off;"]
            }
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
            }
            for path in folders {
                guard let directory = Stamp(path, directory: true) else { return nil }
                result.append(directory)
            }
            guard let binary = Stamp(executable, directory: false),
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

        func approval() -> Approval? {
            guard let before = stamps(), nativeBinary else { return nil }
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
                  identifier == service.command || identifier.hasPrefix(service.command + "-"),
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
    private var changing = Set<String>()
    @ObservationIgnored private var pending: [String: Approval] = [:]
    @ObservationIgnored private var shuttingDown = false
    @ObservationIgnored private var handledLogin = false
    private(set) var revision = 0
    private(set) var lastMessage: String?

    private init() {}

    var missingLoginPaths: [String] {
        login.compactMap { root, approval in
            Plan(root: root)?.stamps() == approval.stamps ? nil : root
        }.sorted()
    }

    func removeMissingLogin(_ path: String) {
        guard missingLoginPaths.contains(path) else { return }
        setLogin(nil, root: path)
    }

    private func setLogin(_ approval: Approval?, root: String) {
        login[root] = approval
        if let data = try? JSONEncoder().encode(login) {
            UserDefaults.standard.set(data, forKey: Self.preference)
        }
        revision &+= 1
    }

    func status(for item: DeveloperRuntime) -> Status {
        let root = item.root.path
        let managed = children[root]?.isRunning == true
        let busy = changing.contains(item.name) || shuttingDown
        let reason: String?
        if item.name == "MinIO" {
            reason = L10n.tr("需要原启动器提供凭据，避免使用默认账号。", "Use the original launcher to supply credentials and avoid default accounts.")
        } else if let plan = Plan(item) {
            if plan.stamps() == nil {
                reason = L10n.tr("请检查程序、配置、数据目录和权限。", "Check the executable, configuration, data directories and permissions.")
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

    /// Called once when the confirmation sheet is created, before any launch.
    func launchDescription(for item: DeveloperRuntime) -> String {
        pending[item.id] = nil
        guard let plan = Plan(item), let approval = plan.approval() else {
            return L10n.tr("未能验证程序签名、配置或路径，无法启动。", "Could not verify the signature, configuration or paths.")
        }
        pending[item.id] = approval
        let details = ([plan.executable] + plan.arguments).joined(separator: "\n")
        let notice = plan.service == .nginx
            ? L10n.tr("监听范围由 Nginx 配置决定。", "The Nginx configuration determines the listening addresses.")
            : L10n.tr("使用本机地址 127.0.0.1。", "Using local address 127.0.0.1.")
        return details + "\n\n" + notice + " " + L10n.tr("仅运行你信任的本地程序和配置。", "Run only trusted local binaries and configurations.")
    }

    private func report(_ text: String) -> String {
        lastMessage = text
        revision &+= 1
        return text
    }

    func perform(_ action: Action, for item: DeveloperRuntime) async -> String {
        let root = item.root.path
        let approval = pending.removeValue(forKey: item.id)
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
            guard children[root]?.isRunning == true || Self.available(plan.service) else { return report(conflict) }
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
        guard children[root]?.isRunning != true, Self.available(plan.service) else { return report(name + " · " + conflict) }
        guard plan.stamps() == approval.stamps else { return report(changed) }
        return report(await launch(plan))
    }

    /// Check for conflicting servers without reading their arguments, environment
    /// or PID files. Treat an incomplete process listing conservatively.
    private static func available(_ service: Service) -> Bool {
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
        process.arguments = plan.arguments
        process.environment = ["HOME": MCConstants.home.path, "PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "LANG": "en_US.UTF-8"]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { [weak self] exited in
            Task { @MainActor in
                guard let self, self.children[root] === exited else { return }
                self.children[root] = nil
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
        try? await Task.sleep(for: .seconds(1))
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
        for _ in 0..<150 where process.isRunning {
            if Task.isCancelled { break }
            try? await Task.sleep(for: .milliseconds(100))
        }
        guard !process.isRunning else {
            return L10n.tr("正在等待服务安全退出，未强制结束。", "Waiting for graceful shutdown. The process was not forced to exit.")
        }
        if children[root] === process { children[root] = nil }
        return plan.service.rawValue + " · " + L10n.tr("已停止。", "Stopped.")
    }

    func stopAll() {
        shuttingDown = true
        for process in children.values where process.isRunning { process.terminate() }
    }
}
