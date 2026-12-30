import Foundation

/// Shared by the sandboxed Finder extension and its containing app. No file
/// paths or executable commands are accepted from the public URL scheme.
enum FinderMenuMessage {
    struct Action: Codable {
        let id: String
        let title: String
        let icon: String
        let folderOnly: Bool
        // Keep the raw name separate from the host's localized title. Older
        // installations only wrote title and remain readable after updates.
        var displayName: String? = nil
    }

    // The Finder extension and generated Services must both keep action IDs
    // stable. Only the label and placement of the user-selected name vary.
    static func title(for key: String, name: String? = nil, in language: Bundle) -> String? {
        let label = language.localizedString(forKey: key, value: nil, table: "FinderActions")
        guard label != key else { return nil }
        if key == "template" || key == "open" {
            // An old configuration may lack the raw name. Its stored title
            // remains the only lossless way to show a custom action.
            guard let name else { return nil }
            return label.replacingOccurrences(of: "{name}", with: "\u{2068}\(name)\u{2069}")
        }
        return label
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
    static let language = directory.appendingPathComponent("language.txt")
    static let configuration = directory.appendingPathComponent("actions.json")
    static func request(_ id: UUID) -> URL {
        directory.appendingPathComponent(id.uuidString).appendingPathExtension("json")
    }
    static let sizeLimit = 4 * 1024 * 1024
}
