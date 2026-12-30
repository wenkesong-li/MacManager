import Darwin
import Foundation
import MacCleanKit
import os

/// Executes only the allowlisted local clients. Discovery results, the user's PATH,
/// current Docker context and shell startup scripts are not executable input.
enum DeploymentCLI {
    enum Program: Sendable { case brew, docker, mise }

    private struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ text: String) { errorDescription = text }
        static var invalid: Self { Self(L10n.tr("部署参数不受支持。", "Unsupported deployment arguments.")) }
    }

    private static let prefixes = ["/opt/homebrew", "/usr/local"]
    private static let passwords: Set<String> = ["MYSQL_ROOT_PASSWORD", "POSTGRES_PASSWORD"]

    static func url(_ program: Program) -> URL? {
        guard geteuid() == getuid(), geteuid() != 0 else { return nil }
        let locations: [String]
        switch program {
        case .brew:
            locations = prefixes.map { $0 + "/bin/brew" } + ["/usr/local/Homebrew/bin/brew"]
        case .mise:
            locations = prefixes.map { $0 + "/bin/mise" } + [MCConstants.home.appending(path: ".local/bin/mise").path]
        case .docker:
            let desktop = "/Applications/Docker.app/Contents/Resources/bin/docker"
            locations = [desktop, MCConstants.home.path + desktop] + prefixes.map { $0 + "/bin/docker" }
        }
        for location in locations {
            let resolved = URL(filePath: location).resolvingSymlinksInPath()
            let path = resolved.path
            let client = program == .docker ? "docker" : "mise"
            let keg = program != .brew && prefixes.contains { prefix in
                let parts = resolved.pathComponents
                return path.hasPrefix(prefix + "/Cellar/\(client)/") &&
                    parts.count == 8 && parts.suffix(2) == ["bin", client]
            }
            guard locations.contains(path) || keg, trusted(path, kind: S_IFREG),
                  FileManager.default.isExecutableFile(atPath: path) else { continue }
            return resolved
        }
        return nil
    }

    private static func trusted(_ path: String, kind: mode_t) -> Bool {
        var item = URL(filePath: path)
        var expected = kind
        while item.path != "/" {
            var info = stat()
            guard lstat(item.path, &info) == 0, info.st_mode & S_IFMT == expected,
                  info.st_uid == 0 || info.st_uid == geteuid() else { return false }
            if expected != S_IFSOCK {
                // /Applications and standard Homebrew directories may allow
                // the admin group to write. Reject writable binaries.
                guard info.st_mode & S_IWOTH == 0,
                      info.st_mode & S_IWGRP == 0 ||
                        (expected == S_IFDIR && (info.st_gid == 80 || info.st_uid == 0 && info.st_gid <= 1))
                else { return false }
            }
            expected = S_IFDIR
            item.deleteLastPathComponent()
        }
        return true
    }

    private static var socket: String? {
        let paths = [MCConstants.home.appending(path: ".docker/run/docker.sock").path, "/private/var/run/docker.sock"]
        return paths.first { trusted($0, kind: S_IFSOCK) }
    }

    private static func validate(_ program: Program, _ args: [String], _ secrets: [String: String]) throws {
        guard !args.isEmpty, args.count <= 128, args.allSatisfy({ !$0.contains("\0") && $0.utf8.count <= 4096 }),
              secrets.keys.allSatisfy(passwords.contains),
              secrets.values.allSatisfy({ !$0.isEmpty && !$0.contains("\0") && $0.utf8.count <= 4096 }) else {
            throw Failure.invalid
        }
        if secrets.isEmpty && args == ["--version"] { return }
        switch program {
        case .brew:
            guard secrets.isEmpty else { throw Failure.invalid }
            if args == ["formulae"] || args == ["list", "--formula", "--versions"] { return }
            if args.count > 3, args.prefix(3) == ["info", "--json=v2", "--formula"],
               args.dropFirst(3).allSatisfy({ name in ToolchainTool.allCases.contains { $0.matches(formula: name) } }) {
                return
            }
            guard args.count == 2, args[0] == "install",
                  args[1].range(of: #"\A(?:homebrew/core/)?[a-z0-9][a-z0-9@+._-]*\z"#, options: .regularExpression) != nil
            else { throw Failure.invalid }
        case .mise:
            guard secrets.isEmpty, args.count == 2 else { throw Failure.invalid }
            if args[0] == "ls-remote", ToolchainTool(rawValue: args[1]) != nil { return }
            let parts = args[1].split(separator: "@", omittingEmptySubsequences: false)
            guard args[0] == "install", parts.count == 2, let tool = ToolchainTool(rawValue: String(parts[0])),
                  tool == .java ? VersionPackages.canonicalJava(String(parts[1])) != nil
                    : parts[1].range(of: #"\A[0-9]{1,6}(?:\.[0-9]{1,6}){1,5}\z"#, options: .regularExpression) != nil
            else { throw Failure.invalid }
        case .docker:
            if secrets.isEmpty {
                if args == ["ps", "-a", "--format", "{{.Names}}"] ||
                    args == ["volume", "ls", "--format", "{{.Name}}"] || args == ["info"] { return }
                if args.count == 4, args.prefix(3) == ["inspect", "--format", "{{.State.Status}}"],
                   args[3].range(of: #"\A[a-zA-Z0-9][a-zA-Z0-9_.-]*\z"#, options: .regularExpression) != nil { return }
            }
            // The catalog validates image, ports and volumes. Do not allow
            // global overrides to redirect a request, or credentials in argv.
            let overrides = ["--host", "--context", "--config", "--tls", "--env-file", "-H", "-c"]
            guard args[0] == "run", args.contains("--detach"), !args.contains(where: { arg in
                overrides.contains(where: arg.hasPrefix) || passwords.contains { arg.contains($0 + "=") }
            }) else { throw Failure.invalid }
            let names = Set(zip(args, args.dropFirst()).compactMap { flag, value in
                flag == "-e" || flag == "--env" ? value : nil
            } + args.filter { $0.hasPrefix("--env=") }.map { String($0.dropFirst(6)) })
            guard names.intersection(passwords) == Set(secrets.keys) else { throw Failure.invalid }
        }
    }

    static func run(_ program: Program, _ arguments: [String], environment: [String: String] = [:],
                    timeout: TimeInterval = 900, progress: @escaping @Sendable (String) -> Void = { _ in }) async throws -> String {
        try Task.checkCancellation()
        guard timeout.isFinite, timeout > 0 else { throw Failure.invalid }
        try validate(program, arguments, environment)
        let cancelled = OSAllocatedUnfairLock(initialState: false)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                DispatchQueue.global(qos: .utility).async {
                    continuation.resume(with: Result {
                        try execute(program, arguments, environment, timeout, progress, cancelled)
                    })
                }
            }
        } onCancel: {
            cancelled.withLock { $0 = true }
        }
    }

    private static func execute(_ program: Program, _ arguments: [String], _ secrets: [String: String],
                                _ timeout: TimeInterval, _ progress: @Sendable (String) -> Void,
                                _ cancelled: OSAllocatedUnfairLock<Bool>) throws -> String {
        guard !cancelled.withLock({ $0 }) else { throw CancellationError() }
        guard let executable = url(program) else {
            let name = program == .brew ? "Homebrew" : program == .mise ? "mise" : "Docker"
            throw Failure(L10n.format("未找到可信的 \(name) 客户端。", "No trusted \(name) client found."))
        }
        var args = arguments
        var env = ["HOME": MCConstants.home.path, "USER": NSUserName(), "LOGNAME": NSUserName(),
                   "LANG": "en_US.UTF-8", "PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
        switch program {
        case .brew:
            env["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin:" + executable.deletingLastPathComponent().path
            env["NONINTERACTIVE"] = "1"
            env["GIT_TERMINAL_PROMPT"] = "0"
            env["SUDO_ASKPASS"] = "/usr/bin/false"
            for key in ["AUTO_UPDATE", "ANALYTICS", "ASK", "INSTALL_CLEANUP", "COLOR", "SUDO"] {
                env["HOMEBREW_NO_" + key] = "1"
            }
        case .mise:
            env["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin"
            env["MISE_IGNORED_CONFIG_PATHS"] = "/"
            env["MISE_NO_HOOKS"] = "1"
            env["MISE_NO_ENV"] = "1"
            env["MISE_LOCKFILE"] = "0"
            env["MISE_COLOR"] = "0"
            env["GIT_TERMINAL_PROMPT"] = "0"
            env["SUDO_ASKPASS"] = "/usr/bin/false"
        case .docker:
            if args != ["--version"] {
                guard let socket else {
                    throw Failure(L10n.tr("未发现本机 Docker 套接字，请先启动 Docker。", "Start Docker to make its local socket available."))
                }
                args.insert(contentsOf: ["--host", "unix://" + socket], at: 0)
            }
            env["DOCKER_CONFIG"] = "/var/empty"
            for (name, value) in secrets { env[name] = value }
        }

        let process = Process()
        process.executableURL = executable
        process.currentDirectoryURL = URL(filePath: "/")
        process.arguments = args
        process.environment = env
        process.standardInput = FileHandle.nullDevice
        let stdout = Pipe(), stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr
        var streams = [stdout, stderr].map { pollfd(fd: $0.fileHandleForReading.fileDescriptor, events: Int16(POLLIN), revents: 0) }
        for stream in streams {
            guard fcntl(stream.fd, F_SETFL, O_NONBLOCK) == 0 else { throw CocoaError(.fileReadUnknown) }
        }
        guard !cancelled.withLock({ $0 }) else { throw CancellationError() }
        do { try process.run() } catch { throw Failure(L10n.tr("无法启动部署命令。", "Could not start deployment.")) }

        let started = ContinuousClock.now
        let deadline = started.advanced(by: .seconds(min(timeout, 86_400)))
        var output = Data()
        var errors = Data()
        var bytes = [UInt8](repeating: 0, count: 16_384)
        var lastUpdate = started - .seconds(1)
        var truncated = false
        // Poll both descriptors on this utility queue. Never wait for EOF from
        // a grandchild after the client exits, or block on one pipe alone.
        while true {
            if cancelled.withLock({ $0 }) || ContinuousClock.now >= deadline {
                stop(process)
                if cancelled.withLock({ $0 }) { throw CancellationError() }
                throw Failure(L10n.tr("部署命令超时，请刷新后确认状态。", "Deployment timed out. Refresh to check the result."))
            }
            let running = process.isRunning
            let count = poll(&streams, 2, running ? 60 : 0)
            if count < 0 {
                if errno == EINTR { continue }
                stop(process)
                throw CocoaError(.fileReadUnknown)
            }
            if !running && count == 0 { break }
            for i in streams.indices where streams[i].revents != 0 {
                let n = read(streams[i].fd, &bytes, bytes.count)
                if n <= 0 {
                    if n == 0 || (errno != EINTR && errno != EAGAIN) { streams[i].fd = -1 }
                    continue
                }
                let chunk = bytes.prefix(n)
                if i == 0 {
                    let remaining = 2_097_152 - output.count
                    output.append(contentsOf: chunk.prefix(remaining))
                    truncated = truncated || n > remaining
                } else if secrets.isEmpty {
                    errors.append(contentsOf: chunk)
                    if errors.count > 8192 { errors.removeFirst(errors.count - 8192) }
                }
                if secrets.isEmpty, ContinuousClock.now - lastUpdate >= .milliseconds(100),
                   let line = summary(chunk) {
                    lastUpdate = .now
                    progress(line)
                }
            }
        }
        guard !cancelled.withLock({ $0 }) else { throw CancellationError() }
        let code = process.terminationStatus
        if code != 0 {
            let detail = summary(errors).map { " · " + $0 } ?? ""
            throw Failure(L10n.format("部署命令失败（退出码 \(code)）\(detail)", "Deployment failed (exit \(code))\(detail)"))
        }
        if truncated && arguments[0] != "install" {
            throw Failure(L10n.tr("命令结果过长，请缩小范围。", "Command output is too large."))
        }
        let result = String(decoding: output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        if !secrets.isEmpty {
            // Never forward raw diagnostic text from a credential-bearing job.
            guard result.range(of: #"\A[a-f0-9]{64}\z"#, options: .regularExpression) != nil,
                  !secrets.values.contains(result) else {
                throw Failure(L10n.tr("未能确认容器 ID，请刷新后核对。", "Could not verify the container ID. Refresh to check."))
            }
        }
        return result
    }

    private static func summary(_ bytes: some Collection<UInt8>) -> String? {
        let text = String(decoding: bytes.suffix(2048), as: UTF8.self)
        guard let last = text.split(whereSeparator: \.isNewline).last else { return nil }
        return String(last.prefix(320)).components(separatedBy: .controlCharacters).joined()
    }

    private static func stop(_ process: Process) {
        guard process.isRunning else { return }
        let pid = process.processIdentifier
        guard pid > 1 else { return }
        // Signal a process group only if this child is itself the group leader.
        let target = getpgid(pid) == pid ? -pid : pid
        kill(target, SIGTERM)
        for _ in 0..<20 where process.isRunning { usleep(50_000) }
        if process.isRunning { kill(target, SIGKILL) }
    }
}
