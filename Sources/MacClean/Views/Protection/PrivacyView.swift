import SwiftUI
import MacCleanKit

struct PrivacyView: View {
    @Environment(AppState.self) private var appState
    @State private var results: [ScanResult] = []
    @State private var selectedItems: Set<URL> = []
    @State private var isScanning = false
    @State private var scanTask: Task<Void, Never>?
    @State private var scanComplete = false
    @State private var completion: CleanSummary?
    @State private var cleaning: CleaningEngine.Progress?
    @State private var cleanTask: Task<Void, Never>?
    @State private var timeFilter: PrivacyModule.TimeFilter = .allTime

    var body: some View {
        VStack(spacing: 0) {
            ModuleContainerView(
                title: L10n.tr("隐私清理", "Privacy", "Конфиденциальность"),
                subtitle: L10n.tr("检查浏览器缓存、Safari 历史记录和系统最近使用记录", "Review browser caches, Safari history and recent items", "Проверка кэша браузеров, истории Safari и недавних объектов"),
                theme: .protection,
                emptyMessage: L10n.tr("未发现隐私痕迹", "No privacy traces found", "Следы активности не найдены"),
                results: results,
                selectedItems: $selectedItems,
                isScanning: isScanning,
                scanPhase: L10n.tr("正在扫描浏览器与系统使用记录…", "Checking browser and system history…", "Проверка истории браузеров и системы…"),
                scanComplete: scanComplete,
                completion: completion,
                cleaning: cleaning,
                onScan: scan,
                onCancelScan: reset,
                onClean: clean,
                onCancelClean: { cleanTask?.cancel() },
                onReset: reset
            )

            if !isScanning && !scanComplete && cleaning == nil && completion == nil && results.isEmpty {
                let label = L10n.tr("文件修改时间", "Files modified", "Дата изменения")
                ProtectionScope(
                    symbol: "calendar", title: label,
                    detail: L10n.tr(
                        "按文件修改时间筛选。清理历史数据库会移除其中所有记录，包括更早的记录。",
                        "Filters by file modification date. Removing a history database also removes older records inside it.",
                        "Фильтр учитывает дату изменения файла. При удалении базы истории удаляются и старые записи в ней."
                    )
                ) {
                    Picker(label, selection: $timeFilter) {
                        Text(L10n.tr("不限时间", "Any time", "За всё время")).tag(PrivacyModule.TimeFilter.allTime)
                        Text(L10n.tr("最近 24 小时", "Past 24 hours", "За 24 часа")).tag(PrivacyModule.TimeFilter.today)
                        Text(L10n.tr("最近 7 天", "Past 7 days", "За 7 дней")).tag(PrivacyModule.TimeFilter.lastWeek)
                        Text(L10n.tr("最近 30 天", "Past 30 days", "За 30 дней")).tag(PrivacyModule.TimeFilter.lastMonth)
                        Text(L10n.tr("最近 365 天", "Past 365 days", "За 365 дней")).tag(PrivacyModule.TimeFilter.lastYear)
                    }
                    .labelsHidden()
                    .fixedSize()
                }
            }
        }
        .onAppear {
            if let e = appState.scanResultsStore.entry(for: .privacy) {
                results = e.results
                selectedItems = e.selection
                scanComplete = e.scanComplete
            }
        }
        .onDisappear {
            guard scanComplete, completion == nil, cleaning == nil else {
                if isScanning { reset() }
                appState.scanResultsStore.clear(.privacy)
                return
            }
            appState.scanResultsStore.save(
                results: results,
                selection: selectedItems,
                scanComplete: scanComplete,
                for: .privacy
            )
        }
    }

    private func scan() {
        guard !isScanning, cleaning == nil else { return }
        reset()
        isScanning = true
        scanTask = Task {
            let found = await PrivacyModule(timeFilter: timeFilter).scan()
            guard !Task.isCancelled else { return }
            results = found
            selectedItems = found.preselectedURLs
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
        appState.scanResultsStore.clear(.privacy)
        results = []; selectedItems = []; completion = nil; cleaning = nil; cleanTask = nil; scanComplete = false
    }
}
