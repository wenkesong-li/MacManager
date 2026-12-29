import Foundation

/// A URL shared by several scanners must satisfy every scanner's policy.
/// Explicit per-file choices are kept separate from all bulk actions.
public enum CleanupSelectionPolicy {
    private enum Preset {
        case automatic
        case safe

        func allows(_ result: ScanResult) -> Bool {
            guard result.autoSelect, result.category.autoSelect,
                  result.category != .possibleThreats else { return false }
            return self == .automatic || result.category.cleanupSafety != .reviewFirst
        }

        func resolve(_ results: [ScanResult]) -> Set<URL> {
            var included = Set<URL>()
            var blocked = Set<URL>()
            var reviewed: [URL: ScanCategory] = [:]
            for result in results {
                if allows(result) {
                    if result.category.cleanupSafety == .reviewFirst {
                        for item in result.items {
                            if !included.insert(item.url).inserted && reviewed[item.url] != result.category {
                                blocked.insert(item.url)
                            }
                            reviewed[item.url] = result.category
                        }
                    } else {
                        for item in result.items {
                            if reviewed[item.url] != nil { blocked.insert(item.url) }
                            included.insert(item.url)
                        }
                    }
                } else {
                    blocked.formUnion(result.items.lazy.map(\.url))
                }
            }
            included.subtract(blocked)
            return included
        }
    }

    public static func initialURLs(in results: [ScanResult]) -> Set<URL> {
        Preset.automatic.resolve(results)
    }

    public static func safeURLs(in results: [ScanResult]) -> Set<URL> {
        Preset.safe.resolve(results)
    }

    public static func allURLs(in results: [ScanResult]) -> Set<URL> {
        Preset.automatic.resolve(results)
    }

    public static func togglingCategory(
        _ category: ScanCategory, in results: [ScanResult], selection: Set<URL>
    ) -> Set<URL> {
        var members = Set<URL>()
        var individualOnly = Set<URL>()
        for result in results {
            if result.category == category {
                members.formUnion(result.items.lazy.map(\.url))
            } else if result.category == .possibleThreats {
                individualOnly.formUnion(result.items.lazy.map(\.url))
            }
        }

        // A threat header can clear individual choices, never add one.
        if category == .possibleThreats { return selection.subtracting(members) }
        var additions = members.subtracting(selection)
        additions.subtract(individualOnly)
        return additions.isEmpty ? selection.subtracting(members) : selection.union(additions)
    }

    public static func selectedSize(_ selection: Set<URL>, sizesByURL: [URL: UInt64]) -> UInt64 {
        selection.reduce(into: UInt64.zero) { sum, url in
            if let bytes = sizesByURL[url] { sum.addFileBytes(bytes) }
        }
    }

    public static func requiresReview(in results: [ScanResult], selection: Set<URL>) -> Bool {
        guard !selection.isEmpty else { return false }
        var unseen = selection
        for result in results {
            if Preset.safe.allows(result) {
                if !unseen.isEmpty { unseen.subtract(result.items.lazy.map(\.url)) }
            } else if result.items.contains(where: { selection.contains($0.url) }) {
                return true
            }
        }
        // A stale selection cannot be proven safe from this scan.
        return !unseen.isEmpty
    }

    public static func selectedCategories(in results: [ScanResult], selection: Set<URL>) -> Set<ScanCategory> {
        guard !selection.isEmpty else { return [] }
        var found = Set<ScanCategory>()
        for result in results where !found.contains(result.category) {
            if result.items.contains(where: { selection.contains($0.url) }) {
                found.insert(result.category)
            }
        }
        return found
    }
}
