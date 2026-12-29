import Foundation

/// Only the fixed publisher feeds below are queried. No candidate paths,
/// installed versions, identifiers, authentication or cookies leave the Mac.
enum VersionHTTP {
    private static let publishers: Set<String> = [
        "api.adoptium.net", "www.oracle.com", "jdk.java.net", "downloads.mysql.com", "dev.mysql.com",
        "download.redis.io", "www.php.net", "www.ruby-lang.org", "www.postgresql.org",
        "nodejs.org", "go.dev", "www.python.org", "services.gradle.org", "gradle.org",
        "maven.apache.org", "archive.apache.org", "mise-versions.jdx.dev", "mise-java.jdx.dev"
    ]

    private final class RedirectGuard: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                        completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            let original = task.originalRequest?.url
            let target = request.url
            completionHandler(target?.scheme == "https" && target?.host == original?.host &&
                target?.port == nil && target?.user == nil && target?.password == nil ? request : nil)
        }
    }

    static func text(_ address: String) async throws -> String {
        String(decoding: try await get(address), as: UTF8.self)
    }

    static func get(_ address: String) async throws -> Data {
        guard let url = URL(string: address), url.scheme == "https", let host = url.host,
              publishers.contains(host), url.port == nil, url.user == nil, url.password == nil else {
            throw URLError(.badURL)
        }
        try Task.checkCancellation()
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForResource = 15
        config.timeoutIntervalForRequest = 10
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        let session = URLSession(configuration: config, delegate: RedirectGuard(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.setValue("MacManager/2.1 (macOS; release catalog)", forHTTPHeaderField: "User-Agent")
        let (stream, response) = try await session.bytes(for: request)
        defer { stream.task.cancel() }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        let maximum = 12 * 1024 * 1024
        guard response.expectedContentLength <= maximum else { throw URLError(.dataLengthExceedsMaximum) }
        var data = Data(capacity: max(4096, Int(response.expectedContentLength)))
        for try await byte in stream {
            if data.count % 65536 == 0 { try Task.checkCancellation() }
            guard data.count < maximum else { throw URLError(.dataLengthExceedsMaximum) }
            data.append(byte)
        }
        return data
    }
}
