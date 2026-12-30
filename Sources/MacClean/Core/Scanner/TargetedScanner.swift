import Darwin
import Foundation
import MacCleanKit

public actor TargetedScanner {
    static let defaultResourceKeys: [URLResourceKey] = [
        .nameKey, .isDirectoryKey, .isPackageKey, .isSymbolicLinkKey,
        .fileSizeKey, .totalFileSizeKey, .fileAllocatedSizeKey, .totalFileAllocatedSizeKey,
        .creationDateKey, .contentModificationDateKey, .contentTypeKey
    ]
    private static let metadata = Set(defaultResourceKeys)

    public init() {}

    public static func fileItem(at url: URL) -> FileItem? {
        guard let values = try? url.resourceValues(forKeys: metadata) else { return nil }
        return makeItem(url, values)
    }

    public func scan(targets: [ScanTarget]) async -> [FileItem] {
        await scanReportingPermissions(targets: targets).items
    }

    public func scanReportingPermissions(targets: [ScanTarget]) async -> ScanOutcome {
        // Different rules on the same directory are intentional. Only remove
        // exact repeats, then bound simultaneous directory walks and open FDs.
        var rulesByRoot: [URL: [ScanTarget]] = [:]
        let jobs = targets.filter { rule in
            guard !rulesByRoot[rule.path, default: []].contains(rule) else { return false }
            rulesByRoot[rule.path, default: []].append(rule)
            return true
        }
        let now = Date()
        guard !Task.isCancelled, let first = jobs.first else { return ScanOutcome(items: []) }
        if jobs.count == 1 { return Self.walk(first, now: now) }

        return await withTaskGroup(of: ScanOutcome.self) { group in
            let limit = min(4, jobs.count)
            for target in jobs.prefix(limit) {
                group.addTask { Self.walk(target, now: now) }
            }
            var remaining = jobs.dropFirst(limit).makeIterator()
            var seen = Set<URL>()
            var found: [FileItem] = []
            var denied: [URL] = []
            var seenDenied = Set<URL>()
            for await batch in group {
                if Task.isCancelled { break }
                if let target = remaining.next() {
                    group.addTask { Self.walk(target, now: now) }
                }
                for path in batch.permissionDeniedPaths where seenDenied.insert(path).inserted {
                    denied.append(path)
                }
                for item in batch.items {
                    if Task.isCancelled { break }
                    if seen.insert(item.url).inserted { found.append(item) }
                }
            }
            return ScanOutcome(items: found, permissionDeniedPaths: denied)
        }
    }

    private static func walk(_ rule: ScanTarget, now: Date) -> ScanOutcome {
        guard !Task.isCancelled, !rule.isExcludedPath(rule.path) else { return ScanOutcome(items: []) }
        // DirectoryEnumerator may silently return zero entries for a TCC
        // denial. Probe the root without treating a missing folder as denied.
        let fd = open(rule.path.path(percentEncoded: false), O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard fd >= 0 else {
            let reason = errno
            let denied = reason == EPERM || reason == EACCES
            return ScanOutcome(items: [], permissionDeniedPaths: denied ? [rule.path] : [])
        }
        close(fd)

        var options: FileManager.DirectoryEnumerationOptions = [.skipsPackageDescendants]
        if rule.skipHiddenDirectories { options.insert(.skipsHiddenFiles) }
        if !rule.recursive { options.insert(.skipsSubdirectoryDescendants) }
        var denied: [URL] = []
        func report(_ url: URL, _ error: Error) {
            let problem = error as NSError
            let posix = problem.domain == NSPOSIXErrorDomain
                ? problem : problem.userInfo[NSUnderlyingErrorKey] as? NSError
            if (problem.domain == NSCocoaErrorDomain && problem.code == NSFileReadNoPermissionError)
                || (posix?.domain == NSPOSIXErrorDomain && (posix?.code == Int(EPERM) || posix?.code == Int(EACCES))) {
                denied.append(url)
            }
        }
        guard let cursor = FileManager.default.enumerator(
            at: rule.path, includingPropertiesForKeys: defaultResourceKeys, options: options,
            errorHandler: { url, error in
                report(url, error)
                return !Task.isCancelled
            }
        ) else { return ScanOutcome(items: [], permissionDeniedPaths: denied) }

        let limit = rule.recursive ? (rule.maxDepth ?? Int.max) : 1
        var matches: [FileItem] = []
        while !Task.isCancelled, let url = cursor.nextObject() as? URL {
            // level is relative to the enumerated root even for /var and
            // /private/var aliases or URLs with a trailing separator.
            let depth = cursor.level
            let pruned = depth > limit
                || (rule.skipHiddenDirectories && ScanTarget.isHiddenEntry(url))
                || rule.isExcludedPath(url)
                || rule.excludePatterns.contains { url.lastPathComponent.localizedCaseInsensitiveContains($0) }
            if pruned || depth == limit {
                if (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) != false {
                    cursor.skipDescendants()
                }
                if pruned { continue }
            }
            // A directory can fail the extension filter and still contain matches.
            if let extensions = rule.fileExtensions, !extensions.isEmpty,
               !extensions.contains(url.pathExtension.lowercased()) { continue }
            let values: URLResourceValues
            do {
                values = try url.resourceValues(forKeys: metadata)
            } catch {
                report(url, error)
                continue
            }
            guard rule.passesSizeFilter(UInt64(clamping: values.fileSize ?? 0)),
                  rule.passesAgeFilters(modificationDate: values.contentModificationDate, now: now)
            else { continue }
            matches.append(makeItem(url, values))
        }
        return ScanOutcome(items: matches, permissionDeniedPaths: denied)
    }

    /// Use lstat for targeted scans so hard-link detection never mistakes a
    /// symlink for its target. Unknown identities are deliberately left at zero.
    static func makeItem(_ url: URL, _ values: URLResourceValues, identify: Bool = true) -> FileItem {
        var info = stat()
        let known = identify && lstat(url.path(percentEncoded: false), &info) == 0
        return FileItem(
            url: url,
            name: values.name ?? url.lastPathComponent,
            size: UInt64(clamping: values.totalFileSize ?? values.fileSize ?? 0),
            allocatedSize: UInt64(clamping: values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? 0),
            isDirectory: values.isDirectory == true,
            isSymlink: values.isSymbolicLink == true,
            isPackage: values.isPackage == true,
            contentType: values.contentType,
            creationDate: values.creationDate,
            modificationDate: values.contentModificationDate,
            inode: known ? info.st_ino : 0,
            deviceID: known ? info.st_dev : 0
        )
    }
}
