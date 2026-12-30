import SwiftUI
import MacCleanKit

struct SmartScanView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.moduleIsSelected) private var visible
    private var motion = TaskMotion()
    @State private var scanState: SmartScanState = .idle
    @State private var showScanCancellation = false
    @State private var stoppingCleanup = false
    @State private var plan = SmartScanPlan(results: [])
    @State private var scope = SmartScanPlan.Scope.all
    @State private var selection = SmartScanPlan.Selection()
    @State private var askForSupport = false
    @State private var showCleanConfirm = false
    @State private var showActivityLog = false
    @State private var cleanTask: Task<Void, Never>?
    @State private var cleanupID: UUID?
    /// Watches `ScanCoordinator` while a Smart Scan runs. Cancelled by
    /// `cancelScan()` so we stop polling and return to idle promptly (#3).
    @State private var scanWatchTask: Task<Void, Never>?

    enum SmartScanState {
        case idle
        case scanning(step: Int?, filesFound: Int, sizeFound: UInt64)
        case analyzing(filesFound: Int, sizeFound: UInt64)
        case results([ModuleScanResult])
        case empty
        case failed(String)
        case cleaning(progress: CleaningEngine.Progress?)
        case done(summary: CleanSummary, skipped: Int, breakdown: [SmartScanCleanup.RecentlyCleanedRow])

        // Progress updates must not restart the page's entrance animation.
        enum Stage { case idle, scanning, analyzing, results, empty, failed, cleaning, done }

        var stage: Stage {
            switch self {
            case .idle: .idle
            case .scanning: .scanning
            case .analyzing: .analyzing
            case .results: .results
            case .empty: .empty
            case .failed: .failed
            case .cleaning: .cleaning
            case .done: .done
            }
        }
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

    var body: some View {
        ZStack {
            switch scanState {
            case .idle:
                idleView
            case .scanning(let step, let files, let size):
                scanningView(step: step, filesFound: files, sizeFound: size)
            case .analyzing(let files, let size):
                scanningView(step: Self.checks.count, filesFound: files, sizeFound: size, analyzing: true)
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
        .taskStage(scanState.stage)
        .sheet(isPresented: $showActivityLog) { LogViewerView() }
        .respondsToModuleShortcuts(
            onScan: startScan,
            onClean: requestCleanup,
            canScan: canStartScan,
            canClean: canCleanSelection
        )
    }

    // MARK: - Idle

    private var idleView: some View {
        StorageHome(startScan: startScan)
            .overlay(alignment: .bottom) {
                if showScanCancellation && visible {
                    Label(L10n.tr("操作已取消", "Operation cancelled"), systemImage: "stop.circle")
                        .font(.callout.weight(.medium))
                        .padding(.horizontal, 14).padding(.vertical, 9)
                        .background(.regularMaterial, in: Capsule())
                        .padding(.bottom, 14)
                        .allowsHitTesting(false)
                        .task {
                            do { try await Task.sleep(for: .seconds(2)) } catch { return }
                            showScanCancellation = false
                        }
                        .onDisappear { showScanCancellation = false }
                }
            }
    }

    // MARK: - Scanning

    private func scanningView(step: Int?, filesFound: Int, sizeFound: UInt64, analyzing: Bool = false) -> some View {
        let checks = Self.checks
        let completed = step ?? 0
        return VStack(spacing: 16) {
            ToolHeadingLayout(spacing: 12) {
                ToolHeader(item: .smartScan, subtitle: step == nil
                    ? L10n.tr("正在准备扫描…", "Preparing scan…")
                    : L10n.format("已完成 \(completed) / \(checks.count) 项检查", "Completed \(completed) of \(checks.count) checks"))
                cancelButton(action: cancelScan)
            }
            GeometryReader { bounds in
                let wide = bounds.size.width >= 705 && bounds.size.height >= 330
                let layout = wide ? AnyLayout(HStackLayout(spacing: 18)) : AnyLayout(VStackLayout(spacing: 14))
                FitOrScroll {
                    layout {
                        scanOverview(checks: checks, step: step, files: filesFound, size: sizeFound,
                                     analyzing: analyzing, wide: wide)
                        VStack(spacing: 4) {
                            ForEach(checks.indices, id: \.self) { index in
                                checkRow(checks[index], active: step == index, finished: index < completed, wide: wide)
                            }
                        }
                        .padding(wide ? 12 : 9)
                        .toolSurface()
                    }
                    .frame(maxWidth: 920)
                    .padding(.vertical, 6)
                }
            }
        }
        .padding(.horizontal, 22).padding(.vertical, 18)
    }

    private func scanOverview(checks: [(item: SidebarItem, name: String)], step: Int?, files: Int,
                              size: UInt64, analyzing: Bool, wide: Bool) -> some View {
        let current = step.flatMap { checks.indices.contains($0) ? checks[$0] : nil }
        let progress = step.map { Double($0) / Double(checks.count) }
        let metrics = wide ? AnyLayout(VStackLayout(spacing: 3)) : AnyLayout(HStackLayout(spacing: 16))
        return VStack(spacing: 12) {
            if wide {
                ScanArtwork(item: current?.item ?? .smartScan)
                    .frame(height: 132)
                    .taskStage(current?.item)
            }
            if analyzing {
                HStack(spacing: 9) {
                    TaskSpinner(size: 15).accessibilityHidden(true)
                    Text(L10n.tr("检查结果", "Check results") + " · " + L10n.tr("处理中…", "Processing…"))
                }
            } else if let current {
                Text(current.name).taskStage(current.item)
            }
            TaskTrack(progress: analyzing ? nil : progress)
                .accessibilityLabel(analyzing ? L10n.tr("检查结果", "Check results")
                                              : L10n.tr("已完成的检查", "Completed checks"))
            metrics {
                Text(L10n.tr("已发现", "Found") + " " + CleanupStrings.itemCount(files))
                    .foregroundStyle(Color.managerMuted)
                    .contentTransition(motion.active ? .numericText(value: Double(files)) : .identity)
                    .animation(motion.active ? .easeOut(duration: 0.2) : nil, value: files)
                Text(FileSizeFormatter.format(size))
                    .font(.system(size: wide ? 24 : 17, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.managerAccent)
                    .contentTransition(motion.active ? .numericText(value: Double(size)) : .identity)
                    .animation(motion.active ? .easeOut(duration: 0.2) : nil, value: size)
            }
            .monospacedDigit()
            .accessibilityElement(children: .combine)
        }
        .multilineTextAlignment(.center)
        .font(.system(size: 14, weight: .semibold))
        .padding(wide ? 20 : 16)
        .frame(width: wide ? 268 : nil)
        .frame(minHeight: wide ? 300 : nil)
        .toolSurface()
    }

    private func checkRow(_ check: (item: SidebarItem, name: String), active: Bool, finished: Bool, wide: Bool) -> some View {
        HStack(spacing: 10) {
            ToolGlyph(item: check.item, size: 32)
            Text(check.name)
                .font(.system(size: 14, weight: active ? .semibold : .medium))
                .foregroundStyle(active ? Color.managerAccent : (finished ? Color.primary : .managerMuted))
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            if active {
                Text(L10n.tr("扫描中", "Scanning"))
                TaskSpinner(size: 15).accessibilityHidden(true)
            } else if finished {
                Text(L10n.tr("已完成", "Completed"))
                ManagerSymbol("checkmark.circle.fill").foregroundStyle(.green).accessibilityHidden(true)
            } else {
                Text(L10n.tr("等待中", "Waiting"))
                Image(systemName: "circle").accessibilityHidden(true)
            }
        }
        .font(.callout)
        .foregroundStyle(active ? Color.managerAccent : .managerMuted)
        .padding(.horizontal, 10)
        .padding(.vertical, wide ? 10 : 6)
        .background {
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Color.managerAccent.opacity(active ? 0.1 : 0))
                .animation(motion.active ? .easeOut(duration: 0.18) : nil, value: active)
        }
        .accessibilityElement(children: .combine)
    }

    private func cancelButton(action: @escaping () -> Void) -> some View {
        Button(L10n.tr("取消", "Cancel", "Отмена"), action: action)
            .buttonStyle(ToolActionStyle(.secondary))
            .fixedSize()
            .keyboardShortcut(visible ? .cancelAction : nil)
    }

    // MARK: - Results

    private var scanAgain: some View {
        Button(action: startScan) {
            Label(L10n.tr("重新扫描", "Scan again", "Повторить сканирование"), managerSymbol: "arrow.clockwise")
        }
        .buttonStyle(ToolActionStyle(.secondary))
        .fixedSize()
    }

    private var canCleanSelection: Bool {
        scanState.stage == .results && !selection.urls.isEmpty && !selection.hasHiddenItems(in: scope)
    }

    private var resultsView: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                ToolHeader(item: .smartScan, subtitle: L10n.tr("扫描完成", "Scan complete") + " · " + plan[.all].detail)
                ViewThatFits(in: .horizontal) {
                    HStack {
                        scanAgain
                        Button(L10n.tr("返回首页", "Home", "На главную"), action: resetScan)
                            .buttonStyle(ToolActionStyle(.secondary))
                    }.fixedSize()
                    HStack {
                        scanAgain.labelStyle(.iconOnly).help(L10n.tr("重新扫描", "Scan again", "Повторить сканирование"))
                        Button(action: resetScan) {
                            Label(L10n.tr("返回首页", "Home", "На главную"), managerSymbol: "house")
                        }
                        .labelStyle(.iconOnly)
                        .buttonStyle(ToolActionStyle(.secondary))
                        .help(L10n.tr("返回首页", "Home", "На главную"))
                    }
                }
            }

            SmartScanScopeBar(plan: plan, scope: $scope, selection: $selection)
            FileListView(results: plan[scope].results, selectedItems: Binding(
                get: { selection.urls },
                set: { selection = plan.selection(for: $0) }
            ))
            // Never leave rows or click targets from the previous scope while
            // FileListView asynchronously sorts the newly visible categories.
            .id(scope)
            .frame(maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 13))
            .toolSurface()

            if selection.hasHiddenItems(in: scope) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(CleanupStrings.selectionSummary(selected: selection.urls.count, total: plan[.all].count))
                            .font(.callout.weight(.medium))
                        Text(L10n.tr("部分已选项未显示，请先查看全部。", "Some selected items are hidden. Show all before cleaning."))
                            .font(.caption)
                            .foregroundStyle(Color.managerMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 4)
                    Button(L10n.tr("查看全部", "Show all")) { scope = .all }
                        .buttonStyle(ToolActionStyle(.secondary))
                        .fixedSize()
                }
            } else {
                CleanupActionBar(
                    selectedCount: selection.urls.count,
                    totalCount: plan[scope].count,
                    selectedSize: selection.bytes,
                    action: requestCleanup
                )
            }
        }
        .alert(CleanupStrings.confirmationTitle(count: selection.urls.count), isPresented: $showCleanConfirm) {
            Button(L10n.tr("取消", "Cancel", "Отмена"), role: .cancel) { }
            Button(L10n.tr("清理", "Clean", "Очистить"), role: .destructive) { runCleanup() }
        } message: {
            Text(confirmationMessage)
        }
        .padding(.horizontal, 22).padding(.vertical, 18)
    }

    private var confirmationMessage: String {
        guard showCleanConfirm else { return "" }
        let categories = CleanupSelectionPolicy.selectedCategories(in: plan[.all].results, selection: selection.urls)
        let message = cleanupConfirmationMessage(for: categories)
        guard selection.reviewCount > 0 else { return message }
        let review = SmartScanPlan.Scope.review.title + " · " + CleanupStrings.itemCount(selection.reviewCount)
        return review + "\n\n" + message
    }

    // MARK: - Empty / Done / Cleaning

    private func scanMessage(error: String?) -> some View {
        FitOrScroll {
            VStack(spacing: 14) {
                TaskResultMark(systemName: error == nil ? "checkmark" : "exclamationmark.triangle.fill",
                               tint: error == nil ? Color.managerAccent : .orange, size: 62)
                Text(error == nil ? L10n.tr("本次未发现可清理项目", "No items to clean")
                                  : L10n.tr("扫描失败", "Scan failed"))
                    .font(.title2.bold())
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                Text(error ?? L10n.tr("扫描结果仅覆盖可访问且未排除的位置。", "Results cover accessible locations outside your exclusions."))
                    .foregroundStyle(Color.managerMuted)
                    .multilineTextAlignment(.center)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                resultActions(returnTitle: L10n.tr("返回首页", "Home", "На главную"))
            }
            .padding(28)
            .frame(maxWidth: 480)
            .toolSurface()
            .padding(20)
        }
    }

    private func resultActions(returnTitle: String) -> some View {
        let home = Button(returnTitle, action: resetScan)
            .buttonStyle(ToolActionStyle(.primary))
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                scanAgain
                home
            }.fixedSize()
            VStack(spacing: 10) {
                scanAgain
                home
            }
        }
    }

    private func cleaningView(progress: CleaningEngine.Progress?) -> some View {
        let phase = stoppingCleanup ? L10n.tr("正在停止清理…", "Stopping cleanup…")
                                    : L10n.tr("正在清理所选项目…", "Cleaning selected items…")
        // CleanActions reports separate groups for Trash and permanent deletion.
        // Never present the end of a group as completion of the entire cleanup.
        let group = progress.flatMap { $0.totalItems > 0 ? $0 : nil }
        let fraction = group.flatMap { $0.processedItems < $0.totalItems ? $0.fraction : nil }
        let detail = group.map { group in
            L10n.format("当前组 \(group.processedItems) / \(group.totalItems) 项",
                        "Current group · \(group.processedItems) / \(group.totalItems)")
        }
        return FitOrScroll {
            VStack(spacing: 18) {
                TaskActivity(phase, detail: detail, progress: stoppingCleanup ? nil : fraction)
                if let group {
                    HStack {
                        Text(L10n.tr("已清理", "Cleaned") + " " + CleanupStrings.itemCount(group.removedSoFar))
                        Spacer(minLength: 8)
                        Text(FileSizeFormatter.format(group.freedBytesSoFar))
                            .foregroundStyle(Color.managerAccent)
                    }
                    .font(.callout.weight(.semibold)).monospacedDigit()
                    .accessibilityElement(children: .combine)
                }
                Text(L10n.tr("取消后会先完成当前一组。", "Cancelling finishes the current group first.", "При отмене текущая группа сначала завершится."))
                    .font(.callout)
                    .foregroundStyle(Color.managerMuted)
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.center)
                cancelButton(action: stopCleanup).disabled(stoppingCleanup)
            }
            .padding(28)
            .frame(maxWidth: 480)
            .toolSurface()
            .padding(20)
        }
    }

    /// Scrolls when taller than the window (support card on a small window)
    /// instead of overflowing the pane.
    private func doneView(summary: CleanSummary, skipped: Int, breakdown: [SmartScanCleanup.RecentlyCleanedRow]) -> some View {
        FitOrScroll { doneContent(summary: summary, skipped: skipped, breakdown: breakdown) }
    }

    private func cleanupOutcome(_ summary: CleanSummary, hasIssues: Bool) -> String {
        if summary.wasCancelled { return L10n.tr("清理已停止", "Cleanup stopped", "Очистка остановлена") }
        if hasIssues {
            if summary.removedCount == 0 { return L10n.tr("未能完成", "Could not complete") }
            return L10n.tr("部分项目未能清理", "Some items could not be cleaned", "Часть объектов не удалось очистить")
        }
        return L10n.tr("清理完成", "Cleanup finished", "Очистка завершена")
    }

    private func doneContent(summary: CleanSummary, skipped: Int, breakdown: [SmartScanCleanup.RecentlyCleanedRow]) -> some View {
        let hasIssues = summary.errorCount > 0 || skipped > 0
        return VStack(spacing: 20) {
            Spacer()
            TaskResultMark(systemName: summary.wasCancelled ? "stop.fill" : (hasIssues ? "exclamationmark.triangle.fill" : "checkmark"),
                           tint: hasIssues || summary.wasCancelled ? Color.orange : Color.managerAccent, size: 64)
            Text(cleanupOutcome(summary, hasIssues: hasIssues))
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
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
                            ManagerSymbol("checkmark.circle.fill")
                                .font(.system(size: 14))
                                .foregroundStyle(.green)
                            Text(row.moduleName)
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(.primary)
                                .fixedSize(horizontal: false, vertical: true)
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
            resultActions(returnTitle: L10n.tr("完成", "Done", "Готово"))
            Spacer()
        }
        .padding(.horizontal, 24).padding(.vertical, 16)
    }

    private func recentlyCleanedDetail(_ row: SmartScanCleanup.RecentlyCleanedRow) -> String {
        // The engine measures directories recursively at cleanup time, while
        // scan metadata may contain only the directory entry's size. Keep the
        // factual total above; don't present stale per-module scan estimates
        // as a breakdown of that total.
        return CleanupStrings.itemCount(row.itemCount)
    }

    private func resetScan() {
        guard scanState.stage != .cleaning else { return }
        cleanTask = nil
        cleanupID = nil
        scanWatchTask?.cancel()
        scanWatchTask = nil
        scope = .all
        selection = .init()
        plan = SmartScanPlan(results: [])
        askForSupport = false
        stoppingCleanup = false
        showCleanConfirm = false
        showScanCancellation = false
        scanState = .idle
    }

    private func cancelScan() {
        guard scanState.stage == .scanning || scanState.stage == .analyzing else { return }
        if scanState.stage == .scanning { appState.scanCoordinator.cancel() }
        resetScan()
        showScanCancellation = true
    }

    // MARK: - Actions

    private var canStartScan: Bool {
        switch scanState {
        case .idle, .empty, .failed, .done, .results: !showCleanConfirm && !showActivityLog
        case .scanning, .analyzing, .cleaning: false
        }
    }

    private func startScan() {
        guard canStartScan else { return }
        resetScan()
        let checks = Self.checks
        scanState = .scanning(step: nil, filesFound: 0, sizeFound: 0)
        appState.scanCoordinator.scanAll()
        scanWatchTask = Task {
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(80)) } catch { return }
                guard !Task.isCancelled else { return }
                switch appState.scanCoordinator.state {
                case .scanning(_, let module, let files, let size):
                    // A poll can span several modules. Never attribute the aggregate
                    // delta to one module or include no-op adapters in the denominator.
                    guard let step = checks.firstIndex(where: { $0.name == module }) else { continue }
                    if case .scanning(step, files, size) = scanState { continue }
                    scanState = .scanning(step: step, filesFound: files, sizeFound: size)
                case .completed(let results):
                    scanState = .analyzing(filesFound: appState.scanCoordinator.filesScanned,
                                           sizeFound: appState.scanCoordinator.totalSizeFound)
                    let snapshot = await Task.detached(priority: .userInitiated) {
                        SmartScanPlan(results: SmartScanCleanup.allResults(from: results))
                    }.value
                    guard !Task.isCancelled else { return }
                    scanWatchTask = nil
                    plan = snapshot
                    selection = snapshot.recommendation
                    scanState = snapshot[.all].count == 0 ? .empty : .results(results)
                    return
                case .failed(let error):
                    scanWatchTask = nil
                    scanState = .failed(error.localizedDescription)
                    return
                case .idle:
                    resetScan()
                    return
                }
            }
        }
    }

    private func requestCleanup() {
        guard canCleanSelection, !showCleanConfirm else { return }
        showCleanConfirm = true
    }

    private func stopCleanup() {
        guard scanState.stage == .cleaning, !stoppingCleanup else { return }
        stoppingCleanup = true
        cleanTask?.cancel()
    }

    private func runCleanup() {
        // Snapshot the inputs up-front so the background task can't observe
        // later selection or scan-state mutations.
        guard case .results(let modules) = scanState, canCleanSelection else { return }
        let results = plan[.all].results
        let selection = self.selection.urls
        let id = UUID()
        cleanupID = id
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
                    if cleanupID == id, case .cleaning = scanState {
                        scanState = .cleaning(progress: p)
                    }
                } }
            )
            cleanupID = nil
            cleanTask = nil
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
