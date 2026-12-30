import Darwin
import Foundation
import MacCleanKit

/// A self-service change for the authenticated administrator only. The
/// production endpoint comes from the live child, never from a text field.
@MainActor
enum NacosAccount {
    private struct Console: Equatable {
        let base: URL
        let port: Int
        let pid: pid_t
    }

    private enum Failure: LocalizedError {
        case unavailable, changed, unsupported, busy, input, denied
        case administrator, rejected, connection, uncertain, cancelled

        var errorDescription: String? {
            switch self {
            case .unavailable:
                L10n.tr("仅支持 Mac Manager 已托管且就绪的本机 Nacos 3.3.1。其他实例请在原控制台管理。",
                        "Only a ready, local Nacos 3.3.1 instance managed by Mac Manager is supported. Manage other instances in their own console.")
            case .changed:
                L10n.tr("控制台端口或托管进程已变化，请刷新后重试。",
                        "The console port or managed process changed. Refresh and try again.")
            case .unsupported:
                L10n.tr("仅支持已开启 Nacos 内置认证的单机实例。请在控制台或原身份服务中管理账户。",
                        "Only standalone servers with built-in Nacos authentication enabled are supported. Manage accounts in the console or through the original identity provider.")
            case .busy:
                L10n.tr("正在执行其他操作，请稍后重试。",
                        "Another operation is in progress. Try again later.")
            case .input:
                L10n.tr("请输入管理员用户名和当前密码。新密码须与原密码不同，长度为 8–72 个 UTF-8 字节，不能包含控制字符或首尾空格。",
                        "Enter the administrator username and current password. The new password must differ from the current one and contain 8–72 UTF-8 bytes, with no control characters or leading or trailing spaces.")
            case .denied:
                L10n.tr("身份验证失败，请检查当前管理员账号和密码，或在 Nacos 控制台登录。",
                        "Authentication failed. Check the current administrator credentials or sign in to the Nacos console.")
            case .administrator:
                L10n.tr("请使用拥有全局管理权限的当前账户，仅可修改该账户自身的密码。",
                        "Use the current account with global administrator privileges. You can change only this account’s password.")
            case .rejected:
                L10n.tr("Nacos 未接受修改。请核对管理员权限和新密码，或前往控制台处理。",
                        "Nacos rejected the change. Check your administrator privileges and new password or make the change in the console.")
            case .connection:
                L10n.tr("无法安全连接到本机 Nacos 控制台，请检查服务状态。",
                        "Could not connect securely to the local Nacos console. Check the service status.")
            case .uncertain:
                L10n.tr("未能确认改密结果。请先在 Nacos 控制台核实新密码是否生效，避免重复提交。",
                        "The password change could not be verified. Check the new password in the Nacos console before trying again.")
            case .cancelled:
                L10n.tr("操作已取消。",
                        "Operation cancelled.")
            }
        }
    }

    private static var changing = false

    static func available(_ item: DeveloperRuntime) -> Bool { console(item) != nil }

    private static func console(_ item: DeveloperRuntime) -> Console? {
        let services = LocalDeveloperServices.shared
        guard item.name == "Nacos", item.isService, item.version == "3.3.1",
              let pid = services.managedPID(for: item), pid > 1,
              let url = services.consoleURL(for: item), let port = url.port, (1024...65535).contains(port),
              url.absoluteString == "http://127.0.0.1:\(port)/" else { return nil }
        return Console(base: url, port: port, pid: pid)
    }

    /// Optional preflight for the sheet. No credentials are collected or sent.
    static func check(_ item: DeveloperRuntime) async throws {
        guard let target = console(item) else { throw Failure.unavailable }
        let session = makeSession()
        defer { session.invalidateAndCancel() }
        try await validate(item, target, session)
    }

    static func change(_ item: DeveloperRuntime, username: String, currentPassword: String,
                       newPassword: String) async throws {
        guard let target = console(item) else { throw Failure.unavailable }
        guard (1...128).contains(username.utf8.count), (1...1024).contains(currentPassword.utf8.count),
              (8...72).contains(newPassword.utf8.count), currentPassword != newPassword,
              username == username.trimmingCharacters(in: .whitespaces),
              newPassword == newPassword.trimmingCharacters(in: .whitespaces),
              [username, currentPassword, newPassword].allSatisfy({ $0.rangeOfCharacter(from: .controlCharacters) == nil })
        else { throw Failure.input }

        let activity = AppOperationActivity.shared
        guard !changing, !activity.isBusy, !activity.isPreparingUpdate else { throw Failure.busy }
        changing = true
        defer { changing = false }
        guard let ticket = try? await activity.begin() else { throw Failure.cancelled }
        defer { activity.end(ticket) }

        let session = makeSession()
        defer { session.invalidateAndCancel() }
        try await validate(item, target, session)
        let data = try await send(.login, item, target, session,
                                  form: [("username", username), ("password", currentPassword)])
        guard let result = try? JSONDecoder().decode(Login.self, from: data),
              result.username.utf8.elementsEqual(username.utf8),
              (1...8192).contains(result.accessToken.utf8.count),
              result.accessToken.utf8.allSatisfy({ byte in
                  (48...57).contains(byte) || (65...90).contains(byte) || (97...122).contains(byte)
                  || byte == 45 || byte == 46 || byte == 95
              }) else { throw Failure.denied }
        guard result.globalAdmin else { throw Failure.administrator }

        let response = try await send(.update, item, target, session,
                                      form: [("username", username), ("newPassword", newPassword)],
                                      token: result.accessToken)
        guard let reply = try? JSONDecoder().decode(Update.self, from: response) else { throw Failure.uncertain }
        guard reply.code == 0 else { throw Failure.rejected }
        guard reply.data == "update user ok!" else { throw Failure.uncertain }
    }

