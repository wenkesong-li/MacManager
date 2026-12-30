import Darwin
import Foundation
import MacCleanKit

/// Only port numbers and a revision leave the configuration reader. In
/// particular, a sheet never captures the contents of the MinIO env file.
struct LocalServicePorts: Sendable {
    let port: Int
    let console: Int?
    let revision: Data

    struct Problem: LocalizedError {
        let errorDescription: String?
        init(_ text: String) { errorDescription = text }
        static var unsupported: Self {
            Self(L10n.tr("无法确定唯一的端口配置，请检查配置文件格式、重复项和引用文件。",
                 "Cannot identify a single port configuration. Check for unsupported syntax, duplicates or includes."))
        }
        static var changed: Self {
            Self(L10n.tr("服务、配置或权限已变化，请刷新后重新打开。", "The service, configuration or permissions changed. Refresh and reopen."))
        }
        static var running: Self {
            Self(L10n.tr("请先停止服务，确认没有其他实例运行后再修改。", "Stop the service and check for other instances before editing."))
        }
        static var busy: Self {
            Self(L10n.tr("正在处理其他操作，请稍后重试。", "Another operation is in progress. Try again shortly."))
        }
    }

    enum Format: String, Sendable {
        case redis = "Redis", mysql = "MySQL", nacos = "Nacos", minio = "MinIO"
    }

    /// Keep untouched lines byte-for-byte, including credentials, comments
    /// and quote style. A second definition is ambiguous even if it agrees.
    struct Document {
        private struct Field {
            let index: Int
            let range: NSRange
            let value: Int
        }
        private let format: Format
        private let newline: String
        private let lines: [String]
        private var fields: [String: Field] = [:]
        private var mysqlSection: Int?
        private var main: String
        private let admin: String?

