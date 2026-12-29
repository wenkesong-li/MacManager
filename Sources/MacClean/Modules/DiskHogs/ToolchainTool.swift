import Foundation
import MacCleanKit

enum ToolchainTool: String, CaseIterable, Identifiable, Codable, Sendable {
    case java, mysql, node, python, go, maven, redis, php, ruby, gradle, postgres
    var id: String { rawValue }

    var title: String {
        switch self {
        case .java: "JDK"
        case .mysql: "MySQL"
        case .node: "Node.js"
        case .python: "Python"
        case .go: "Go"
        case .maven: "Maven"
        case .redis: "Redis"
        case .php: "PHP"
        case .ruby: "Ruby"
        case .gradle: "Gradle"
        case .postgres: "PostgreSQL"
        }
    }

    init?(runtimeName: String) {
        if runtimeName == "Java" { self = .java }
        else if let tool = Self.allCases.first(where: { $0.title == runtimeName }) { self = tool }
        else { return nil }
    }

    var command: String {
        switch self {
        case .python: "python3"
        case .maven: "mvn"
        case .redis: "redis-cli"
        case .postgres: "psql"
        default: rawValue
        }
    }

    var homeKey: String? {
        switch self {
        case .java: "JAVA_HOME"
        case .maven: "MAVEN_HOME"
        case .go: "GOROOT"
        case .gradle: "GRADLE_HOME"
        default: nil
        }
    }
}

struct ToolchainCandidate: Identifiable, Hashable, Sendable, Codable {
    let tool: ToolchainTool
    let version: String
    let home: URL
    let bin: URL
    let executable: URL
    let source: String

    var id: String { tool.rawValue + ":" + executable.standardizedFileURL.path }
}
