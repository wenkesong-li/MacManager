import Foundation

/// How long an app must sit unused before it appears in the Unused Apps list.
public enum UnusedAppHorizon: String, CaseIterable, Sendable, Identifiable {
    case threeMonths = "3"
    case sixMonths = "6"
    case twelveMonths = "12"

    public var id: String { rawValue }

    public var months: Int {
        switch self {
        case .threeMonths: 3
        case .sixMonths: 6
        case .twelveMonths: 12
        }
    }

    public func cutoff(from now: Date, calendar: Calendar = .current) -> Date {
        calendar.date(byAdding: .month, value: -months, to: now) ?? now
    }

    public var label: String {
        switch self {
        case .threeMonths:
            L10n.tr("3 个月", "3 months", "3 месяца")
        case .sixMonths:
            L10n.tr("6 个月", "6 months", "6 месяцев")
        case .twelveMonths:
            L10n.tr("12 个月", "12 months", "12 месяцев")
        }
    }
}

/// One installed app considered for the Unused Apps module.
public struct UnusedAppRecord: Equatable, Hashable, Sendable, Identifiable {
    public var id: String { path }

    public let name: String
    public let bundleIdentifier: String
    public let path: String
    public let appBytes: UInt64
    public let supportBytes: UInt64
    public let lastUsed: Date?
    public let isApple: Bool
    public let runsInBackground: Bool
    /// Running right now (including menu-bar apps): never "unused".
    public let isRunning: Bool

    public var totalBytes: UInt64 {
        let sum = appBytes.addingReportingOverflow(supportBytes)
        return sum.overflow ? .max : sum.partialValue
    }

    public init(
        name: String,
        bundleIdentifier: String,
        path: String,
        appBytes: UInt64,
        supportBytes: UInt64,
        lastUsed: Date?,
        isApple: Bool,
        runsInBackground: Bool,
        isRunning: Bool = false
    ) {
        self.name = name
        self.bundleIdentifier = bundleIdentifier
        self.path = path
        self.appBytes = appBytes
        self.supportBytes = supportBytes
        self.lastUsed = lastUsed
        self.isApple = isApple
        self.runsInBackground = runsInBackground
        self.isRunning = isRunning
    }
}

public enum UnusedApps {
    public static func unused(
        from apps: [UnusedAppRecord],
        horizon: UnusedAppHorizon,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [UnusedAppRecord] {
        let threshold = horizon.cutoff(from: now, calendar: calendar)
        var candidates: [UnusedAppRecord] = []
        for app in apps {
            guard !app.isRunning, thirdParty(app), let last = app.lastUsed, last <= threshold else { continue }
            candidates.append(app)
        }
        candidates.sort {
            if $0.totalBytes != $1.totalBytes { return $0.totalBytes > $1.totalBytes }
            let comparison = $0.name.localizedCaseInsensitiveCompare($1.name)
            return comparison == .orderedSame ? $0.path < $1.path : comparison == .orderedAscending
        }
        return candidates
    }

    private static func thirdParty(_ app: UnusedAppRecord) -> Bool {
        !app.isApple && !app.bundleIdentifier.lowercased().hasPrefix("com.apple.")
            && !app.path.hasPrefix("/System/")
    }

    public static func usageDataUnavailable(in apps: [UnusedAppRecord]) -> Bool {
        var total = 0, known = 0
        for app in apps where thirdParty(app) {
            total += 1
            if app.lastUsed != nil { known += 1 }
        }
        // At least four of every five apps lack Spotlight usage metadata.
        return total > 0 && known <= total / 5
    }
}

public enum AppRuntimeRole {
    public static func runsInBackground(infoPlist: [String: Any]) -> Bool {
        ["LSUIElement", "LSBackgroundOnly"].contains { key in
            if let number = infoPlist[key] as? NSNumber { return number.boolValue }
            guard let flag = infoPlist[key] as? String else { return false }
            return ["yes", "true", "1"].contains(flag.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
        }
    }
}
