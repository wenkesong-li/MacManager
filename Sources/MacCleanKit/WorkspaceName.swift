import Foundation

/// A display preference shared by the app and login widget. Never use this
/// for routing, the system computer name, filenames or signing identities.
package enum WorkspaceName {
    package static let key = "workspace.displayNickname"

    package static func normalized(_ value: String) -> String {
        value.components(separatedBy: .newlines)
            .joined(separator: " ")
            .replacingOccurrences(of: "\t", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    package static func title(_ value: String, fallback: String) -> String {
        let text = normalized(value)
        return text.isEmpty ? fallback : text
    }
}
