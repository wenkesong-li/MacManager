import SwiftUI
import MacCleanKit

struct TrashBinsView: View {
    @Environment(AppState.self) private var appState
    @State private var results: [ScanResult] = []
    @State private var selectedItems: Set<URL> = []
    @State private var isScanning = false
    @State private var scanComplete = false
    @State private var permissionDenied = false
    @State private var completion: CleanSummary?
    @State private var cleaning: CleaningEngine.Progress?
    @State private var cleanTask: Task<Void, Never>?

    private let module = TrashBinsModule()

    var body: some View {
        ModuleContainerView(
            title: L10n.tr("废纸篓", "Trash Bins", "Корзины"),
            subtitle: L10n.tr(
                "检查本机和外接磁盘的废纸篓。清空后无法通过清理历史恢复。",
                "Review the Trash on this Mac and external drives. Clean History cannot restore emptied items.",
                "Проверьте Корзину на Mac и внешних дисках. После очистки восстановление из истории невозможно."),
            theme: .cleanup,
            emptyMessage: L10n.tr("废纸篓为空", "Trash is empty", "Корзины пусты"),
            results: results,
            selectedItems: $selectedItems,
            isScanning: isScanning,
            scanPhase: L10n.tr("正在检查本机及外接磁盘的废纸篓…", "Checking Trash on this Mac and external drives…", "Проверка корзин на дисках…"),
            scanComplete: scanComplete,
            completion: completion,
            cleaning: cleaning,
            permissionDenied: permissionDenied,
            onScan: scan,
            onCancelScan: reset,
            onClean: clean,
            onCancelClean: { cleanTask?.cancel() },
            onReset: reset,
            onGrantAccess: { PermissionManager.shared.openFullDiskAccessSettings() },
            confirmEmptyTrash: true
        )
        .onAppear {
            if let e = appState.scanResultsStore.entry(for: .trashBins) {
                results = e.results
                selectedItems = e.selection
                scanComplete = e.scanComplete
            }
        }
        .onChange(of: appState.reviewTrashRequested, initial: true) { _, requested in
            guard requested, appState.selectedSidebarItem == .trashBins else { return }
            appState.reviewTrashRequested = false
            scan()
        }
        .onChange(of: appState.localTrashRevision) {
            guard cleaning == nil else { return }
            reset()
            if appState.selectedSidebarItem == .trashBins { scan() }
        }
        .onDisappear {
            guard scanComplete, completion == nil, cleaning == nil, !permissionDenied else {
                if isScanning { reset() }
                appState.scanResultsStore.clear(.trashBins)
                return
            }
            appState.scanResultsStore.save(
                results: results,
                selection: selectedItems,
                scanComplete: scanComplete,
                for: .trashBins
            )
        }
    }

    @State private var scanTask: Task<Void, Never>?

    private func scan() {
        guard !isScanning, cleaning == nil else { return }
        reset()
        isScanning = true
        scanTask = Task {
            let outcome = await module.scanReportingPermissions()
            guard !Task.isCancelled else { return }
            results = outcome.results
            permissionDenied = outcome.permissionDenied
            selectedItems = results.preselectedURLs
            scanTask = nil
            isScanning = false
            scanComplete = true
        }
    }

    private func clean() {
        guard !LocalTrashStatus.shared.busy else { return }
        let preCleanSelectedCount = selectedItems.count
        cleaning = CleaningEngine.Progress(
            totalItems: preCleanSelectedCount,
            processedItems: 0, removedSoFar: 0, freedBytesSoFar: 0
        )
        cleanTask = Task {
            let result = await CleanActions.executeUserClean(
                results: results,
                selectedItems: selectedItems,
                engine: appState.cleaningEngine,
                onProgress: { progress in
                    Task { @MainActor in
                        guard cleaning != nil else { return }
                        cleaning = progress
                    }
                }
            )
            cleaning = nil
            completion = CleanSummary(
                selectedCount: preCleanSelectedCount,
                removedCount: result.removedCount,
                freedBytes: result.freedBytes,
                errorMessages: result.errors.map(\.error),
                wasCancelled: result.wasCancelled
            )
        }
    }

    private func reset() {
        scanTask?.cancel()
        scanTask = nil
        isScanning = false
        appState.scanResultsStore.clear(.trashBins)
        results = []; selectedItems = []; completion = nil; cleaning = nil; cleanTask = nil; scanComplete = false; permissionDenied = false
    }
}
