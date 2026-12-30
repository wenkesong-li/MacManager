import SwiftUI
import MacCleanKit

struct ModuleContainerView: View {
    @Environment(AppState.self) private var appState
    let title: String
    let subtitle: String
    let theme: ModuleTheme
    let emptyMessage: String
    let results: [ScanResult]
    @Binding var selectedItems: Set<URL>
    let isScanning: Bool
    let scanProgress: Double?
    let scanPhase: String
    let scanComplete: Bool
    /// `nil` until clean has run. When set, the doneView renders one of
    /// three honest end-states (nothing selected / everything errored /
    /// happy path) instead of an ambiguous "0 bytes cleaned up".
    let completion: CleanSummary?
    /// Active cleanup replaces results with a progress display and cancellation.
    let cleaning: CleaningEngine.Progress?
    /// True when the scan came back empty because a target couldn't be read
    /// (Full Disk Access not granted) rather than because there was nothing
    /// to clean. Drives the "Grant Full Disk Access" empty-state instead of
    /// the misleading "nothing to clean up" one.
    let permissionDenied: Bool
    let onScan: () -> Void
    let onCancelScan: (() -> Void)?
    let onClean: () -> Void
    let onCancelClean: (() -> Void)?
    let onReset: () -> Void
    /// Opens System Settings → Full Disk Access. Required when
    /// `permissionDenied` can be true; the empty-state button calls it.
    let onGrantAccess: (() -> Void)?
    /// When true, the Clean button ALWAYS shows an irreversible
    /// "Empty the Trash?" confirmation, regardless of selection size.
    /// Used only by the Trash Bins module, whose Clean permanently
    /// deletes (it empties ~/.Trash) rather than moving items to the Trash.
    let confirmEmptyTrash: Bool
    /// Optional replacement for the default flat `FileListView` in the results
    /// screen. When provided, the container keeps all of its chrome (selection
    /// header, Clean button + confirmations, cleaning/progress/done states) but
    /// renders this view for the item list instead. The Duplicates module uses
    /// it to show a grouped, keep-the-original layout while reusing everything
    /// else. The closure should read/write the same `selectedItems` binding.
    let resultsContent: (() -> AnyView)?
    /// Overrides the primary action button's label (default "Clean"). The
    /// Duplicates module sets "Consolidate" when in consolidate mode so the
    /// button reflects that it clones rather than deletes.
    let actionLabel: String?

    init(
        title: String,
        subtitle: String,
        theme: ModuleTheme,
        emptyMessage: String = L10n.tr("未找到项目", "No items found", "Ничего не найдено"),
        results: [ScanResult],
        selectedItems: Binding<Set<URL>>,
        isScanning: Bool,
        scanProgress: Double? = nil,
        scanPhase: String = L10n.tr("正在扫描...", "Scanning...", "Сканирование..."),
        scanComplete: Bool = false,
        completion: CleanSummary? = nil,
        cleaning: CleaningEngine.Progress? = nil,
        permissionDenied: Bool = false,
        onScan: @escaping () -> Void,
        onCancelScan: (() -> Void)? = nil,
        onClean: @escaping () -> Void,
        onCancelClean: (() -> Void)? = nil,
        onReset: @escaping () -> Void,
        onGrantAccess: (() -> Void)? = nil,
        confirmEmptyTrash: Bool = false,
        resultsContent: (() -> AnyView)? = nil,
        actionLabel: String? = nil
    ) {
        self.title = title
        self.subtitle = subtitle
        self.theme = theme
        self.emptyMessage = emptyMessage
        self.results = results
        self._selectedItems = selectedItems
        self.isScanning = isScanning
        self.scanProgress = scanProgress
        self.scanPhase = scanPhase
        self.scanComplete = scanComplete
        self.completion = completion
        self.cleaning = cleaning
        self.permissionDenied = permissionDenied
        self.onScan = onScan
        self.onCancelScan = onCancelScan
        self.onClean = onClean
        self.onCancelClean = onCancelClean
        self.onReset = onReset
        self.onGrantAccess = onGrantAccess
        self.confirmEmptyTrash = confirmEmptyTrash
        self.resultsContent = resultsContent
        self.actionLabel = actionLabel
    }

    @State private var showReviewConfirm = false
    @State private var showEmptyTrashConfirm = false
    @State private var showActivityLog = false

    private var totalSelected: UInt64 {
        // Dedupe by URL: a file can appear in two categories (large + old)
        // and Clean trashes it once, so summing per-item would over-report
        // versus what actually gets freed.
        results.selectedSize(selectedItems)
    }

    private var selectedCount: Int {
        selectedItems.count
    }

    private var formattedSelectedSize: String {
        FileSizeFormatter.format(totalSelected)
    }

