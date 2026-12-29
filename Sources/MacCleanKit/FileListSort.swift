import Foundation

public enum FileListSort: String, CaseIterable, Sendable {
    case sizeDescending, sizeAscending, name

    public static let `default`: Self = .sizeDescending

    public var label: String {
        switch self {
        case .sizeDescending: L10n.tr("从大到小", "Largest first", "Сначала крупные")
        case .sizeAscending: L10n.tr("从小到大", "Smallest first", "Сначала мелкие")
        case .name: L10n.tr("按名称", "Name", "По имени")
        }
    }

    public func sorted(_ items: [FileItem]) -> [FileItem] {
        // Scanners often emit the requested order already. Check adjacent
        // entries first so returning an unchanged array can share its storage.
        for index in items.indices.dropFirst() {
            if precedes(items[index], items[index - 1]) {
                return items.sorted(by: precedes)
            }
        }
        return items
    }

    public func sorted(_ results: [ScanResult]) -> [ScanResult] {
        results.map { input in
            var section = input
            section.items = sorted(input.items)
            return section
        }
    }

    private func precedes(_ left: FileItem, _ right: FileItem) -> Bool {
        if self != .name, left.size != right.size {
            return self == .sizeAscending ? left.size < right.size : left.size > right.size
        }
        let order = left.name.localizedCaseInsensitiveCompare(right.name)
        guard order == .orderedSame else { return order == .orderedAscending }
        return left.url.path(percentEncoded: false) < right.url.path(percentEncoded: false)
    }
}
