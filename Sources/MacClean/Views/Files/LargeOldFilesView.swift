import SwiftUI
import MacCleanKit

struct LargeOldFilesView: View {
    @Environment(AppState.self) private var appState
    @State private var results: [ScanResult] = []
    @State private var selectedItems: Set<URL> = []
    @State private var isScanning = false
    @State private var scanTask: Task<Void, Never>?
    @State private var scanComplete = false
    @State private var completion: CleanSummary?
    @State private var cleaning: CleaningEngine.Progress?
    @State private var cleanTask: Task<Void, Never>?

    var body: some View {
        ModuleContainerView(
            title: L10n.tr("大文件与旧文件", "Large & Old Files", "Большие и старые файлы"),
            subtitle: L10n.tr(
                "查找至少 50 MB 的文件，并单列超过 180 天未修改的项目。清理前需手动勾选。",
                "Find files of 50 MB or more, with a separate group for those unchanged for 180 days. Select files manually.",
                "Файлы от 50 МБ. Файлы без изменений более 180 дней выделены в отдельную группу. Выбор вручную."),
            theme: .files,
            emptyMessage: L10n.tr("未找到大文件或旧文件", "No large or old files found", "Большие или старые файлы не найдены"),
            results: results,
            selectedItems: $selectedItems,
            isScanning: isScanning,
            scanPhase: L10n.tr("正在查找大文件与旧文件…", "Finding large and old files…", "Поиск больших и старых файлов…"),
            scanComplete: scanComplete,
            completion: completion,
            cleaning: cleaning,
            onScan: scan,
            onCancelScan: reset,
            onClean: clean,
            onCancelClean: { cleanTask?.cancel() },
            onReset: reset
        )
        .onAppear {
            if let e = appState.scanResultsStore.entry(for: .largeOldFiles) {
                results = e.results
                selectedItems = e.selection
                scanComplete = e.scanComplete
            }
        }
        .onDisappear {
            guard scanComplete, completion == nil, cleaning == nil else {
                if isScanning { reset() }
                appState.scanResultsStore.clear(.largeOldFiles)
                return
            }
            appState.scanResultsStore.save(
                results: results,
                selection: selectedItems,
                scanComplete: scanComplete,
                for: .largeOldFiles
            )
        }
    }

    private func scan() {
        guard !isScanning, cleaning == nil else { return }
        reset()
        isScanning = true
        scanTask = Task {
            let found = await LargeOldFilesModule().scan()
            guard !Task.isCancelled else { return }
            results = found
            scanTask = nil
            isScanning = false
            scanComplete = true
        }
    }

    private func clean() {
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
            if result.removedCount > 0 { appState.localTrashRevision &+= 1 }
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
        appState.scanResultsStore.clear(.largeOldFiles)
        results = []; selectedItems = []; completion = nil; cleaning = nil; cleanTask = nil; scanComplete = false
    }
}
