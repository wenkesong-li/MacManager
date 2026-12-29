import SwiftUI
import MacCleanKit

struct SmartScanView: View {
    @Environment(AppState.self) private var appState
    @State private var scanState: SmartScanState = .idle
    @State private var stoppingCleanup = false
    @State private var selectedItems: Set<URL> = []
    @State private var cleanResults: [ScanResult] = []
    @State private var askForSupport = false
    @State private var showCleanConfirm = false
    @State private var showActivityLog = false
    @State private var cleanTask: Task<Void, Never>?
    /// Watches `ScanCoordinator` while a Smart Scan runs. Cancelled by
    /// `cancelScan()` so we stop polling and return to idle promptly (#3).
    @State private var scanWatchTask: Task<Void, Never>?
    /// Cached selected-size total + a url -> size index backing it, so the
    /// footer reads an O(1) value instead of an O(all-items) sum on every body
    /// pass (the sidebar-switch beachball on large Smart Scans).
    @State private var selectedCleanSize: UInt64 = 0
    @State private var cleanSizeIndex: [URL: UInt64] = [:]

    enum SmartScanState {
        case idle
        case scanning(step: Int?, filesFound: Int, sizeFound: UInt64)
        case results([ModuleScanResult])
        case empty
        case failed(String)
        case cleaning(progress: CleaningEngine.Progress?)
        case done(summary: CleanSummary, skipped: Int, breakdown: [SmartScanCleanup.RecentlyCleanedRow])
    }

    /// In AppState registration order. The four app and performance adapters
    /// return [] without scanning, and heavy file modules are opt-in only.
    private static var checks: [(item: SidebarItem, name: String)] {
        [
            (.systemJunk, L10n.tr("系统垃圾", "System Junk", "Системный мусор")),
            (.mailAttachments, L10n.tr("邮件附件", "Mail Attachments", "Почтовые вложения")),
            (.trashBins, L10n.tr("废纸篓", "Trash Bins", "Корзины")),
            (.malwareRemoval, L10n.tr("恶意软件清理", "Malware Removal", "Удаление угроз")),
            (.privacy, L10n.tr("隐私清理", "Privacy", "Конфиденциальность"))
        ]
    }

    @State private var totalCleanSize: UInt64 = 0

