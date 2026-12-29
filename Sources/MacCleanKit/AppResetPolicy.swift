import Foundation

public enum AppResetPolicy {

    public enum Decision: Equatable, Sendable {
        case resetable
        case keepBundle
        case keepUserData
        case keepSystemIntegration
    }

    public static func isResetable(url: URL, appBundle: URL) -> Bool {
        decision(for: url, appBundle: appBundle) == .resetable
    }

    private static let transient = [
        MCConstants.userCaches, MCConstants.userPreferences, MCConstants.userSavedAppState,
        MCConstants.userLogs, MCConstants.userCookies, MCConstants.userHTTPStorages,
        MCConstants.userWebKit
    ].map(\.pathComponents)
    private static let persistent = [
        MCConstants.userAppSupport, MCConstants.userContainers,
        MCConstants.userGroupContainers, MCConstants.userAppScripts
    ].map(\.pathComponents)

    public static func decision(for url: URL, appBundle: URL) -> Decision {
        guard url.isFileURL && appBundle.isFileURL else { return .keepSystemIntegration }
        let components = url.pathComponents
        if components.starts(with: appBundle.pathComponents) { return .keepBundle }
        guard !components.contains(".."), !components.contains(".") else { return .keepSystemIntegration }
        if persistent.contains(where: { components.starts(with: $0) }) { return .keepUserData }
        // A cache directory itself is not an individual application's cache.
        let eligible = transient.contains { components.count > $0.count && components.starts(with: $0) }
        return eligible ? .resetable : .keepSystemIntegration
    }

    public static func resetableItems(
        from associatedFiles: [FileItem],
        selected: Set<URL>,
        appBundle: URL
    ) -> [FileItem] {
        var remaining = selected
        return associatedFiles.filter { candidate in
            !candidate.isSymlink && remaining.remove(candidate.url) != nil
                && isResetable(url: candidate.url, appBundle: appBundle)
        }
    }
}
