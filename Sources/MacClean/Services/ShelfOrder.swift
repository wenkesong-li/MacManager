import Foundation
import Observation

/// Local ordering for the shelf only. The live menu bar and its hit testing
/// always use the unmodified system coordinates.
@MainActor @Observable
final class ShelfOrder {
    static let shared = ShelfOrder()
    private static let key = "shelf.tileOrder"
    private var positions = [String: Int]()
    var customized: Bool { !positions.isEmpty }

    private init() {
        for id in UserDefaults.standard.stringArray(forKey: Self.key) ?? [] where positions[id] == nil {
            positions[id] = positions.count
        }
    }

    func reset() {
        positions = [:]
        UserDefaults.standard.removeObject(forKey: Self.key)
    }

    // The incoming sequence has favorites first. Leave ambiguous AX items
    // in their system slots and preserve the order of newly discovered items.
    func ordered(_ items: [ShelfItem], pinned: (ShelfItem) -> Bool) -> [ShelfItem] {
        guard customized else { return items }
        var output = items
        for favorite in [true, false] {
            let slots = items.indices.filter { items[$0].canOrganize && pinned(items[$0]) == favorite }
            let sorted = slots.map { items[$0] }.sorted {
                positions[$0.id, default: .max] < positions[$1.id, default: .max]
            }
            for (index, item) in zip(slots, sorted) { output[index] = item }
        }
        return output
    }

    // Change just the visible peers' slots, preserving filtered-out items
    // and the positions of temporarily closed apps. Never persist AX labels.
    func move(_ id: String, to target: String, peers: [String], all: [String]) {
        guard id != target, let from = peers.firstIndex(of: id), let to = peers.firstIndex(of: target) else { return }
        var moved = peers
        moved.insert(moved.remove(at: from), at: to)
        var ids = positions.keys.sorted { positions[$0, default: .max] < positions[$1, default: .max] }
        ids += all.filter { positions[$0] == nil }
        let included = Set(peers)
        let slots = ids.indices.filter { included.contains(ids[$0]) }
        guard slots.count == moved.count else { return }
        for (index, replacement) in zip(slots, moved) { ids[index] = replacement }
        positions = Dictionary(uniqueKeysWithValues: ids.enumerated().map { ($0.element, $0.offset) })
        UserDefaults.standard.set(ids, forKey: Self.key)
    }
}