    private struct Login: Decodable {
        let username: String
        let globalAdmin: Bool
        let accessToken: String
    }

    private struct Update: Decodable {
        let code: Int
        let data: String?
    }

    private static func validate(_ item: DeveloperRuntime, _ target: Console, _ session: URLSession) async throws {
        let data = try await send(.state, item, target, session)
        guard let fields = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              fields["version"] as? String == "3.3.1",
              fields["startup_mode"] as? String == "standalone",
              fields["auth_system_type"] as? String == "nacos",
              fields["auth_enabled"] as? String == "true" || fields["auth_enabled"] as? Bool == true
        else { throw Failure.unsupported }
    }

    private enum Endpoint: String {
        case state = "v3/console/server/state"
        case login = "v3/auth/user/login"
        case update = "v3/auth/user"

        var method: String {
            switch self {
            case .state: "GET"
            case .login: "POST"
            case .update: "PUT"
            }
        }
    }

    /// Recheck the listener at each step. A stopped instance or a replaced
    /// listener must not inherit the current administrator's credentials.
    private static func verifyOwner(_ item: DeveloperRuntime, _ target: Console) async throws {
        let args = ["-nP", "-a", "-p", String(target.pid), "-iTCP:\(target.port)", "-sTCP:LISTEN", "-Fn"]
        let result = await BoundedProcess.run("/usr/sbin/lsof", args, timeout: .seconds(2))
        guard !Task.isCancelled else { throw Failure.cancelled }
        guard case let .exited(0, data, _) = result, console(item) == target else { throw Failure.changed }
        let lines = String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline)
        guard lines.contains("p\(target.pid)"), lines.contains("n127.0.0.1:\(target.port)") else {
            throw Failure.changed
        }
    }

    private static func send(_ endpoint: Endpoint, _ item: DeveloperRuntime, _ target: Console, _ session: URLSession,
                             form: [(String, String)] = [], token: String? = nil) async throws -> Data {
        try await verifyOwner(item, target)
        let url = target.base.appending(path: endpoint.rawValue)
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.httpMethod = endpoint.method
        request.httpShouldHandleCookies = false
        request.setValue("no-store", forHTTPHeaderField: "Cache-Control")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token { request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        if !form.isEmpty {
            request.setValue("application/x-www-form-urlencoded; charset=UTF-8", forHTTPHeaderField: "Content-Type")
            let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
            let fields = try form.map { key, value in
                guard let encoded = value.addingPercentEncoding(withAllowedCharacters: allowed) else { throw Failure.input }
                return key + "=" + encoded
            }
            request.httpBody = Data(fields.joined(separator: "&").utf8)
        }

        let incomplete: Failure = endpoint == .update ? .uncertain : .connection
        do {
            let (stream, response) = try await session.bytes(for: request)
            defer { stream.task.cancel() }
            guard let http = response as? HTTPURLResponse, http.url == url else { throw incomplete }
            if http.statusCode == 401 || http.statusCode == 403 {
                switch endpoint {
                case .state: throw Failure.unsupported
                case .login: throw Failure.denied
                case .update: throw Failure.rejected
                }
            }
            guard http.statusCode == 200, http.mimeType == "application/json",
                  http.expectedContentLength <= 65_536 else { throw incomplete }
            var data = Data()
            for try await byte in stream {
                guard data.count < 65_536 else { throw incomplete }
                data.append(byte)
            }
            return data
        } catch let failure as Failure { throw failure }
        catch {
            // Never surface request, response, or transport diagnostics.
            if endpoint != .update && Task.isCancelled { throw Failure.cancelled }
            throw incomplete
        }
    }

    private static func makeSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.connectionProxyDictionary = [:]
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.timeoutIntervalForRequest = 5
        config.timeoutIntervalForResource = 8
        return URLSession(configuration: config, delegate: LocalOnly(), delegateQueue: nil)
    }

    private final class LocalOnly: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                        completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            completionHandler(nil)
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
                        completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
            completionHandler(.cancelAuthenticationChallenge, nil)
        }
    }
}
