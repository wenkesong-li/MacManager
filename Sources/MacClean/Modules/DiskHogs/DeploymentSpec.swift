import Foundation
import MacCleanKit

enum DeploymentMethod: String, CaseIterable, Identifiable, Sendable {
    case brew, docker
    var id: Self { self }
}

extension ToolchainTool {
    var defaultFormula: String {
        switch self {
        case .java: "openjdk"
        case .postgres: "postgresql"
        default: rawValue
        }
    }

    /// Validate a single Homebrew core formula token. The catalog determines
    /// availability; an arbitrary tap, URL, path or additional option is invalid.
    func matches(formula: String) -> Bool {
        guard formula.utf8.count <= 64 else { return false }
        let base = defaultFormula
        if formula == base { return true }
        guard formula.hasPrefix(base + "@") else { return false }
        let suffix = formula.dropFirst(base.count + 1)
        return !suffix.isEmpty && suffix.split(separator: ".", omittingEmptySubsequences: false).allSatisfy {
            !$0.isEmpty && $0.utf8.allSatisfy { (48...57).contains($0) }
        }
    }

    // Docker Official Images. The tag list is also the allowlist used at
    // submission time, independent of the choices shown by the picker.
    var images: [String] {
        switch self {
        case .mysql: ["mysql:8.4", "mysql:9.7"]
        case .postgres: ["postgres:18", "postgres:17", "postgres:16"]
        case .redis: ["redis:8.4", "redis:8.2", "redis:7.4"]
        default: []
        }
    }

    var containerPort: Int {
        switch self {
        case .mysql: 3306
        case .postgres: 5432
        case .redis: 6379
        default: 0
        }
    }

    fileprivate var passwordKey: String? {
        switch self {
        case .mysql: "MYSQL_ROOT_PASSWORD"
        case .postgres: "POSTGRES_PASSWORD"
        default: nil
        }
    }

    var requiresPassword: Bool { passwordKey != nil }

    fileprivate func mountPoint(for image: String) -> String? {
        guard images.contains(image) else { return nil }
        switch self {
        case .mysql: return "/var/lib/mysql"
        case .redis: return "/data"
        case .postgres:
            // Official Postgres 18+ puts each major version under the parent
            // volume. Up to 17 the volume must cover PGDATA itself.
            guard let major = Int(image.dropFirst("postgres:".count)) else { return nil }
            return major >= 18 ? "/var/lib/postgresql" : "/var/lib/postgresql/data"
        default: return nil
        }
    }
}

/// Pure configuration. The caller supplies a trusted executable and passes
/// arguments directly to Process. The password is never a command argument.
struct DeploymentSpec: Sendable {
    var tool: ToolchainTool
    var method: DeploymentMethod
    var formula: String
    var image: String {
        didSet {
            guard image != oldValue, tool.images.contains(image) else { return }
            // Preserve names the user entered while isolating default volumes
            // across database versions, which may use incompatible formats.
            let old = Self.resourceName(oldValue)
            let new = Self.resourceName(image)
            if name == old { name = new }
            if volume == old + "-data" { volume = new + "-data" }
        }
    }
    var name: String
    var port: String
    var volume: String
    var restart = false
    var password = ""

    init(tool: ToolchainTool = .java, method: DeploymentMethod = .brew) {
        self.tool = tool
        self.method = method
        self.formula = tool.defaultFormula
        let tag = tool.images.first
        self.image = tag ?? ""
        let identifier = Self.resourceName(tag ?? tool.rawValue)
        self.name = identifier
        self.volume = identifier + "-data"
        self.port = tool.containerPort > 0 ? String(tool.containerPort) : ""
    }

    private static func resourceName(_ tag: String) -> String {
        "mm-" + tag.replacingOccurrences(of: ":", with: "-").replacingOccurrences(of: ".", with: "-")
    }

    private static func validName(_ text: String) -> Bool {
        guard text.hasPrefix("mm-"), (4...63).contains(text.utf8.count) else { return false }
        func alphanumeric(_ byte: UInt8) -> Bool {
            (48...57).contains(byte) || (65...90).contains(byte) || (97...122).contains(byte)
        }
        let suffix = text.utf8.dropFirst(3)
        guard let first = suffix.first, alphanumeric(first) else { return false }
        return suffix.allSatisfy { alphanumeric($0) || $0 == 45 || $0 == 46 || $0 == 95 }
    }

    var issue: String? {
        if method == .brew {
            guard tool.matches(formula: formula) else {
                return L10n.format("请选择 \(tool.defaultFormula) 或对应的数字版本。",
                               "Select \(tool.defaultFormula) or its numbered version.")
            }
            return nil
        }
        guard tool.mountPoint(for: image) != nil else {
            return L10n.tr("请选择此工具支持的官方镜像。", "Choose a supported official image for this tool.")
        }
        guard Self.validName(name), Self.validName(volume) else {
            return L10n.tr("容器名和卷名须以 mm- 开头，后接 1–60 个字符，以英文字母或数字开头，允许 . _ -。",
                           "Names must start with mm- followed by 1–60 ASCII letters, digits, dots, underscores or hyphens. Begin with a letter or digit.")
        }
        guard let number = UInt16(port), number > 0, String(number) == port else {
            return L10n.tr("请输入 1–65535 的十进制端口，不含前导零。",
                           "Enter a decimal port from 1 to 65535 without leading zeros.")
        }
        if tool.requiresPassword {
            guard !password.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  !password.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else {
                return L10n.tr("请输入非空的数据库密码，不含换行或控制字符。",
                               "Enter a nonblank database password without control characters or line breaks.")
            }
            // The official MySQL entrypoint interpolates this value into
            // both a quoted SQL literal and a quoted option-file value.
            if tool == .mysql && password.utf8.contains(where: { $0 == 39 || $0 == 34 || $0 == 92 }) {
                return L10n.tr("MySQL 初始化密码请勿使用单引号、双引号或反斜杠。",
                               "Avoid quotes and backslashes in the initial MySQL password.")
            }
        }
        return nil
    }

    var arguments: [String] {
        guard issue == nil else { return [] }
        if method == .brew { return ["install", formula] }
        guard let mount = tool.mountPoint(for: image) else { return [] }
        var result = ["run", "--detach", "--name", name,
                      "--publish", "127.0.0.1:\(port):\(tool.containerPort)",
                      "--volume", "\(volume):\(mount)"]
        if restart { result += ["--restart", "unless-stopped"] }
        if let key = tool.passwordKey { result += ["--env", key] }
        result.append(image)
        if tool == .redis { result += ["redis-server", "--appendonly", "yes"] }
        return result
    }

    var environment: [String: String] {
        guard method == .docker, issue == nil, let key = tool.passwordKey else { return [:] }
        return [key: password]
    }
}
