import Darwin
import Foundation
import MacCleanKit

/// Fixed local probes only. Configuration values are never persisted, logged or
/// forwarded as command-line options. MinIO reads its credentials from its file.
struct LocalServiceEndpoint: Sendable {
    let api: Int
    let console: Int
    let minio: Bool

    var consoleURL: URL? { Self.localURL(port: console, path: "/") }

    private static func localURL(port: Int, path: String) -> URL? {
        var components = URLComponents()
        components.scheme = "http"
        components.host = "127.0.0.1"
        components.port = port
        components.path = path
        return components.url
    }

    init?(configuration: String, minio: Bool) {
        let fd = open(configuration, O_RDONLY | O_NOFOLLOW_ANY | O_CLOEXEC | O_NONBLOCK)
        guard fd >= 0 else { return nil }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var s = stat()
        guard fstat(fd, &s) == 0, s.st_mode & S_IFMT == S_IFREG, s.st_uid == getuid(),
              s.st_nlink == 1, s.st_mode & 0o077 == 0, (1...524288).contains(s.st_size),
              let data = try? handle.read(upToCount: Int(s.st_size)), data.count == s.st_size,
              let text = String(data: data, encoding: .utf8), !text.utf8.contains(0) else { return nil }
        var values: [String: String] = [:]
        let minioKeys: Set<String> = ["MINIO_ROOT_USER", "MINIO_ROOT_PASSWORD", "MINIO_ADDRESS",
                                      "MINIO_CONSOLE_ADDRESS", "MINIO_BROWSER_REDIRECT_URL"]
        let nacosKeys: Set<String> = ["nacos.server.main.port", "server.port", "nacos.console.port"]
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            guard let sep = line.firstIndex(of: "=") else {
                if minio { return nil }
                continue
            }
            let key = line[..<sep].trimmingCharacters(in: .whitespaces)
            if minio {
                guard minioKeys.contains(key), line.hasPrefix(key + "=") else { return nil }
            } else if !nacosKeys.contains(key) { continue }
            guard values[key] == nil else { return nil }
            var value = line[line.index(after: sep)...].trimmingCharacters(in: .whitespaces)
            if value.count >= 2, let first = value.first, first == "\"" || first == "'", value.last == first {
                value.removeFirst()
                value.removeLast()
            }
            values[key] = value
        }
        func port(_ raw: String?, fallback: Int, address: Bool) -> Int? {
            guard let raw else { return fallback }
            if address && !raw.hasPrefix("127.0.0.1:") { return nil }
            let number = address ? String(raw.dropFirst("127.0.0.1:".count)) : raw
            guard let port = Int(number), (1024...65535).contains(port) else { return nil }
            return port
        }
        self.minio = minio
        if minio {
            guard let user = values["MINIO_ROOT_USER"], user.utf8.count >= 3,
                  let password = values["MINIO_ROOT_PASSWORD"], password.utf8.count >= 8,
                  let api = port(values["MINIO_ADDRESS"], fallback: 9100, address: true),
                  let console = port(values["MINIO_CONSOLE_ADDRESS"], fallback: 9001, address: true),
                  api != console else { return nil }
            if let redirect = values["MINIO_BROWSER_REDIRECT_URL"],
               !["", "/"].contains(where: { Self.localURL(port: console, path: $0)?.absoluteString == redirect }) { return nil }
            self.api = api
            self.console = console
        } else {
            guard let api = port(values["nacos.server.main.port"] ?? values["server.port"], fallback: 8848, address: false),
                  let console = port(values["nacos.console.port"], fallback: 8080, address: false),
                  api + 1001 <= 65535, ![api, api + 1000, api + 1001].contains(console) else { return nil }
            self.api = api
            self.console = console
        }
    }

    private var ports: [Int] {
        minio ? [api, console] : [api, console, api + 1000, api + 1001]
    }

    /// lsof only lists listeners on the selected ports. For readiness we also
    /// require that the *child we launched* owns the API and the console.
    private static func listeners(ports: [Int], pid: pid_t?) async -> BoundedProcess.Outcome {
        var args = ["-nP", "-iTCP:" + ports.map(String.init).joined(separator: ","), "-sTCP:LISTEN", "-Fn"]
        if let pid { args += ["-a", "-p", String(pid)] }
        return await BoundedProcess.run("/usr/sbin/lsof", args, timeout: .seconds(2))
    }

    func portsFree() async -> Bool { await Self.portsFree(ports) }

    static func portsFree(_ ports: [Int]) async -> Bool {
        guard !ports.isEmpty, ports.allSatisfy({ (1...65535).contains($0) }),
              case let .exited(status, output, error) = await listeners(ports: ports, pid: nil) else { return false }
        return status == 1 && output.isEmpty && error.isEmpty
    }

    func ready(pid: pid_t) async -> Bool {
        guard case let .exited(0, output, _) = await Self.listeners(ports: ports, pid: pid) else { return false }
        let rows = String(decoding: output, as: UTF8.self).split(separator: "\n")
        guard rows.contains("p\(pid)"), rows.contains("n127.0.0.1:\(api)"),
              rows.contains("n127.0.0.1:\(console)") else { return false }
        guard let url = Self.localURL(port: minio ? api : console,
            path: minio ? "/minio/health/ready" : "/v3/console/server/state") else { return false }
        let settings = URLSessionConfiguration.ephemeral
        settings.connectionProxyDictionary = [:]
        settings.urlCache = nil
        settings.httpCookieStorage = nil
        settings.urlCredentialStorage = nil
        settings.timeoutIntervalForResource = 1.5
        let session = URLSession(configuration: settings, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        do {
            let (stream, response) = try await session.bytes(from: url)
            defer { stream.task.cancel() }
            return (response as? HTTPURLResponse)?.statusCode == 200
        } catch { return false }
    }

    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest,
                        completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }
}
