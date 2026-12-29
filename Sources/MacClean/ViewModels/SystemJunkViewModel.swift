import SwiftUI
import MacCleanKit

@MainActor @Observable
final class SystemJunkViewModel {
    enum State {
        case idle
        case scanning(progress: Double)
        case results
        case empty
        case cleaning(progress: CleaningEngine.Progress?)
        case done(summary: CleanSummary)
    }

    private(set) var state: State = .idle
    private(set) var results: [ScanResult] = []
    private(set) var permissionDeniedPaths: [URL] = []
    private(set) var filesFound = 0
    private(set) var scanPhase = ""
    private(set) var totalSelectedSize: UInt64 = 0
    private(set) var totalFileCount = 0
    @ObservationIgnored private var bytes: [URL: UInt64] = [:]
    @ObservationIgnored private var job: Task<Void, Never>?
    @ObservationIgnored private var generation = UUID()

    var selectedItems: Set<URL> = [] {
        didSet {
            totalSelectedSize = CleanupSelectionPolicy.selectedSize(selectedItems, sizesByURL: bytes)
        }
    }

    var selectedCount: Int { selectedItems.count }
    var isScanComplete: Bool {
        switch state {
        case .results, .empty: true
        default: false
        }
    }

    func startScan() {
        guard job == nil else { return }
        reset()
        let token = generation
        state = .scanning(progress: 0)
        scanPhase = L10n.tr("正在检查系统垃圾…", "Checking system junk…", "Поиск системного мусора…")
        job = Task { [weak self] in
            let outcome = await SystemJunkModule().collect(SystemJunkModule.allCategories) { [weak self] tick in
                guard let self, self.generation == token else { return }
                self.filesFound = tick.uniqueFiles
                self.scanPhase = tick.completed == tick.total
                    ? L10n.tr("正在核对清理范围…", "Checking cleanup scope…", "Проверка области очистки…")
                    : L10n.tr("已检查", "Checked", "Проверено") + " \(tick.completed)/\(tick.total) · " + tick.category.displayName
                self.state = .scanning(progress: Double(tick.completed) / Double(tick.total + 1))
            }
            guard !Task.isCancelled else { return }
            let index = await Self.prepare(outcome.results)
            guard let self, self.generation == token, !Task.isCancelled else { return }
            self.job = nil
            self.apply(outcome.results, selection: index.selection, sizes: index.sizes,
                       denied: outcome.permissionDeniedPaths, complete: true)
        }
    }

    // A large result set can contain hundreds of thousands of entries.
    // Assemble its URL index and review policy away from the main actor.
    private nonisolated static func prepare(_ rows: [ScanResult]) async -> (selection: Set<URL>, sizes: [URL: UInt64]) {
        let sizes = index(rows)
        guard !Task.isCancelled else { return ([], [:]) }
        return (CleanupSelectionPolicy.initialURLs(in: rows), sizes)
    }

    private nonisolated static func index(_ rows: [ScanResult]) -> [URL: UInt64] {
        var result = [URL: UInt64](minimumCapacity: rows.reduce(0) { $0 + $1.fileCount })
        for row in rows {
            for file in row.items { result[file.url] = file.size }
        }
        return result
    }

    private func apply(_ rows: [ScanResult], selection: Set<URL>, sizes: [URL: UInt64],
                       denied: [URL], complete: Bool) {
        results = rows
        permissionDeniedPaths = denied
        totalFileCount = sizes.count
        filesFound = sizes.count
        bytes = sizes
        selectedItems = selection
        state = complete ? (rows.isEmpty ? .empty : .results) : .idle
    }

    func restore(results: [ScanResult], selection: Set<URL>, scanComplete: Bool, permissionDeniedPaths: [URL] = []) {
        guard job == nil else { return }
        apply(results, selection: selection, sizes: Self.index(results), denied: permissionDeniedPaths,
              complete: scanComplete)
    }

    func startCleaning(engine: CleaningEngine) {
        guard case .results = state, job == nil, !selectedItems.isEmpty else { return }
        let rows = results
        let selection = selectedItems
        let token = UUID()
        generation = token
        state = .cleaning(progress: nil)
        job = Task { [weak self] in
            let result = await CleanActions.executeUserClean(
                results: rows, selectedItems: selection, engine: engine
            ) { [weak self] progress in
                Task { @MainActor in
                    guard let self, self.generation == token, case .cleaning = self.state else { return }
                    self.state = .cleaning(progress: progress)
                }
            }
            // A cancelled cleanup still has a receipt for work already done.
            guard let self, self.generation == token else { return }
            self.job = nil
            self.state = .done(summary: CleanSummary(
                selectedCount: selection.count, removedCount: result.removedCount,
                freedBytes: result.freedBytes, errorMessages: result.errors.map(\.error),
                wasCancelled: result.wasCancelled
            ))
        }
    }

    func cancelCleaning() {
        if case .cleaning = state { job?.cancel() }
    }

    func cancelScan() {
        if case .scanning = state { reset() }
    }

    func reset() {
        if case .cleaning = state { cancelCleaning(); return }
        generation = UUID()
        job?.cancel()
        job = nil
        scanPhase = ""
        apply([], selection: [], sizes: [:], denied: [], complete: false)
    }
}
