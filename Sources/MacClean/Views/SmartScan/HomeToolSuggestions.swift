import Foundation
import Observation
import MacCleanKit

/// Local-only usage buckets. Storing just a day per opening avoids keeping
/// precise times, document paths, clipboard contents or window titles.
@MainActor @Observable
final class HomeToolSuggestions {
    static let shared = HomeToolSuggestions()
    private static let key = "home.suggestions.v1"

    private struct Preferences: Codable {
        var enabled = true
        var ignored = Set<String>()
        var days: [String: [Int]] = [:]
    }

    private var preferences: Preferences
    var enabled: Bool { preferences.enabled }

    private static var day: Int { Int(Date().timeIntervalSince1970 / 86_400) }

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let decoded = try? JSONDecoder().decode(Preferences.self, from: data) {
            preferences = decoded
        } else {
            // Preserve the user's removals from the original default row.
            var initial = Preferences()
            if let existing = UserDefaults.standard.string(forKey: "homeTools") {
                let removed = Set(HomeTools.items(HomeTools.defaults)).subtracting(HomeTools.items(existing))
                initial.ignored = Set(removed.map(\.deepLinkID))
            }
            preferences = initial
        }
        save()
    }

    func record(_ tool: SidebarItem) {
        guard enabled, tool != .smartScan, tool != .settings,
              !preferences.ignored.contains(tool.deepLinkID) else { return }
        preferences.days[tool.deepLinkID, default: []].append(Self.day)
        save()
    }

    func update(pinned: [SidebarItem], removed: Set<SidebarItem>, enabled: Bool) {
        preferences.enabled = enabled
        if !enabled { preferences.days.removeAll() }
        for item in removed {
            preferences.ignored.insert(item.deepLinkID)
            preferences.days[item.deepLinkID] = nil
        }
        preferences.ignored.subtract(pinned.map(\.deepLinkID))
        save()
    }

    func suggestions(excluding pinned: [SidebarItem]) -> [SidebarItem] {
        guard enabled else { return [] }
        let today = Self.day
        var ranks: [(item: SidebarItem, score: Int, latest: Int)] = []
        for (id, days) in preferences.days {
            guard let item = SidebarItem(deepLinkID: id), !pinned.contains(item),
                  item != .smartScan, item != .settings, !preferences.ignored.contains(id) else { continue }
            let visits = days.filter { (0..<14).contains(today - $0) }
            guard visits.count >= 3, let latest = visits.last else { continue }
            let score = visits.count + visits.filter { today - $0 < 7 }.count
            ranks.append((item, score, latest))
        }
        ranks.sort {
            if $0.score != $1.score { return $0.score > $1.score }
            if $0.latest != $1.latest { return $0.latest > $1.latest }
            return $0.item.deepLinkID < $1.item.deepLinkID
        }
        return ranks.prefix(3).map(\.item)
    }

    private func save() {
        let today = Self.day
        preferences.days = preferences.days.compactMapValues { days in
            let recent = days.filter { (0..<14).contains(today - $0) }
            return recent.isEmpty ? nil : Array(recent.suffix(64))
        }
        if let data = try? JSONEncoder().encode(preferences) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }
}
