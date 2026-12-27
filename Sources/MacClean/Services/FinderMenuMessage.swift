import Foundation

/// Shared by the sandboxed Finder extension and its containing app. No file
/// paths or executable commands are accepted from the public URL scheme.
enum FinderMenuMessage {
    struct Action: Codable {
        let id: String
        let title: String
        let icon: String
        let folderOnly: Bool
    }

    struct Request: Codable {
        let action: String
        let paths: [String]
        let created: Date
    }

    static let directory: URL = {
        // FileManager's home in the extension is its private sandbox container.
        let home = getpwuid(getuid()).map { String(cString: $0.pointee.pw_dir) } ?? NSHomeDirectory()
        return URL(fileURLWithPath: home, isDirectory: true)
            .appendingPathComponent("Library/Application Support/Mac Manager/Finder Menu", isDirectory: true)
    }()
    static let configuration = directory.appendingPathComponent("actions.json")
    static func request(_ id: UUID) -> URL {
        directory.appendingPathComponent(id.uuidString).appendingPathExtension("json")
    }
    static let sizeLimit = 4 * 1024 * 1024
}
