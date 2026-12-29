import Foundation
import os
import MacCleanKit

public protocol ScanModule: Sendable {
    var id: String { get }
    var name: String { get }
    var category: ModuleCategory { get }
    var includedInSmartScan: Bool { get }
    func scan() async -> [ScanResult]
}

public extension ScanModule {
    var includedInSmartScan: Bool { true }
}

public enum ModuleCategory: String, CaseIterable, Sendable {
    case cleanup = "清理"
    case protection = "防护"
    case performance = "性能"
    case applications = "应用"
    case files = "文件"
}

@MainActor @Observable
public final class ScanCoordinator {
    public enum ScanState: Sendable {
        case idle
        case scanning(progress: Double, currentModule: String, filesScanned: Int, sizeFound: UInt64)
        case completed(results: [ModuleScanResult])
        case failed(Error)
    }

    public private(set) var state: ScanState = .idle
    public private(set) var filesScanned: Int = 0
    public private(set) var totalSizeFound: UInt64 = 0

    // AppState registers modules during synchronous initialization. Only the
    // immutable snapshot of the registry travels into the running job.
    private nonisolated let registry = OSAllocatedUnfairLock(initialState: [any ScanModule]())
    @ObservationIgnored private var active: Task<Void, Never>?

    public nonisolated init() {}

    public nonisolated func registerModule(_ module: ScanModule) {
        registerModules([module])
    }

    public nonisolated func registerModules(_ newModules: [ScanModule]) {
        registry.withLock { $0.append(contentsOf: newModules) }
    }

    public func scanAll() { start(where: { $0.includedInSmartScan }) }
    public func scanAllIncludingHeavy() { start(where: { _ in true }) }
    public func scanCategory(_ category: ModuleCategory) { start(where: { $0.category == category }) }
    public func scanSingle(_ moduleID: String) { start(where: { $0.id == moduleID }) }

    public func cancel() {
        active?.cancel()
        active = nil
        state = .idle
    }

    private func start(where include: (any ScanModule) -> Bool) {
        active?.cancel()
        filesScanned = 0
        totalSizeFound = 0
        let plan = registry.withLock { $0 }.filter(include)
        guard let first = plan.first else {
            active = nil
            state = .completed(results: [])
            return
        }

        // A synchronous transition prevents a second scan seeing the previous
        // run's completion during its first UI poll.
        state = .scanning(progress: 0, currentModule: first.name, filesScanned: 0, sizeFound: 0)
        active = Task { [weak self] in
            let worker = ModuleWorker()
            var completed: [ModuleScanResult] = []
            for module in plan {
                guard !Task.isCancelled, self != nil else { return }
                let output = await worker.run(module)
                guard let self, !Task.isCancelled, let output else { return }
                completed.append(output)
                filesScanned += output.totalFileCount
                totalSizeFound.addFileBytes(output.totalSize)
                if completed.count == plan.count {
                    active = nil
                    state = .completed(results: completed)
                } else {
                    state = .scanning(
                        progress: Double(completed.count) / Double(plan.count),
                        currentModule: plan[completed.count].name,
                        filesScanned: filesScanned, sizeFound: totalSizeFound
                    )
                }
            }
        }
    }
}

/// File system permission probes run off the UI actor. Preserve category order
/// and selection policy even when a category contains no actionable files.
private actor ModuleWorker {
    func run(_ module: any ScanModule) async -> ModuleScanResult? {
        guard !Task.isCancelled else { return nil }
        let start = ContinuousClock.now
        var categories = await module.scan()
        guard !Task.isCancelled else { return nil }
        let exclusions = FolderExclusionPreferences.paths
        for index in categories.indices {
            var allowed: [FileItem] = []
            for candidate in categories[index].items {
                guard !Task.isCancelled else { return nil }
                if CleanFilter.isActionable(candidate.url, excludedFolders: exclusions) {
                    allowed.append(candidate)
                }
            }
            categories[index].items = allowed
        }
        let elapsed = start.duration(to: .now).components
        return ModuleScanResult(
            moduleID: module.id, moduleName: module.name, categories: categories,
            scanDuration: Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18
        )
    }
}
