import Foundation

public enum FileListRow: Equatable, Sendable {
    case header(FileListHeader)
    case item(FileItem, isSelected: Bool, appRunning: Bool)

    /// FileItem identity is URL-only. A rescan can change the text and
    /// icons of visible cells without changing any URLs or the group total.
    public static func == (lhs: Self, rhs: Self) -> Bool {
        switch (lhs, rhs) {
        case let (.header(a), .header(b)):
            return a == b
        case let (.item(a, checkedA, runningA), .item(b, checkedB, runningB)):
            return checkedA == checkedB && runningA == runningB &&
                a.size == b.size && a.isDirectory == b.isDirectory &&
                a.name == b.name && a.url == b.url
        default:
            return false
        }
    }
}

public enum SelectionState: Sendable, Equatable {
    case none, mixed, all
}

public struct FileListHeader: Equatable, Sendable {
    public let category: ScanCategory
    public let totalSize: UInt64
    public let fileCount: Int
    public let selectedSize: UInt64
    public let selectedCount: Int
    public let isExpanded: Bool

    public init(
        category: ScanCategory,
        totalSize: UInt64,
        fileCount: Int,
        selectedSize: UInt64,
        selectedCount: Int,
        isExpanded: Bool
    ) {
        self.category = category
        self.totalSize = totalSize
        self.fileCount = fileCount
        self.selectedSize = selectedSize
        self.selectedCount = selectedCount
        self.isExpanded = isExpanded
    }

    public var selection: SelectionState {
        guard fileCount > 0, selectedCount > 0 else { return .none }
        return selectedCount < fileCount ? .mixed : .all
    }
}

public enum FileListRows {
    public static func flatten(
        results: [ScanResult],
        isExpanded: (ScanCategory) -> Bool,
        selectedItems: Set<URL>,
        appRunningURLs: Set<URL> = []
    ) -> [FileListRow] {
        let expanded = results.map { isExpanded($0.category) }
        var visibleCount = results.count
        for index in results.indices where expanded[index] {
            visibleCount += results[index].fileCount
        }
        var rows = [FileListRow]()
        rows.reserveCapacity(visibleCount)

        for (section, open) in zip(results, expanded) {
            var bytes: UInt64 = 0
            var selectedBytes: UInt64 = 0
            var selectedCount = 0

            func header() -> FileListRow {
                .header(FileListHeader(
                    category: section.category, totalSize: bytes, fileCount: section.fileCount,
                    selectedSize: selectedBytes, selectedCount: selectedCount, isExpanded: open
                ))
            }

            // Reserve the header slot and fill it once the section has been
            // walked. A checkbox lookup now feeds both the row and its header.
            let position = rows.count
            rows.append(header())
            for file in section.items {
                bytes.addFileBytes(file.size)
                let checked = selectedItems.contains(file.url)
                if checked {
                    selectedBytes.addFileBytes(file.size)
                    selectedCount += 1
                }
                if open {
                    rows.append(.item(file, isSelected: checked, appRunning: appRunningURLs.contains(file.url)))
                }
            }
            rows[position] = header()
        }
        return rows
    }
}
