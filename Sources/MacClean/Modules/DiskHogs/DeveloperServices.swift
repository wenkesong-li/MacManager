import Darwin
import Foundation
import MacCleanKit

/// Only service definitions from current, verified Homebrew core kegs qualify.
/// A scanned executable path is never used to launch or terminate a process.
enum DeveloperServices {
    enum Action: Sendable, Equatable {
        case start, stop, restart, enableAutoStart, disableAutoStart
    }

    struct Service: Identifiable, Sendable, Equatable {
        let id: String
        let formula: String
        let running: Bool
        let autoStart: Bool
        let status: String
        let path: String
        let lock: String?
        fileprivate let loaded: Bool
        fileprivate let pid: Int?
        fileprivate let target: Target
    }

    private struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ text: String) { errorDescription = text }
        static var changed: Self {
            Self(L10n.tr("安装或服务状态已变化，请刷新后重试。", "Installation or service state changed. Refresh and retry."))
        }
    }

    fileprivate struct Target: Sendable, Equatable {
        let id: String
        let prefix: String
        let root: URL
        let installation: HomebrewUpgrade
        let executable: URL
        var name: String { installation.token }
        var qualifiedName: String { "homebrew/core/" + name }
        var labels: [String] { ["sh.brew." + name, "homebrew.mxcl." + name] }

        init?(_ runtime: DeveloperRuntime) {
            let formulae = ["MySQL": "mysql", "MariaDB": "mariadb", "Redis": "redis",
                            "PostgreSQL": "postgresql", "Apache HTTP Server": "httpd", "Nginx": "nginx",
                            "MinIO": "minio", "Memcached": "memcached", "Caddy": "caddy", "PHP": "php"]
            guard let base = formulae[runtime.name],
                  let prefix = ["/opt/homebrew", "/usr/local"].first(where: { runtime.root.path.hasPrefix($0 + "/Cellar/") }),
                  let executable = runtime.executable,
                  let formula = HomebrewUpgrade.formula(at: runtime.root),
                  formula.token == base || formula.token.range(of: "^" + base + #"@[0-9]+(?:\.[0-9]+)*$"#,
                                                               options: .regularExpression) != nil else { return nil }
            self.id = runtime.id
            self.prefix = prefix
            self.root = runtime.root
            self.installation = formula
            self.executable = executable
            guard valid else { return nil }
        }

        var valid: Bool {
            guard getuid() != 0, getuid() == geteuid(),
                  root.deletingLastPathComponent().path == prefix + "/Cellar/" + name,
                  root.resolvingSymlinksInPath().path == root.path,
                  executable.resolvingSymlinksInPath().path.hasPrefix(root.path + "/"),
                  FileManager.default.isExecutableFile(atPath: executable.path),
                  HomebrewUpgrade.formula(at: root) == installation else { return false }
            var found = false
            for label in labels {
                let file = root.appending(path: label + ".plist")
                var s = stat()
                if lstat(file.path, &s) == 0 {
                    guard validPlist(file, label: label, userAgent: false) else { return false }
                    found = true
                } else if errno != ENOENT { return false }
            }
            return found
        }

        // A server started outside brew after the scan is not ours to replace.
        func hasIndependentProcess() -> Bool {
            let server = name.hasPrefix("php") ? root.appending(path: "sbin/php-fpm") : executable
            var binary = stat()
            guard stat(server.path, &binary) == 0 else { return true }
            let capacity = max(512, Int(proc_listallpids(nil, 0)) + 128)
            var pids = [pid_t](repeating: 0, count: capacity)
            let count = proc_listallpids(&pids, Int32(capacity * MemoryLayout<pid_t>.stride))
            guard count > 0 else { return true }
            var path = [CChar](repeating: 0, count: 4096)
            for pid in pids.prefix(Int(count)) where pid > 0 {
                guard proc_pidpath(pid, &path, UInt32(path.count)) > 0 else { continue }
                var file = stat()
                if stat(path, &file) == 0 && file.st_dev == binary.st_dev && file.st_ino == binary.st_ino { return true }
            }
            return false
        }

        func validPlist(_ url: URL, label: String, userAgent: Bool) -> Bool {
            let fd = open(url.path, O_RDONLY | O_NONBLOCK | O_CLOEXEC | O_NOFOLLOW_ANY)
            guard fd >= 0 else { return false }
            let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
            defer { try? handle.close() }
            var info = stat()
            guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_mode & S_IWOTH == 0,
                  info.st_uid == geteuid() || (!userAgent && info.st_uid == 0),
                  info.st_size > 0, info.st_size <= 1_048_576,
                  let data = try? handle.read(upToCount: Int(info.st_size)),
                  let values = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
                  values["Label"] as? String == label,
                  let file = values["Program"] as? String ?? (values["ProgramArguments"] as? [String])?.first,
                  file.hasPrefix("/"), (values["UserName"] as? String ?? NSUserName()) == NSUserName() else { return false }
            let path = URL(filePath: file).resolvingSymlinksInPath().path
            return path.hasPrefix(root.path + "/") && FileManager.default.isExecutableFile(atPath: path)
        }
    }

    private struct Info: Decodable {
        let name: String
        let service_name: String
        let running: Bool
        let loaded: Bool
        let registered: Bool?
        let pid: Int?
        let user: String?
        let status: String
        let exit_code: Int?
        let loaded_file: String?
    }

    static func scan(_ runtimes: [DeveloperRuntime]) async throws -> [Service] {
        guard geteuid() != 0, geteuid() == getuid() else { return [] }
        var result: [Service] = []
        let targets = runtimes.compactMap(Target.init)
        for group in Dictionary(grouping: targets, by: \.prefix).values {
            try Task.checkCancellation()
            let rows = try await info(group)
            for target in group {
                guard let row = rows.first(where: { $0.name == target.name }) else { continue }
                let manual = !row.running && !target.name.hasPrefix("php") &&
                    runtimes.first(where: { $0.id == target.id })?.running == true
                result.append(snapshot(target, row, manual: manual))
            }
        }
        return result.sorted { $0.formula.localizedStandardCompare($1.formula) == .orderedAscending }
    }

    private static func snapshot(_ target: Target, _ row: Info, manual: Bool = false) -> Service {
        var reason: String?
        var registered = false
        let unavailable = L10n.tr("无法核实服务归属，请在终端检查。", "Service ownership could not be verified.")
        let foreign = L10n.tr("由系统或其他用户管理", "Managed by the system or another user")
        let agents = MCConstants.home.appending(path: "Library/LaunchAgents")
        if !target.labels.contains(row.service_name) { reason = unavailable }
        if let owner = row.user, !owner.isEmpty, owner != NSUserName() { reason = foreign }
        if row.running && (!row.loaded || row.pid == nil) { reason = unavailable }
        if let file = row.loaded_file, !file.isEmpty {
            let actual = URL(filePath: file).resolvingSymlinksInPath().path
            let recognized = target.labels.contains { label in
                actual == target.root.appending(path: label + ".plist").path ||
                    actual == agents.appending(path: label + ".plist").path
            }
            if !recognized { reason = unavailable }
        }
        for label in target.labels {
            let name = label + ".plist"
            var statbuf = stat()
            if lstat("/Library/LaunchDaemons/" + name, &statbuf) == 0 { reason = foreign }
            let agent = agents.appending(path: name)
            if lstat(agent.path, &statbuf) == 0 {
                if registered || !target.validPlist(agent, label: label, userAgent: true) { reason = unavailable }
                registered = true
            } else if errno != ENOENT { reason = unavailable }
        }
        if let value = row.registered, value != registered, reason == nil { reason = unavailable }
        if manual { reason = L10n.tr("检测到独立进程，未由 Homebrew 接管", "A separate instance is already running") }
        let status: String
        if row.running {
            status = L10n.tr("运行中", "Running")
        } else if row.status == "error" {
            status = L10n.tr("异常退出", "Exited with an error") + (row.exit_code.map { " · \($0)" } ?? "")
        } else if row.loaded {
            status = L10n.tr("已加载，未运行", "Loaded, not running")
        } else {
            status = L10n.tr("已停止", "Stopped")
        }
        return Service(id: target.id, formula: target.name, running: row.running, autoStart: registered,
                       status: status, path: target.root.path, lock: reason, loaded: row.loaded,
                       pid: row.pid, target: target)
    }

    private static func info(_ targets: [Target]) async throws -> [Info] {
        guard let first = targets.first else { return [] }
        let data = try await invoke(first, ["info", "--json"] + targets.map(\.qualifiedName), readOnly: true)
        guard let rows = try? JSONDecoder().decode([Info].self, from: data) else {
            throw Failure(L10n.tr("无法读取 Homebrew 服务状态，请检查 brew services info --json。",
                          "Could not read Homebrew service information."))
        }
        return rows
    }

    private static func current(_ target: Target) async throws -> Service {
        guard let row = try await info([target]).first(where: { $0.name == target.name }) else { throw Failure.changed }
        return snapshot(target, row, manual: !row.running && target.hasIndependentProcess())
    }

    private static func invoke(_ target: Target, _ arguments: [String], readOnly: Bool = false) async throws -> Data {
        try Task.checkCancellation()
        guard target.valid else { throw Failure.changed }
        let environment = [
            "-i", "HOME=" + MCConstants.home.path, "USER=" + NSUserName(), "LOGNAME=" + NSUserName(),
            "LANG=en_US.UTF-8", "PATH=/usr/bin:/bin:/usr/sbin:/sbin:" + target.prefix + "/bin",
            "NONINTERACTIVE=1", "GIT_TERMINAL_PROMPT=0", "SUDO_ASKPASS=/usr/bin/false",
            "HOMEBREW_NO_SUDO=1", "HOMEBREW_NO_AUTO_UPDATE=1", "HOMEBREW_NO_INSTALL_CLEANUP=1",
            "HOMEBREW_NO_ANALYTICS=1", "HOMEBREW_NO_ASK=1", "HOMEBREW_NO_COLOR=1"
        ]
        let args = environment + [target.prefix + "/bin/brew", "services"] + arguments
        switch await BoundedProcess.run("/usr/bin/env", args, timeout: .seconds(readOnly ? 15 : 90)) {
        case .cancelled: throw CancellationError()
        case .timedOut:
            throw Failure(L10n.tr("Homebrew 响应超时，请刷新服务状态。", "Homebrew timed out. Refresh service status."))
        case .launchFailed:
            throw Failure(L10n.tr("无法启动 Homebrew。", "Could not launch Homebrew."))
        case .exited(let code, _, _) where code != 0:
            throw Failure(L10n.format("Homebrew 服务命令失败（退出码 \(code)），请刷新后在终端核对。",
                          "Homebrew service command failed (exit \(code)). Refresh and check in Terminal."))
        case .exited(_, let output, _): return output
        }
    }

    private static let coordinator = Coordinator()

    static func perform(_ action: Action, service: Service) async throws -> String {
        try await coordinator.perform(action, service: service)
    }

    private actor Coordinator {
        private var busy = false

        func perform(_ action: Action, service: Service) async throws -> String {
            guard !busy else { throw Failure(L10n.tr("正在处理其他服务，请稍后重试。", "Another service operation is running.")) }
            busy = true
            defer { busy = false }
            let target = service.target
            guard service.lock == nil, try await current(target) == service else { throw Failure.changed }

            func send(_ commands: String...) async throws {
                _ = try await invoke(target, commands + [target.qualifiedName])
            }

            let expectRunning = action != .stop && action != .disableAutoStart
            let expectAuto = action == .enableAutoStart || (service.autoStart && action != .disableAutoStart)
            switch action {
            case .stop:
                guard service.running || service.loaded else { throw Failure.changed }
                if service.autoStart {
                    // "kill" reports success for KeepAlive services even when it does nothing.
                    // --keep unloads the job but leaves its login registration intact.
                    let help = try await invoke(target, ["stop", "--help"], readOnly: true)
                    if String(decoding: help, as: UTF8.self).contains("--keep") {
                        try await send("stop", "--keep")
                    } else {
                        try await send("kill")
                    }
                } else {
                    try await send("stop")
                }
            case .disableAutoStart:
                guard service.autoStart else { throw Failure.changed }
                try await send("stop")
            case .start, .restart, .enableAutoStart:
                guard action != .enableAutoStart || !service.autoStart,
                      action != .start || !service.running else { throw Failure.changed }
                if service.autoStart {
                    try await send(service.loaded ? "restart" : "start")
                } else {
                    // Starting an already-running temporary service is a no-op in brew.
                    // Unload it first. Never use "restart" to relaunch a temporary job,
                    // as some Homebrew versions implicitly register it at login.
                    if service.loaded {
                        try await send("stop")
                        let ended = try await current(target)
                        guard !ended.loaded, !ended.running, !ended.autoStart, ended.lock == nil else {
                            throw Failure.changed
                        }
                    }
                    try await send(expectAuto ? "start" : "run")
                }
            }

            // brew can exit 0 for a no-op. Report success only after observing the requested state.
            for delay in [350, 900, 1400] {
                try await Task.sleep(for: .milliseconds(delay))
                let after = try await current(target)
                if after.lock == nil, after.running == expectRunning, after.autoStart == expectAuto,
                   action != .restart || service.pid == nil || after.pid != service.pid {
                    return service.formula + " · " + after.status + " · " +
                        (after.autoStart ? L10n.tr("登录自启已开启", "Login enabled") : L10n.tr("登录自启已关闭", "Login disabled"))
                }
            }
            throw Failure(L10n.tr("未能确认服务已达到目标状态，请刷新或查看服务日志。",
                          "Could not confirm the requested state. Refresh or inspect the service log."))
        }
    }
}