        init(_ text: String, format: Format) throws {
            self.format = format
            newline = text.contains("\r\n") ? "\r\n" : "\n"
            lines = (text as NSString).components(separatedBy: newline)
            guard !text.hasPrefix("\u{FEFF}"), !lines.contains(where: { $0.contains("\r") || $0.contains("\n") }) else {
                throw Problem.unsupported
            }
            switch format {
            case .redis, .mysql: main = "port"; admin = nil
            case .nacos: main = "nacos.server.main.port"; admin = "nacos.console.port"
            case .minio: main = "MINIO_ADDRESS"; admin = "MINIO_CONSOLE_ADDRESS"
            }

            var group = ""
            for (index, raw) in lines.enumerated() {
                let line = raw.trimmingCharacters(in: .whitespaces)
                if line.isEmpty || line.hasPrefix("#") { continue }
                let key = String(line.prefix { !$0.isWhitespace && $0 != "=" && $0 != ":" })
                switch format {
                case .redis:
                    let option = key.lowercased()
                    guard option != "include", option != "cluster-enabled" || line.lowercased().hasSuffix(" no"),
                          !line.hasPrefix("\""), !line.hasPrefix("'") else { throw Problem.unsupported }
                    if option == "port" { try record(index, main, #"^\s*port\s+([0-9]+)\s*$"#) }
                case .mysql:
                    if line.hasPrefix(";") { continue }
                    guard !line.hasPrefix("!") else { throw Problem.unsupported }
                    if line.hasPrefix("[") {
                        guard let end = line.firstIndex(of: "]") else { throw Problem.unsupported }
                        group = line[line.index(after: line.startIndex)..<end].lowercased()
                        if group == "mysqld" {
                            guard mysqlSection == nil else { throw Problem.unsupported }
                            mysqlSection = index
                        }
                    } else if group == "mysqld" || group == "server" || group.hasPrefix("mysqld-") {
                        let option = key.lowercased().replacingOccurrences(of: "_", with: "-")
                        guard !["loose-port", "skip-networking"].contains(option) else { throw Problem.unsupported }
                        if option == "port" {
                            guard group == "mysqld" else { throw Problem.unsupported }
                            try record(index, main, #"^\s*port\s*=\s*([0-9]+)\s*(?:#.*)?$"#)
                        }
                        if option == "mysqlx-port" {
                            try record(index, option, #"^\s*mysqlx[-_]port\s*=\s*([0-9]+)\s*(?:#.*)?$"#)
                        }
                    }
                case .nacos:
                    guard !line.hasSuffix("\\") else { throw Problem.unsupported }
                    if [main, admin, "server.port"].contains(key) {
                        try record(index, key, #"^\s*[^\s=:]+\s*=\s*(["']?)([0-9]+)\1\s*$"#, capture: 2)
                    }
                case .minio:
                    if key == main || key == admin {
                        try record(index, key, #"^\s*[^\s=]+=(["']?)127\.0\.0\.1:([0-9]+)\1\s*$"#, capture: 2)
                    } else if key == "MINIO_BROWSER_REDIRECT_URL" {
                        try record(index, key, #"^\s*[^\s=]+=(["']?)http://127\.0\.0\.1:([0-9]+)/?\1\s*$"#, capture: 2)
                    }
                }
            }
            if format == .mysql && mysqlSection == nil { throw Problem.unsupported }
            if format == .nacos, let alias = fields["server.port"] {
                if let primary = fields[main], primary.value != alias.value { throw Problem.unsupported }
                if fields[main] == nil { main = "server.port" }
            }
        }

        private mutating func record(_ index: Int, _ key: String, _ pattern: String, capture: Int = 1) throws {
            let line = lines[index] as NSString
            guard fields[key] == nil,
                  let match = try NSRegularExpression(pattern: pattern, options: .caseInsensitive)
                    .firstMatch(in: lines[index], range: NSRange(location: 0, length: line.length)),
                  let value = Int(line.substring(with: match.range(at: capture))), (1...65535).contains(value)
            else { throw Problem.unsupported }
            fields[key] = Field(index: index, range: match.range(at: capture), value: value)
        }

        func current(revision: Data) -> LocalServicePorts {
            let fallback: Int = switch format {
            case .mysql: 3306
            case .redis: 6379
            case .minio: 9100
            case .nacos: 8848
            }
            let console = admin.map { fields[$0]?.value ?? (format == .nacos ? 8080 : 9001) }
            return LocalServicePorts(port: fields[main]?.value ?? fallback, console: console, revision: revision)
        }

        func updating(port: Int, console: Int?) throws -> (text: String, ports: [Int]) {
            guard (1024...65535).contains(port), (admin == nil) == (console == nil),
                  (console.map { (1024...65535).contains($0) } ?? true) else {
                throw Problem(L10n.tr("端口范围为 1024 至 65535。", "Choose ports between 1024 and 65535."))
            }
            var ports = [port]
            if let console { ports.append(console) }
            if format == .nacos {
                guard port <= 64534 else {
                    throw Problem(L10n.tr("Nacos 主端口不能超过 64534。", "The Nacos main port cannot exceed 64534."))
                }
                ports += [port + 1000, port + 1001]
            }
            guard Set(ports).count == ports.count else {
                throw Problem(L10n.tr("端口不能与其他监听端口或 gRPC 端口重叠。", "Choose distinct service, console and gRPC ports."))
            }
            if format == .mysql && port == (fields["mysqlx-port"]?.value ?? 33060) {
                throw Problem(L10n.tr("该端口为 MySQL X 协议保留。", "This port is reserved for MySQL X Protocol."))
            }

            var updated = lines
            var additions = [String]()
            func set(_ key: String, _ value: Int) {
                if let field = fields[key] {
                    let line = lines[field.index] as NSString
                    updated[field.index] = line.replacingCharacters(in: field.range, with: String(value))
                } else if let mysqlSection {
                    updated.insert("port=\(value)", at: mysqlSection + 1)
                } else {
                    let separator = format == .redis ? " " : format == .minio ? "=127.0.0.1:" : "="
                    additions.append(key + separator + String(value))
                }
            }
            set(main, port)
            if format == .nacos && fields["server.port"] != nil { set("server.port", port) }
            if let admin, let console {
                set(admin, console)
                if fields["MINIO_BROWSER_REDIRECT_URL"] != nil { set("MINIO_BROWSER_REDIRECT_URL", console) }
            }
            updated.insert(contentsOf: additions, at: updated.last == "" ? updated.count - 1 : updated.count)
            return (updated.joined(separator: newline), ports)
        }
    }
}
