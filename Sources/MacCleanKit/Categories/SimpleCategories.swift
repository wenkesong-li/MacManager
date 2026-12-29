import Foundation

/// Keep common size-independent rules in one place. Building targets is
/// side-effect free and must not cache the user's language choices.
private enum CleanupRules {
    static let day: TimeInterval = 24 * 60 * 60
    static let diagnostic: Set<String> = ["crash", "diag", "log", "txt"]
    static let partial: Set<String> = ["crdownload", "download", "part", "partial"]

    static func downloads(_ extensions: Set<String>, olderThan age: TimeInterval? = nil) -> ScanTarget {
        ScanTarget(path: MCConstants.downloads, recursive: false,
                   fileExtensions: extensions, minAge: age)
    }

    // Developer caches require explicit review. Derive the exclusions from
    // the owning categories so newly registered paths stay opt-in.
    static let ownedCaches: [URL] = {
        let owners: [any JunkCategory] = [
            PackageManagerCachesCategory(), IDECachesCategory(), AIToolCachesCategory()
        ]
        let root = MCConstants.userCaches.path(percentEncoded: false)
        return owners.flatMap(\.targets).map(\.path).filter {
            PathExclusion.isInside($0.path(percentEncoded: false), root: root)
        }
    }()
}

public struct UserCacheCategory: JunkCategory {
    public init() {}
    public let scanCategory: ScanCategory = .userCaches
    public var targets: [ScanTarget] {
        [ScanTarget(path: MCConstants.userCaches, excludePatterns: ["com.spotify.client", "org.gradle"],
                    excludedPaths: CleanupRules.ownedCaches)]
    }
}

public struct SystemCacheCategory: JunkCategory {
    public init() {}
    public let scanCategory: ScanCategory = .systemCaches
    public let targets = [ScanTarget(path: MCConstants.systemCaches)]
}

public struct UserLogCategory: JunkCategory {
    public init() {}
    public let scanCategory: ScanCategory = .userLogs
    public let targets = [
        ScanTarget(path: MCConstants.userLogs, fileExtensions: CleanupRules.diagnostic.union(["ips"]),
                   excludedPaths: [MCConstants.operationLogDir]),
        ScanTarget(path: MCConstants.openClawLogs),
        // Only the direct log files are safe to list at this level. Never
        // recurse into agent workspaces or expose their project contents.
        ScanTarget(path: MCConstants.openClawHome, recursive: false, fileExtensions: ["log"],
                   excludedPaths: [MCConstants.openClawLogs, MCConstants.openClawWorkspace])
    ]
}

public struct SystemLogCategory: JunkCategory {
    public init() {}
    public let scanCategory: ScanCategory = .systemLogs
    public let targets = [
        ScanTarget(path: MCConstants.systemLogs, fileExtensions: CleanupRules.diagnostic),
        ScanTarget(path: MCConstants.varLog, fileExtensions: ["gz", "log"])
    ]
}

public struct LanguageFilesCategory: JunkCategory {
    public init() {}
    public let scanCategory: ScanCategory = .languageFiles
    public var targets: [ScanTarget] {
        let keep = LanguagePreferences.effectivePreserved().sorted()
        return [ScanTarget(path: URL(filePath: "/Applications"), fileExtensions: ["lproj"], excludePatterns: keep)]
    }
}

public struct DocumentVersionsCategory: JunkCategory {
    public init() {}
    public let scanCategory: ScanCategory = .documentVersions
    public let targets = [ScanTarget(path: MCConstants.documentVersions, minAge: 4 * 3_600)]
}

public struct BrokenDownloadsCategory: JunkCategory {
    public init() {}
    public let scanCategory: ScanCategory = .brokenDownloads
    public let targets = [CleanupRules.downloads(CleanupRules.partial)]
}

public struct IOSDeviceBackupsCategory: JunkCategory {
    public init() {}
    public let scanCategory: ScanCategory = .iosDeviceBackups
    public let targets = [
        ScanTarget(path: MCConstants.mobileBackups, recursive: false, minAge: 30 * CleanupRules.day)
    ]
}

public struct OldUpdatesCategory: JunkCategory {
    public init() {}
    public let scanCategory: ScanCategory = .oldUpdates
    public let targets = [
        ScanTarget(path: MCConstants.userAppSupport, maxDepth: 3,
                   fileExtensions: ["mpkg", "pkg"], minAge: 7 * CleanupRules.day)
    ]
}

public struct UnusedDiskImagesCategory: JunkCategory {
    public init() {}
    public let scanCategory: ScanCategory = .unusedDiskImages
    public let targets = [CleanupRules.downloads(["dmg", "iso", "sparseimage"], olderThan: 7 * CleanupRules.day)]
}

public struct XcodeJunkCategory: JunkCategory {
    public init() {}
    public let scanCategory: ScanCategory = .xcodeJunk
    public let targets = [
        MCConstants.xcodeDerivedData, MCConstants.xcodeArchives, MCConstants.xcodeDeviceSupport,
        MCConstants.coreSimulator, MCConstants.xcodePreviews
    ].map { ScanTarget(path: $0, recursive: false) }
}

public struct IncompleteDownloadsCategory: JunkCategory {
    public init() {}
    public let scanCategory: ScanCategory = .incompleteDownloads
    public var targets: [ScanTarget] {
        [
            CleanupRules.downloads(CleanupRules.partial.union(["tmp"])),
            ScanTarget(path: FileManager.default.temporaryDirectory, maxDepth: 2, minAge: CleanupRules.day)
        ]
    }
}