    var body: some View {
        Group {
            switch scanState {
            case .idle:
                idleView
            case .scanning(let step, let files, let size):
                scanningView(step: step, filesFound: files, sizeFound: size)
            case .results:
                resultsView
            case .empty:
                scanMessage(error: nil)
            case .failed(let error):
                scanMessage(error: error)
            case .cleaning(let progress):
                cleaningView(progress: progress)
            case .done(let summary, let skipped, let breakdown):
                doneView(summary: summary, skipped: skipped, breakdown: breakdown)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .sheet(isPresented: $showActivityLog) { LogViewerView() }
        // Recompute the selected-size total only when the results or selection
        // actually change, NOT on every body pass. The footer reads
        // `selectedCleanSize`, and SwiftUI re-evaluates this body during the
        // layout pass on every sidebar switch; recomputing an O(all-items) sum
        // (with a FileItem copy per item) there froze the switch for seconds on
        // a large Smart Scan (confirmed by a main-thread sample).
        .onChange(of: cleanResultsSignature, initial: true) { _, _ in
            rebuildCleanSizeIndex()
            recomputeSelectedCleanSize()
        }
        .onChange(of: selectedItems) { _, _ in
            recomputeSelectedCleanSize()
        }
        .respondsToModuleShortcuts(
            onScan: startScan,
            onClean: { showCleanConfirm = true },
            canScan: {
                switch scanState {
                case .idle, .empty, .failed, .done, .results: !showCleanConfirm
                case .scanning, .cleaning: false
                }
            }(),
            canClean: {
                if case .results = scanState { return !selectedItems.isEmpty }
                return false
            }()
        )
    }

    // MARK: - Idle

    private var idleView: some View {
        StorageHome(startScan: startScan)
    }

    // MARK: - Scanning

    private func scanningView(step: Int?, filesFound: Int, sizeFound: UInt64) -> some View {
        let checks = Self.checks
        let completed = step ?? 0
        return VStack(spacing: 16) {
            HStack(spacing: 12) {
                ToolHeader(item: .smartScan, subtitle: step == nil
                    ? L10n.tr("正在准备扫描…", "Preparing scan…")
                    : L10n.tr("已完成 \(completed) / \(checks.count) 项检查", "Completed \(completed) of \(checks.count) checks"))
                Button(L10n.tr("取消", "Cancel", "Отмена")) { cancelScan() }
                    .buttonStyle(ToolActionStyle(.secondary))
            }
            VStack(spacing: 12) {
                HStack {
                    Text(L10n.tr("已发现", "Found"))
                        .foregroundStyle(Color.managerMuted)
                    Spacer()
                    Text(CleanupStrings.itemCount(filesFound))
                    Text("·").foregroundStyle(Color.managerMuted)
                    Text(FileSizeFormatter.format(sizeFound))
                        .foregroundStyle(Color.managerAccent)
                }
                .font(.system(size: 14, weight: .semibold)).monospacedDigit()
                ProgressView(value: Double(completed), total: Double(checks.count))
                    .tint(Color.managerAccent)
                    .accessibilityLabel(L10n.tr("已完成的检查", "Completed checks"))
            }
            .padding(16)
            .toolSurface()
            DirectionalScrollView {
                VStack(spacing: 4) {
                    ForEach(checks.indices, id: \.self) { index in
                        checkRow(checks[index], active: step == index, finished: index < completed)
                    }
                }
                .padding(10)
                .toolSurface()
            }
        }
        .padding(.horizontal, 22).padding(.vertical, 18)
    }

    private func checkRow(_ check: (item: SidebarItem, name: String), active: Bool, finished: Bool) -> some View {
        HStack(spacing: 10) {
            ToolGlyph(item: check.item, size: 32)
            Text(check.name)
                .font(.system(size: 14, weight: active ? .semibold : .medium))
            Spacer()
            if active {
                Text(L10n.tr("扫描中", "Scanning"))
                ProgressView().controlSize(.small)
            } else if finished {
                Text(L10n.tr("已完成", "Completed"))
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            } else {
                Text(L10n.tr("等待中", "Waiting"))
                Image(systemName: "circle")
            }
        }
        .font(.callout)
        .foregroundStyle(active ? Color.managerAccent : .managerMuted)
        .padding(10)
        .background(active ? Color.managerAccent.opacity(0.08) : Color.clear, in: RoundedRectangle(cornerRadius: 9))
        .accessibilityElement(children: .combine)
    }

    // MARK: - Results

    private var scanAgain: some View {
        Button(action: startScan) {
            Label(L10n.tr("重新扫描", "Scan again", "Повторить сканирование"), systemImage: "arrow.clockwise")
        }
        .buttonStyle(ToolActionStyle(.secondary))
        .fixedSize()
    }

    private var resultsView: some View {
        VStack(spacing: 14) {
            HStack(spacing: 10) {
                ToolHeader(item: .smartScan, subtitle: [
                    L10n.tr("扫描完成", "Scan complete"), CleanupStrings.itemCount(totalCleanItems),
                    FileSizeFormatter.format(totalCleanSize)
                ].joined(separator: " · "))
                scanAgain
                Button(L10n.tr("返回首页", "Home", "На главную"), action: resetScan)
                    .buttonStyle(ToolActionStyle(.secondary))
                    .fixedSize()
            }

            FileListView(results: cleanResults, selectedItems: $selectedItems, showsBulkSelection: true)
                .frame(maxHeight: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 13))
                .toolSurface()

            CleanupActionBar(
                selectedCount: selectedItems.count,
                totalCount: totalCleanItems,
                selectedSize: selectedCleanSize,
                action: { showCleanConfirm = true }
            )
            .alert(CleanupStrings.confirmationTitle(count: selectedItems.count), isPresented: $showCleanConfirm) {
                Button(L10n.tr("取消", "Cancel", "Отмена"), role: .cancel) { }
                Button(L10n.tr("清理", "Clean", "Очистить"), role: .destructive) { runCleanup() }
            } message: {
                Text(cleanupConfirmationMessage(for: CleanupSelectionPolicy.selectedCategories(
                    in: cleanResults, selection: selectedItems)))
            }
        }
        .padding(.horizontal, 22).padding(.vertical, 18)
    }

    /// Total number of cleanable items found (across all categories).
    private var totalCleanItems: Int {
        cleanSizeIndex.count
    }

    /// Include the scan generation so a same-count rescan refreshes sizes.
    private var cleanResultsSignature: String {
        fileListResultsSignature(sort: .default, results: cleanResults)
    }

    /// Rebuild the url -> size lookup so recomputing the selected total is
    /// O(selected) instead of O(all items) with a FileItem copy each pass.
    private func rebuildCleanSizeIndex() {
        var map = [URL: UInt64](minimumCapacity: cleanResults.reduce(0) { $0 + $1.items.count })
        for result in cleanResults {
            for item in result.items { map[item.url] = item.size }
        }
        cleanSizeIndex = map
        totalCleanSize = map.values.reduce(into: UInt64.zero) { $0.addFileBytes($1) }
    }

    /// Observe the URLs themselves: selecting only safe items may replace a
    /// selection with different URLs but the same item count.
    private func recomputeSelectedCleanSize() {
        selectedCleanSize = CleanupSelectionPolicy.selectedSize(selectedItems, sizesByURL: cleanSizeIndex)
    }

    // MARK: - Empty / Done / Cleaning

    private func scanMessage(error: String?) -> some View {
        FitOrScroll {
            VStack(spacing: 14) {
                Image(systemName: error == nil ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .font(.system(size: 46))
                    .foregroundStyle(error == nil ? Color.managerAccent : .orange)
                Text(error == nil ? L10n.tr("本次未发现可清理项目", "No items to clean")
                                  : L10n.tr("扫描失败", "Scan failed"))
                    .font(.title2.bold())
                Text(error ?? L10n.tr("扫描结果仅覆盖可访问且未排除的位置。", "Results cover accessible locations outside your exclusions."))
                    .foregroundStyle(Color.managerMuted)
                    .multilineTextAlignment(.center)
                    .textSelection(.enabled)
                HStack(spacing: 10) {
                    scanAgain
                    Button(L10n.tr("返回首页", "Home", "На главную"), action: resetScan)
                        .buttonStyle(ToolActionStyle(.primary))
                }
            }
            .padding(28)
            .frame(maxWidth: 480)
            .toolSurface()
            .padding(20)
        }
    }

    private func cleaningView(progress: CleaningEngine.Progress?) -> some View {
        let phase = stoppingCleanup ? L10n.tr("正在停止清理…", "Stopping cleanup…")
                                    : L10n.tr("正在清理所选项目…", "Cleaning selected items…")
        return VStack(spacing: 18) {
            // CleanActions reports independent groups for Trash and permanent deletion.
            if let progress, progress.totalItems > 0 {
                ScanProgressRing(progress: progress.fraction, phase: phase,
                    detail: L10n.tr("当前组 \(progress.processedItems) / \(progress.totalItems) 项",
                                    "Current group · \(progress.processedItems) / \(progress.totalItems)"))
            } else {
                ProgressView(phase)
            }
            Button(L10n.tr("取消", "Cancel", "Отмена")) {
                stoppingCleanup = true
                cleanTask?.cancel()
            }
            .buttonStyle(ToolActionStyle(.secondary))
            .disabled(stoppingCleanup)
            Text(L10n.tr("取消后会先完成当前一组。", "Cancelling finishes the current group first.", "При отмене текущая группа сначала завершится."))
                .font(.callout)
                .foregroundStyle(Color.managerMuted)
        }
        .padding(28)
        .frame(maxWidth: 480)
        .toolSurface()
        .padding(20)
    }

    /// Scrolls when taller than the window (support card on a small window)
    /// instead of overflowing the pane.
    private func doneView(summary: CleanSummary, skipped: Int, breakdown: [SmartScanCleanup.RecentlyCleanedRow]) -> some View {
        FitOrScroll { doneContent(summary: summary, skipped: skipped, breakdown: breakdown) }
    }

    private func doneContent(summary: CleanSummary, skipped: Int, breakdown: [SmartScanCleanup.RecentlyCleanedRow]) -> some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: summary.wasCancelled ? "pause.circle.fill" : (summary.errorCount > 0 || skipped > 0 ? "exclamationmark.triangle.fill" : "checkmark.circle.fill"))
                .font(.system(size: 52))
                .foregroundStyle(summary.errorCount > 0 || skipped > 0 || summary.wasCancelled ? Color.orange : Color.managerAccent)
            Text(summary.wasCancelled
                 ? L10n.tr("清理已停止", "Cleanup stopped", "Очистка остановлена")
                 : (summary.errorCount > 0 || skipped > 0
                    ? L10n.tr("部分项目未能清理", "Some items could not be cleaned", "Часть объектов не удалось очистить")
                    : L10n.tr("清理完成", "Cleanup finished", "Очистка завершена")))
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(.primary)
            SizeDisplay(size: summary.freedBytes, label: L10n.tr("已处理", "processed", "обработано"))
                .foregroundStyle(.primary)

            HStack(spacing: 14) {
                Text(L10n.tr("已选择", "Selected") + " " + CleanupStrings.itemCount(summary.selectedCount))
                Text(L10n.tr("已清理", "Cleaned") + " " + CleanupStrings.itemCount(summary.removedCount))
                if skipped > 0 {
                    Text(L10n.tr("已跳过", "Skipped") + " " + CleanupStrings.itemCount(skipped))
                        .foregroundStyle(.orange)
                }
            }
            .font(.callout).monospacedDigit().foregroundStyle(Color.managerMuted)

            if !breakdown.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text(L10n.tr("最近清理", "Recently cleaned", "Недавно очищено"))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.primary.opacity(0.55))
                        .textCase(.uppercase)
                    ForEach(breakdown, id: \.moduleID) { row in
                        HStack(spacing: 10) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 14))
                                .foregroundStyle(.green)
                            Text(row.moduleName)
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Spacer(minLength: 8)
                            Text(recentlyCleanedDetail(row))
                                .font(.system(size: 13, design: .monospacedUnlessRightToLeft))
                                .foregroundStyle(.primary.opacity(0.7))
                                .multilineTextAlignment(.trailing)
                        }
                    }
                }
                .padding(16)
                .frame(maxWidth: 420)
                .toolSurface()
            }

            if summary.errorCount > 0 {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(summary.topErrorGroups, id: \.message) { group in
                        Text("\(group.count)× \(group.message)")
                            .font(.callout)
                            .textSelection(.enabled)
                    }
                    Button(L10n.tr("查看日志", "View Log", "Журнал")) { showActivityLog = true }
                        .buttonStyle(ToolActionStyle(.secondary))
                }
                .frame(maxWidth: 420, alignment: .leading)
            }
            Text(L10n.tr(
                "以上仅显示已完成的操作。移到废纸篓的项目可从清理历史恢复。请重新扫描以查看剩余或重新生成的文件。",
                "Only completed operations are shown above. Items moved to Trash can be restored from cleanup history. Scan again to review remaining or regenerated files.",
                "Выше показаны только выполненные операции. Объекты в Корзине можно восстановить из истории очистки. Повторите сканирование, чтобы проверить оставшиеся или заново созданные файлы."))
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
            if askForSupport { SupportCard() }
            HStack(spacing: 10) {
                scanAgain
                Button(L10n.tr("完成", "Done", "Готово"), action: resetScan)
                    .buttonStyle(ToolActionStyle(.primary))
            }
            Spacer()
        }
        .padding(.horizontal, 40)
    }

    private func recentlyCleanedDetail(_ row: SmartScanCleanup.RecentlyCleanedRow) -> String {
        // The engine measures directories recursively at cleanup time, while
        // scan metadata may contain only the directory entry's size. Keep the
        // factual total above; don't present stale per-module scan estimates
        // as a breakdown of that total.
        return CleanupStrings.itemCount(row.itemCount)
    }

    private func resetScan() {
        cleanTask?.cancel()
        cleanTask = nil
        scanWatchTask?.cancel()
        scanWatchTask = nil
        selectedItems = []
        cleanResults = []
        askForSupport = false
        stoppingCleanup = false
        showCleanConfirm = false
        scanState = .idle
    }

    private func cancelScan() {
        appState.scanCoordinator.cancel()
        resetScan()
    }

    // MARK: - Actions

    private func startScan() {
        resetScan()
        let checks = Self.checks
        scanState = .scanning(step: nil, filesFound: 0, sizeFound: 0)
        appState.scanCoordinator.scanAll()
        scanWatchTask = Task {
            var lastStep: Int?
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(80)) } catch { return }
                guard !Task.isCancelled else { return }
                switch appState.scanCoordinator.state {
                case .scanning(_, let module, let files, let size):
                    // A poll can span several modules. Never attribute the aggregate
                    // delta to one module or include no-op adapters in the denominator.
                    let step = checks.firstIndex { $0.name == module } ?? checks.count
                    if step != lastStep {
                        lastStep = step
                        scanState = .scanning(step: step, filesFound: files, sizeFound: size)
                    }
                case .completed(let results):
                    cleanResults = SmartScanCleanup.allResults(from: results)
                    selectedItems = SmartScanCleanup.defaultSelection(from: results)
                    scanState = cleanResults.isEmpty ? .empty : .results(results)
                    return
                case .failed(let error):
                    scanState = .failed(error.localizedDescription)
                    return
                case .idle:
                    resetScan()
                    return
                }
            }
        }
    }

    private func runCleanup() {
        // Snapshot the inputs up-front so the background task can't observe
        // later selection or scan-state mutations.
        guard case .results(let modules) = scanState, !selectedItems.isEmpty else { return }
        let results = cleanResults
        let selection = selectedItems
        scanState = .cleaning(progress: nil)
        cleanTask = Task {
            let result = await CleanActions.executeUserClean(
                results: results,
                selectedItems: selection,
                engine: appState.cleaningEngine,
                onProgress: { p in Task { @MainActor in
                    // Ignore late progress that lands after we've left the
                    // cleaning phase (cancel/done), so it can't resurrect
                    // a stale .cleaning state.
                    if case .cleaning = scanState {
                        scanState = .cleaning(progress: p)
                    }
                } }
            )
            if result.removedCount > 0 { appState.localTrashRevision &+= 1 }
            let breakdown = SmartScanCleanup.recentlyCleanedBreakdown(
                from: modules,
                selectedItems: result.removedURLs
            )
            let summary = CleanSummary(
                selectedCount: selection.count,
                removedCount: result.removedCount,
                freedBytes: result.freedBytes,
                errorMessages: result.errors.map(\.error),
                wasCancelled: result.wasCancelled
            )
            askForSupport = !summary.wasCancelled && SupportAskLedger.shared.shouldAsk(for: summary)
            scanState = .done(summary: summary, skipped: result.skippedCount, breakdown: breakdown)
        }
    }
}
