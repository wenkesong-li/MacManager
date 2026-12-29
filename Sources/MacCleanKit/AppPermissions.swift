import Foundation

public enum PrivacyPermission: String, CaseIterable, Sendable, Identifiable {
    case camera
    case microphone
    case fullDiskAccess
    case screenRecording
    case automation

    public var id: String { rawValue }

    private var service: (identifier: String, panel: String) {
        switch self {
        case .camera: ("kTCCServiceCamera", "Privacy_Camera")
        case .microphone: ("kTCCServiceMicrophone", "Privacy_Microphone")
        case .fullDiskAccess: ("kTCCServiceSystemPolicyAllFiles", "Privacy_AllFiles")
        case .screenRecording: ("kTCCServiceScreenCapture", "Privacy_ScreenCapture")
        case .automation: ("kTCCServiceAppleEvents", "Privacy_Automation")
        }
    }

    public var tccServiceIDs: Set<String> { [service.identifier] }
    public var settingsFragment: String { service.panel }

    private static let byService = Dictionary(uniqueKeysWithValues: allCases.map { ($0.service.identifier, $0) })

    public static func matching(service: String) -> PrivacyPermission? { byService[service] }
}

public enum AppPermissionsSettings {
    public static let schemePrefix = "x-apple.systempreferences:com.apple.preference.security?"

    public static func url(for permission: PrivacyPermission) -> URL {
        URL(string: schemePrefix + permission.settingsFragment)!
    }
}

public struct TCCAccessRow: Equatable, Sendable {
    public var service: String
    public var client: String
    public var clientType: Int
    public var authValue: Int
    public var indirectObjectIdentifier: String?

    public init(
        service: String,
        client: String,
        clientType: Int,
        authValue: Int,
        indirectObjectIdentifier: String?
    ) {
        self.service = service
        self.client = client
        self.clientType = clientType
        self.authValue = authValue
        self.indirectObjectIdentifier = indirectObjectIdentifier
    }
}

public struct AppPermissionGrant: Equatable, Hashable, Sendable, Identifiable {
    public var id: String {
        "\(permission.rawValue)|\(clientIsPath ? "path" : "bundle")|\(client)|\(indirectObjectIdentifier ?? "")"
    }

    public let permission: PrivacyPermission
    public let client: String
    public let clientIsPath: Bool
    public let isLimited: Bool
    public let indirectObjectIdentifier: String?

    public init(
        permission: PrivacyPermission,
        client: String,
        clientIsPath: Bool,
        isLimited: Bool,
        indirectObjectIdentifier: String?
    ) {
        self.permission = permission
        self.client = client
        self.clientIsPath = clientIsPath
        self.isLimited = isLimited
        self.indirectObjectIdentifier = indirectObjectIdentifier
    }
}

public enum TCCAccessParser {
    private struct GrantKey: Hashable {
        let permission: PrivacyPermission
        let isPath: Bool
        let client: String
        let target: String?
    }

    public static func grants(from rows: [TCCAccessRow]) -> [AppPermissionGrant] {
        var seen = Set<GrantKey>()
        return rows.compactMap { row in
            guard [2, 3].contains(row.authValue),
                  let permission = PrivacyPermission.matching(service: row.service) else { return nil }
            let client = row.client.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !client.isEmpty else { return nil }
            let target = permission == .automation ? destination(row.indirectObjectIdentifier) : nil
            let key = GrantKey(permission: permission, isPath: row.clientType == 1, client: client, target: target)
            guard seen.insert(key).inserted else { return nil }
            return AppPermissionGrant(permission: permission, client: client, clientIsPath: key.isPath,
                                      isLimited: row.authValue == 3, indirectObjectIdentifier: target)
        }
    }

    private static func destination(_ value: String?) -> String? {
        let target = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return ["", "UNUSED", "NONE"].contains(target) ? nil : target
    }
}

public struct AppPermissionApp: Equatable, Hashable, Sendable, Identifiable {
    public var id: String { "\(clientIsPath ? "path" : "bundle")|\(client)" }

    public let client: String
    public let clientIsPath: Bool
    public let grants: [AppPermissionGrant]

    public init(client: String, clientIsPath: Bool, grants: [AppPermissionGrant]) {
        self.client = client
        self.clientIsPath = clientIsPath
        self.grants = grants
    }

    public var permissions: [PrivacyPermission] {
        let represented = Set(grants.map(\.permission))
        return PrivacyPermission.allCases.filter(represented.contains)
    }
}

public enum AppPermissionOverview {
    private struct Client: Hashable {
        let name: String
        let isPath: Bool
    }

    public static func apps(from grants: [AppPermissionGrant]) -> [AppPermissionApp] {
        let byClient = Dictionary(grouping: grants) { Client(name: $0.client, isPath: $0.clientIsPath) }
        let apps = byClient.map { client, items in
            let byPermission = Dictionary(grouping: items, by: \.permission)
            let ordered = PrivacyPermission.allCases.flatMap { byPermission[$0] ?? [] }
            return AppPermissionApp(client: client.name, clientIsPath: client.isPath, grants: ordered)
        }
        return apps.sorted {
            let comparison = $0.client.localizedCaseInsensitiveCompare($1.client)
            return comparison == .orderedSame ? $0.id < $1.id : comparison == .orderedAscending
        }
    }
}
