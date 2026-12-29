import Foundation

public struct ScanResult: Sendable {
    public let category: ScanCategory
    public var items: [FileItem]
    public let autoSelect: Bool

    public init(category: ScanCategory, items: [FileItem], autoSelect: Bool = true) {
        self.category = category
        self.items = items
        self.autoSelect = autoSelect
    }

    public var totalSize: UInt64 {
        items.reduce(into: UInt64.zero) { $0.addFileBytes($1.size) }
    }

    public var fileCount: Int {
        items.count
    }

    public var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: Int64(clamping: totalSize), countStyle: .file)
    }
}

public struct ModuleScanResult: Sendable {
    public let moduleID: String
    public let moduleName: String
    public var categories: [ScanResult]
    public let scanDuration: TimeInterval

    public init(moduleID: String, moduleName: String, categories: [ScanResult], scanDuration: TimeInterval) {
        self.moduleID = moduleID
        self.moduleName = moduleName
        self.categories = categories
        self.scanDuration = scanDuration
    }

    public var totalSize: UInt64 {
        categories.reduce(into: UInt64.zero) { $0.addFileBytes($1.totalSize) }
    }

    public var totalFileCount: Int {
        categories.reduce(0) { $0 + $1.fileCount }
    }

    public var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: Int64(clamping: totalSize), countStyle: .file)
    }
}

public extension Array where Element == ScanResult {
    var preselectedURLs: Set<URL> {
        CleanupSelectionPolicy.initialURLs(in: self)
    }
}

extension UInt64 {
    // Sparse files can overflow the aggregate even if each size is valid.
    package mutating func addFileBytes(_ bytes: UInt64) {
        let (value, overflow) = addingReportingOverflow(bytes)
        self = overflow ? .max : value
    }
}
