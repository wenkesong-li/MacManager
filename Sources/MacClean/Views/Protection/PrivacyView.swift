import SwiftUI
import MacCleanKit

struct PrivacyView: View {
    @Environment(AppState.self) private var appState
    @State private var results: [ScanResult] = []
    @State private var selectedItems: Set<URL> = []
    @State private var isScanning = false
    @State private var scanProgress: Double = 0
    @State private var scanPhase = ""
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
                scanProgress: scanProgress,
                scanPhase: scanPhase,
                scanComplete: scanComplete,
                completion: completion,
                cleaning: cleaning,
                onScan: scan,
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
            appState.scanResultsStore.save(
                results: results,
                selection: selectedItems,
                scanComplete: scanComplete,
                for: .privacy
            )
        }
    }

    private func scan() {
        isScanning = true
        scanComplete = false
        scanProgress = 0
        results = []
        selectedItems = []
        Task {
            let scanStart = Date()

            scanPhase = L10n.tr("正在扫描 Safari 数据...", "Scanning Safari data...", "Сканирование данных Safari...")
            scanProgress = 0.15
            try? await Task.sleep(for: .milliseconds(400))

            scanPhase = L10n.tr("正在扫描 Chrome 数据...", "Scanning Chrome data...", "Сканирование данных Chrome...")
            scanProgress = 0.35

            let module = PrivacyModule(timeFilter: timeFilter)
            async let scanTask = module.scan()

            try? await Task.sleep(for: .milliseconds(400))
            scanPhase = L10n.tr("正在扫描 Firefox 数据...", "Scanning Firefox data...", "Сканирование данных Firefox...")
            scanProgress = 0.55

            try? await Task.sleep(for: .milliseconds(400))
            scanPhase = L10n.tr("正在检查系统痕迹...", "Checking system traces...", "Проверка системных следов...")
            scanProgress = 0.75

            results = await scanTask

            scanPhase = L10n.tr("正在分析结果...", "Analyzing results...", "Анализ результатов...")
            scanProgress = 0.9

            let elapsed = Date().timeIntervalSince(scanStart)
            if elapsed < 2.0 {
                try? await Task.sleep(for: .milliseconds(Int((2.0 - elapsed) * 1000)))
            }
            scanProgress = 1.0

            for r in results { selectedItems.formUnion(r.items.map(\.url)) }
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
                    Task { @MainActor in cleaning = progress }
                }
            )
            cleaning = nil
            completion = CleanSummary(
                selectedCount: preCleanSelectedCount,
                removedCount: result.removedCount,
                freedBytes: result.freedBytes,
                errorMessages: result.errors.map(\.error)
            )
        }
    }

    private func reset() {
        results = []; selectedItems = []; completion = nil; cleaning = nil; cleanTask = nil; scanComplete = false
    }
}
