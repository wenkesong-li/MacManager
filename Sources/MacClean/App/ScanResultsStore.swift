import Foundation
import MacCleanKit

/// Each page observes only its own snapshot. Updating a selection in one
/// retained view must not invalidate every other view's data.
@Observable
public final class ScanResultsStore {
    public struct Entry {
        public var results: [ScanResult]
        public var selection: Set<URL>
        public var permissionDeniedPaths: [URL]
        public var scanComplete: Bool
        public init(results: [ScanResult], selection: Set<URL>, scanComplete: Bool, permissionDeniedPaths: [URL] = []) {
            self.results = results
            self.selection = selection
            self.scanComplete = scanComplete
            self.permissionDeniedPaths = permissionDeniedPaths
        }
    }

    @Observable fileprivate final class Page {
        var entry: Entry?
        var report: MalwareScanReport?

        func reset() {
            if entry != nil { entry = nil }
            if report != nil { report = nil }
        }
    }

    private let pages = Dictionary(uniqueKeysWithValues: SidebarItem.allCases.map { ($0, Page()) })

    public var malwareReport: MalwareScanReport? {
        get { pages[.malwareRemoval]?.report }
        set { pages[.malwareRemoval]?.report = newValue }
    }

    public init() {}

    public func entry(for item: SidebarItem) -> Entry? {
        pages[item]?.entry
    }

    public func save(
        results: [ScanResult],
        selection: Set<URL>,
        scanComplete: Bool,
        for item: SidebarItem,
        permissionDeniedPaths: [URL] = []
    ) {
        let page = pages[item]
        // MalwareView supplies a fresh report after the new scan is stored.
        // Never present evidence from the preceding scan with new results.
        if item == .malwareRemoval { page?.report = nil }
        page?.entry = Entry(
            results: results, selection: selection, scanComplete: scanComplete,
            permissionDeniedPaths: permissionDeniedPaths
        )
    }

    public func clear(_ item: SidebarItem) { pages[item]?.reset() }
    public func clearAll() { pages.values.forEach { $0.reset() } }
}
