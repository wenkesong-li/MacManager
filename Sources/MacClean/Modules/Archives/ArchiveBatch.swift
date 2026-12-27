import Foundation

struct ArchiveBatchEntry: Identifiable, Sendable {
    enum Result: Sendable {
        case waiting
        case verified(count: Int, bytes: Int64)
        case extracted(URL)
        case failed(String)
    }

    let source: URL
    var result: Result = .waiting
    var id: String { source.path }

    var output: URL? {
        if case .extracted(let url) = result { return url }
        return nil
    }
}

extension ArchiveService {
    enum BatchAction: Sendable {
        case verify
        case extract(to: URL)
    }

    // Process one archive at a time. Each has its own validated index,
    // quarantine attributes and atomic destination. A retry skips prior outputs.
    static func batch(_ queue: [ArchiveBatchEntry], action: BatchAction, password: String? = nil,
                      collapseMatchingRoot: Bool = false, progress: Progress) -> [ArchiveBatchEntry] {
        var rows = queue
        let pending = rows.indices.filter { rows[$0].output == nil }
        progress.totalUnitCount = Int64(pending.count)
        for (offset, index) in pending.enumerated() {
            if progress.isCancelled || Task.isCancelled { break }
            let source = rows[index].source
            progress.localizedAdditionalDescription = "\(offset + 1) / \(pending.count) · " + source.lastPathComponent
            let child = Progress(totalUnitCount: 1)
            progress.addChild(child, withPendingUnitCount: 1)
            do {
                let archive = try preview(source, progress: child)
                switch action {
                case .verify:
                    try verify(archive, password: archive.encrypted ? password : nil, progress: child)
                    rows[index].result = .verified(count: archive.items.count, bytes: archive.bytes)
                case .extract(let folder):
                    let output = try extract(archive, selected: Set(archive.items.map(\.id)),
                                             password: archive.encrypted ? password : nil, collapseMatchingRoot: collapseMatchingRoot,
                                             folder: folder, name: ArchiveFormat.baseName(source), progress: child)
                    rows[index].result = .extracted(output)
                }
            } catch is CancellationError {
                break
            } catch {
                rows[index].result = .failed(error.localizedDescription)
                if !child.isFinished { child.completedUnitCount = child.totalUnitCount }
            }
        }
        return rows
    }
}
