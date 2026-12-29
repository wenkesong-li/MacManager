import Darwin
import Foundation
import Security
import MacCleanKit

/// Only the current account of a managed local server can be changed. Run the
/// bundled mysqladmin with an anonymous input pipe and no controlling terminal.
/// Passwords never enter argv, the environment, a defaults file or captured output.
enum MySQLAccount {
    private enum Failure: LocalizedError {
        case unavailable, rejected, unknown, invalid
        var errorDescription: String? {
            switch self {
            case .unavailable:
                L10n.tr("无法确认本机 MySQL 套接字归属或 mysqladmin 签名，请检查托管状态。", "Could not verify the local MySQL socket or mysqladmin signature.")
            case .rejected:
                L10n.tr("MySQL 未确认修改。请检查当前账号、密码和密码策略。", "MySQL did not confirm the change. Check your account, password and password policy.")
            case .unknown:
                L10n.tr("MySQL 未及时响应，结果未知，请先验证新密码。", "MySQL timed out. Verify the new password before retrying.")
            case .invalid:
                L10n.tr("请输入当前账号和密码，新密码须为 8 至 46 字节，不能包含控制字符或首尾空格。", "Enter your account and current password. Use 8–46 bytes without controls or surrounding whitespace for the new password.")
            }
        }
    }

    @MainActor static func change(_ item: DeveloperRuntime, username: String, current: String, newPassword: String) async throws {
        let local = LocalDeveloperServices.shared
        guard item.name == "MySQL", local.supportsPorts(for: item), let pid = local.managedPID(for: item) else { throw Failure.unavailable }
        let token = try await AppOperationActivity.shared.begin()
        defer { AppOperationActivity.shared.end(token) }
        let path = item.root.path
        let socket = path + "/run/mysql.sock"
        let client = path + "/bin/mysqladmin"
        guard username.range(of: #"^[A-Za-z0-9_.-]{1,32}$"#, options: .regularExpression) != nil,
              (8...46).contains(newPassword.utf8.count), (1...79).contains(current.utf8.count),
              [current, newPassword].allSatisfy({ $0.rangeOfCharacter(from: .controlCharacters) == nil &&
                  $0 == $0.trimmingCharacters(in: .whitespacesAndNewlines) }), newPassword != current else { throw Failure.invalid }
        let trustedClient = await Task.detached(priority: .userInitiated) {
            verifiedClient(client: client, socket: socket)
        }.value
        guard trustedClient, case let .exited(0, bytes, _) = await BoundedProcess.run("/usr/sbin/lsof",
            ["-nP", "-a", "-p", String(pid), "-U", "-Fn"], timeout: .seconds(2)),
            String(decoding: bytes, as: UTF8.self).components(separatedBy: "\n").contains("n" + socket),
            local.managedPID(for: item) == pid else { throw Failure.unavailable }
        try await Task.detached(priority: .userInitiated) {
            try run(client: client, socket: socket, username: username, current: current, newPassword: newPassword)
        }.value
    }

    private static func verifiedClient(client: String, socket: String) -> Bool {
        func valid(_ path: String, type: mode_t) -> Bool {
            var s = stat()
            guard let resolved = realpath(path, nil) else { return false }
            defer { free(resolved) }
            return lstat(path, &s) == 0 && s.st_mode & S_IFMT == type && s.st_uid == getuid()
                && (type == S_IFSOCK || s.st_mode & 0o6022 == 0)
                && (type != S_IFREG || s.st_nlink == 1)
                && String(cString: resolved) == path
        }
        var info: CFDictionary?
        var code: SecStaticCode?
        let url = URL(fileURLWithPath: client)
        guard valid(client, type: S_IFREG), valid(url.deletingLastPathComponent().path, type: S_IFDIR),
              valid(socket, type: S_IFSOCK), valid(URL(fileURLWithPath: socket).deletingLastPathComponent().path, type: S_IFDIR),
              SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code,
              SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSCheckAllArchitectures), nil) == errSecSuccess,
              SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let fields = info as? [String: Any], let identifier = fields[kSecCodeInfoIdentifier as String] as? String,
              identifier == "mysqladmin" || identifier.hasPrefix("mysqladmin-")
        else { return false }
        return true
    }

    private static func run(client: String, socket: String, username: String, current: String, newPassword: String) throws {
        var input = [Int32](repeating: -1, count: 2)
        guard pipe(&input) == 0 else { throw Failure.unavailable }
        defer { close(input[0]); if input[1] >= 0 { close(input[1]) } }
        var data = Data((current + "\n" + newPassword + "\n" + newPassword + "\n").utf8)
        defer { data.resetBytes(in: 0..<data.count) }
        guard data.count <= 512, data.withUnsafeBytes({ write(input[1], $0.baseAddress, $0.count) }) == data.count else { throw Failure.unavailable }
        close(input[1])
        input[1] = -1
        var attrs: posix_spawnattr_t?
        var actions: posix_spawn_file_actions_t?
        guard posix_spawnattr_init(&attrs) == 0 else { throw Failure.unavailable }
        defer { posix_spawnattr_destroy(&attrs) }
        guard posix_spawn_file_actions_init(&actions) == 0 else { throw Failure.unavailable }
        defer { posix_spawn_file_actions_destroy(&actions) }
        guard posix_spawnattr_setflags(&attrs, Int16(POSIX_SPAWN_SETSID | POSIX_SPAWN_CLOEXEC_DEFAULT)) == 0,
              posix_spawn_file_actions_adddup2(&actions, input[0], STDIN_FILENO) == 0,
              posix_spawn_file_actions_addopen(&actions, STDOUT_FILENO, "/dev/null", O_WRONLY, 0) == 0,
              posix_spawn_file_actions_adddup2(&actions, STDOUT_FILENO, STDERR_FILENO) == 0 else { throw Failure.unavailable }
        let arguments = [client, "--no-defaults", "--no-login-paths", "--protocol=SOCKET", "--socket=" + socket,
                         "--user=" + username, "--connect-timeout=4", "--password", "password"]
        var args = arguments.map { strdup($0) } + [nil]
        var env = ["HOME=/var/empty", "LANG=C", "PATH=/usr/bin:/bin"].map { (value: String) in strdup(value) } + [nil]
        defer { (args + env).forEach { free($0) } }
        var child: pid_t = 0
        guard !args.dropLast().contains(nil), !env.dropLast().contains(nil),
              posix_spawn(&child, client, &actions, &attrs, &args, &env) == 0 else { throw Failure.unavailable }
        var status: Int32 = 0
        for _ in 0..<200 {
            let result = waitpid(child, &status, WNOHANG)
            if result == child {
                guard status == 0 else { throw Failure.rejected }
                return
            }
            if result < 0 && errno != EINTR { throw Failure.unknown }
            usleep(50_000)
        }
        kill(child, SIGKILL)
        while waitpid(child, &status, 0) == -1 && errno == EINTR {}
        throw Failure.unknown
    }
}