    var body: some View {
        Group {
            if let completion {
                doneView(summary: completion)
            } else if let cleaning {
                cleaningView(progress: cleaning)
            } else if isScanning {
                scanningView
            } else if !results.isEmpty {
                resultsView
            } else if scanComplete {
                if permissionDenied {
                    permissionDeniedView
                } else {
                    emptyResultsView
                }
            } else {
                idleView
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .respondsToModuleShortcuts(
            onScan: onScan,
            onClean: requestCleanup,
            canScan: cleaning == nil && !isScanning && completion == nil && !confirming,
            canClean: canClean
        )
    }

    /// Renders the error summary on the post-clean screen. Single error
    /// gets the full message; multi-error shows the top-3 groups
    /// ("X items: <message>") sorted by count, so the user immediately
    /// sees what kind of failure dominated rather than a flat count
    /// pointing them at Console.app.
    @ViewBuilder
    private func cleanErrorDetail(for summary: CleanSummary) -> some View {
        if summary.errorCount == 1, let msg = summary.firstErrorMessage {
            Text(msg)
                .font(.system(size: 13))
                .foregroundStyle(.primary.opacity(0.75))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
                .textSelection(.enabled)
        } else if !summary.topErrorGroups.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(summary.topErrorGroups, id: \.message) { group in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("\(group.count.formatted())×")
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.primary.opacity(0.6))
                            .frame(minWidth: 50, alignment: .trailing)
                        Text(group.message)
                            .font(.system(size: 12))
                            .foregroundStyle(.primary.opacity(0.8))
                            .lineLimit(2)
                            .textSelection(.enabled)
                    }
                }
                if summary.errorCount > summary.topErrorGroups.reduce(0, { $0 + $1.count }) {
                    let shownTotal = summary.topErrorGroups.reduce(0) { $0 + $1.count }
                    Text(L10n.format("…以及另外 \((summary.errorCount - shownTotal).formatted()) 项", "…and \((summary.errorCount - shownTotal).formatted()) more", "…и ещё \((summary.errorCount - shownTotal).formatted()) \(L10n.russianPlural(summary.errorCount - shownTotal, one: "ошибка", few: "ошибки", many: "ошибок"))"))
                        .font(.system(size: 11))
                        .foregroundStyle(.primary.opacity(0.5))
                        .padding(.top, 2)
                }
                Text(L10n.tr("完整日志：~/Library/Logs/MacManager/operations.log", "Full log: ~/Library/Logs/MacManager/operations.log", "Полный журнал: ~/Library/Logs/MacManager/operations.log"))
                    .font(.system(size: 11, design: .monospacedUnlessRightToLeft))
                    .foregroundStyle(.primary.opacity(0.45))
                    .padding(.top, 4)
                    .textSelection(.enabled)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
            .background(.primary.opacity(0.08))
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .padding(.horizontal, 24)
        }
    }

    private var target: SidebarItem {
        SidebarItem.allCases.first { $0.title == title } ?? appState.selectedSidebarItem ?? .smartScan
    }

    private func cleaningView(progress: CleaningEngine.Progress) -> some View {
        let total = progress.totalItems
        let current = progress.processedItems.formatted()
        let detail = L10n.format("已处理 \(current) / \(total.formatted()) 项",
                             "\(current) of \(total.formatted()) processed",
                             "Обработано \(current) из \(total.formatted())")
        return progressBody(
            phase: actionLabel ?? L10n.tr("正在清理", "Cleaning", "Очистка"),
            fraction: actionLabel == nil && total > 0 ? progress.fraction : nil,
            detail: total > 0 ? detail : nil,
            cancel: onCancelClean, cancelTitle: L10n.tr("取消", "Cancel", "Отмена")
        )
    }

    private var idleView: some View {
        ScanIntro(title: title, subtitle: subtitle, theme: theme, action: onScan)
    }

    private var scanningView: some View {
        progressBody(phase: scanPhase, fraction: scanProgress, detail: nil,
                     cancel: onCancelScan, cancelTitle: L10n.tr("取消扫描", "Cancel scan", "Отменить сканирование"))
    }

    private func progressBody(
        phase: String, fraction: Double?, detail: String?, cancel: (() -> Void)?, cancelTitle: String
    ) -> some View {
        FitOrScroll {
            HStack(spacing: 24) {
                ScanArtwork(item: target).frame(maxWidth: 158, maxHeight: 142)
                VStack(alignment: .leading, spacing: 16) {
                    Text(title).font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
                    if let fraction {
                        ScanProgressRing(progress: fraction, phase: phase, detail: detail, theme: theme)
                    } else {
                        HStack(spacing: 10) {
                            ProgressView().controlSize(.small)
                            Text(phase).font(.headline).fixedSize(horizontal: false, vertical: true)
                        }
                        if let detail { Text(detail).foregroundStyle(Color.managerMuted) }
                    }
                    if let cancel {
                        Button(cancelTitle, action: cancel).buttonStyle(ToolActionStyle(.secondary))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: 640)
            .padding(22)
        }
    }

    private var retryTitle: String {
        target == .projectJunk
            ? L10n.tr("选择其他文件夹…", "Choose another folder…", "Выбрать другую папку…")
            : L10n.tr("重新扫描", "Rescan", "Сканировать снова")
    }

    private var emptyResultsView: some View {
        statusView(symbol: "checkmark.circle", color: .managerAccent, heading: emptyMessage,
                   explanation: L10n.tr("仅显示有权访问且未被排除的项目。", "Only accessible items outside exclusions are shown."), needsPermission: false)
    }

    private var permissionDeniedView: some View {
        statusView(symbol: "lock.shield", color: .orange,
                   heading: L10n.tr("需要完全磁盘访问权限", "Full Disk Access needed", "Требуется полный доступ к диску"),
                   explanation: L10n.format("请在系统设置中为 \(MCConstants.appName) 开启完全磁盘访问权限，然后重新扫描。",
                                        "Allow Full Disk Access for \(MCConstants.appName) in System Settings, then scan again.",
                                        "Предоставьте \(MCConstants.appName) полный доступ к диску и повторите сканирование."),
                   needsPermission: true)
    }

    private func statusView(
        symbol: String, color: Color, heading: String, explanation: String, needsPermission: Bool
    ) -> some View {
        FitOrScroll {
            HStack(alignment: .top, spacing: 20) {
                ManagerSymbol(symbol).font(.system(size: 36, weight: .medium)).foregroundStyle(color)
                    .frame(width: 64, height: 64).background(color.opacity(0.09), in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 9) {
                    Text(heading).font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
                    Text(explanation).foregroundStyle(Color.managerMuted).lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 9) { statusActions(needsPermission) }.fixedSize()
                        VStack(alignment: .leading, spacing: 8) { statusActions(needsPermission) }
                    }
                    .padding(.top, 11)
                }
            }
            .frame(maxWidth: 520).padding(24)
        }
    }

    @ViewBuilder
    private func statusActions(_ needsPermission: Bool) -> some View {
        if needsPermission, let onGrantAccess {
            Button(L10n.tr("打开设置", "Open Settings", "Открыть настройки"), action: onGrantAccess)
                .buttonStyle(ToolActionStyle(.primary))
        }
        Button(retryTitle, action: onScan)
            .buttonStyle(ToolActionStyle(needsPermission ? .secondary : .primary))
        Button(L10n.tr("完成", "Done", "Готово"), action: onReset)
            .buttonStyle(ToolActionStyle(.secondary))
    }

    private var confirming: Bool { showEmptyTrashConfirm || showReviewConfirm }

    private var canClean: Bool {
        !isScanning && cleaning == nil && completion == nil && !confirming && !results.isEmpty && selectedCount > 0
    }

    // Keyboard and pointer actions must ask for exactly the same confirmation.
    private func requestCleanup() {
        guard canClean else { return }
        if confirmEmptyTrash {
            showEmptyTrashConfirm = true
        } else if actionLabel == nil && (selectedCount > MCConstants.cleanConfirmationThreshold
                     || results.contains(where: { $0.category.cleanupSafety == .reviewFirst })) {
            showReviewConfirm = true
        } else {
            // Consolidation has its own confirmation with the estimated size.
            onClean()
        }
    }

    private var resultsView: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                ToolHeader(item: target, subtitle: confirmEmptyTrash
                    ? L10n.tr("删除后无法恢复，请核对所选项目。", "Deletion is permanent. Review the selected items.")
                    : L10n.tr("核对文件和路径后再操作", "Review files and locations before proceeding"))
                Button(action: onScan) {
                    Label(retryTitle, managerSymbol: target == .projectJunk ? "folder" : "arrow.clockwise")
                        .labelStyle(.iconOnly)
                }
                .buttonStyle(ToolIconStyle()).help(retryTitle).disabled(confirming)
                Button(L10n.tr("返回", "Back", "Назад"), action: onReset)
                    .buttonStyle(ToolActionStyle(.secondary)).disabled(confirming)
            }

            Group {
                if let resultsContent {
                    resultsContent()
                } else {
                    FileListView(results: results, selectedItems: $selectedItems)
                }
            }
            .frame(maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 13))
            .toolSurface()

            CleanupActionBar(selectedCount: selectedCount, totalCount: nil, selectedSize: totalSelected,
                             actionLabel: actionLabel, permanent: confirmEmptyTrash, action: requestCleanup)
                .disabled(!canClean)
                .alert(
                    CleanupStrings.confirmationTitle(count: selectedCount),
                    isPresented: $showReviewConfirm
                ) {
                    Button(L10n.tr("取消", "Cancel", "Отмена"), role: .cancel) { }
                    Button(L10n.tr("继续", "Continue", "Продолжить"), role: .destructive) { onClean() }
                } message: {
                    Text(formattedSelectedSize + "\n\n" + cleanupConfirmationMessage(for:
                        CleanupSelectionPolicy.selectedCategories(in: results, selection: selectedItems)))
                }
                // Trash Bins empties ~/.Trash permanently — there is no
                // recovery, so this confirmation fires on every Empty
                // regardless of how many items are selected.
                .alert(
                    L10n.tr("清空废纸篓？", "Empty the Trash?", "Очистить Корзину?"),
                    isPresented: $showEmptyTrashConfirm
                ) {
                    Button(L10n.tr("取消", "Cancel", "Отмена"), role: .cancel) { }
                    Button(L10n.tr("清空废纸篓", "Empty Trash", "Очистить Корзину"), role: .destructive) { onClean() }
                } message: {
                    Text(L10n.format("这会永久删除 \(selectedCount.formatted()) 项（\(formattedSelectedSize)），且无法撤销。", "This permanently deletes \(selectedCount.formatted()) item\(selectedCount == 1 ? "" : "s") (\(formattedSelectedSize)) and cannot be undone.", "Безвозвратное удаление: \(selectedCount.formatted()) \(L10n.russianPlural(selectedCount, one: "объект", few: "объекта", many: "объектов")) (\(formattedSelectedSize)). Отменить это действие нельзя."))
                }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    /// Scrolls when taller than the window (support card on a small window)
    /// instead of overflowing the pane.
    private func doneView(summary: CleanSummary) -> some View {
        FitOrScroll { doneContent(summary: summary) }
    }

    private func doneContent(summary: CleanSummary) -> some View {
        let stopped = summary.wasCancelled
        let partial = summary.removedCount < summary.selectedCount || summary.errorCount > 0
        let color: Color = stopped || partial ? .orange : .managerAccent
        return VStack(alignment: .leading, spacing: 18) {
            Label(title, managerSymbol: target.toolSymbol)
                .font(.callout.weight(.semibold)).foregroundStyle(Color.managerMuted)
            HStack(spacing: 12) {
                ManagerSymbol(stopped ? "pause.circle" : partial ? "exclamationmark.circle" : "checkmark.circle")
                    .foregroundStyle(color).font(.system(size: 30, weight: .medium))
                Text(outcome(summary)).font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
            }

            Divider()
            if summary.selectedCount > 0 {
                HStack(alignment: .top, spacing: 20) {
                    metric(L10n.tr("已处理", "Processed"), "\(summary.removedCount) / \(summary.selectedCount)")
                    metric(L10n.tr("处理大小", "Size processed"), FileSizeFormatter.format(summary.freedBytes))
                    if summary.errorCount > 0 {
                        metric(L10n.tr("错误", "Errors"), summary.errorCount.formatted())
                    }
                }
            } else {
                Text(L10n.tr("请重新扫描并勾选需要处理的项目。", "Scan again and select items to process."))
                    .foregroundStyle(Color.managerMuted)
            }
            if summary.errorCount > 0 { cleanErrorDetail(for: summary) }

            HStack(spacing: 10) {
                if summary.errorCount > 0 {
                    Button { showActivityLog = true } label: {
                        Label(L10n.tr("查看日志", "View Log", "Открыть журнал"), managerSymbol: "doc.text.magnifyingglass")
                    }
                    .buttonStyle(ToolActionStyle(.secondary))
                }
                Spacer()
                Button(L10n.tr("完成", "Done", "Готово"), action: onReset)
                    .buttonStyle(ToolActionStyle(.primary))
            }
            if !stopped, summary.removedCount > 0, SupportAskLedger.shared.shouldAsk(for: summary) {
                SupportCard()
            }
        }
        .frame(maxWidth: 560)
        .padding(24)
        .sheet(isPresented: $showActivityLog) { LogViewerView() }
    }

    private func outcome(_ summary: CleanSummary) -> String {
        if summary.wasCancelled { return L10n.tr("操作已停止", "Operation stopped", "Операция остановлена") }
        if summary.selectedCount == 0 { return L10n.tr("未选择任何项目", "Nothing was selected", "Ничего не выбрано") }
        if summary.removedCount == 0 { return L10n.tr("未能处理所选项目", "No selected items could be processed") }
        if summary.removedCount != summary.selectedCount || summary.errorCount > 0 {
            return L10n.tr("部分项目需要检查", "Some items need review")
        }
        return L10n.tr("操作已完成", "Operation complete")
    }

    private func metric(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.callout).foregroundStyle(Color.managerMuted)
            Text(value).font(.title2.weight(.semibold)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
