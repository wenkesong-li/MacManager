import SwiftUI
import MacCleanKit

struct DuplicatesView: View {
    @Environment(AppState.self) private var appState
    @State private var results: [ScanResult] = []
    /// The grouped view model the UI renders. `results` is derived from this
    /// (its removable copies) and is what the cleaner acts on; `displayGroups`
    /// carries the kept-original info that `results` alone can't express.
    @State private var displayGroups: [DuplicateDisplayGroup] = []
    /// Which duplicate sets are expanded in the grouped results. Owned here so
    /// it survives the AnyView rebuild that happens on each checkbox toggle.
    @State private var expandedGroups: Set<UUID> = []
    @State private var selectedItems: Set<URL> = []
    @State private var keepRule: DuplicateKeepRule = .recommended
    @State private var uncheckedKeepers: Set<UUID> = []
    @State private var options = DuplicatesModule.Options()
    @State private var reference: DuplicateReferenceFolder?
    @State private var revision = UUID()
    @State private var consolidationSelection: Set<URL>?
    @State private var scanNotice: String?
    @State private var isScanning = false
    @State private var comparison: DuplicatesModule.ComparisonStep?
    @State private var comparedFiles = 0
    @State private var filesToCompare = 0
    @State private var scanComplete = false
    @State private var completion: CleanSummary?
    @State private var cleaning: CleaningEngine.Progress?
    @State private var cleanTask: Task<Void, Never>?
    /// In-flight duplicates scan. Held so Cancel can stop hashing mid-run (#3).
    @State private var scanTask: Task<Void, Never>?
    @State private var scanTimerTask: Task<Void, Never>?
    @State private var elapsedSeconds: Int = 0
    /// Remove (delete) vs Consolidate (replace copies with APFS clones) (#65).
    @State private var actionMode: DuplicatesActionMode = .remove
    @State private var consolidateConfirm = false
    /// Reclaim estimate for the confirm dialog, computed once (in memory) when
    /// the user taps Consolidate. Never computed in the body: the disk-touching
    /// estimate there re-ran on every checkbox toggle and froze the UI (#128).
    @State private var consolidateEstimate: UInt64 = 0

    var body: some View {
        VStack(spacing: 0) {
            if let scanNotice, completion == nil {
                Label(scanNotice, managerSymbol: "exclamationmark.triangle")
                    .font(.callout).foregroundStyle(Color.managerMuted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20).padding(.top, 10)
            }
            if isScanning {
                scanningView
            } else if scanComplete && results.isEmpty {
                ModuleContainerView(
                    title: L10n.tr("重复文件", "Duplicates", "Дубликаты"),
                    subtitle: "",
                    theme: .files,
                    emptyMessage: reference == nil
                        ? L10n.tr("未找到重复文件", "No duplicates found", "Дубликаты не найдены")
                        : L10n.tr("没有找到与参考文件夹匹配的外部副本", "No matching copies found outside the reference folder"),
                    results: results,
                    selectedItems: $selectedItems,
                    isScanning: false,
                    scanComplete: true,
                    completion: nil,
                    cleaning: cleaning,
                    onScan: scan, onClean: clean,
                    onCancelClean: { cleanTask?.cancel() },
                    onReset: reset
                )
            } else if !results.isEmpty {
                ModuleContainerView(
                    title: L10n.tr("重复文件", "Duplicates", "Дубликаты"),
                    subtitle: "",
                    theme: .files,
                    results: results,
                    selectedItems: $selectedItems,
                    isScanning: false,
                    completion: completion,
                    cleaning: cleaning,
                    onScan: scan,
                    onClean: {
                        guard !consolidateConfirm, cleaning == nil, !selectedItems.isEmpty else { return }
                        if actionMode == .consolidate {
                            // Compute the estimate once, here, from in-memory
                            // sizes — never in the dialog's message builder (#128).
                            consolidateEstimate = DuplicatesConsolidation.estimatedReclaim(
                                from: displayGroups, selection: selectedItems)
                            consolidationSelection = selectedItems
                            consolidateConfirm = true
                        } else {
                            clean()
                        }
                    },
                    onCancelClean: { cleanTask?.cancel() },
                    onReset: reset,
                    resultsContent: {
                        AnyView(
                            VStack(spacing: 12) {
                                ToolFilter(title: SidebarItem.duplicates.title, selection: $actionMode, options: [
                                    .init(.remove, L10n.tr("删除重复项", "Remove duplicates", "Удалить дубликаты"), "trash"),
                                    .init(.consolidate, L10n.tr("合并", "Consolidate", "Объединить"), "square.on.square")
                                ])
                                .padding(.horizontal, 20)

                                Text(actionGuidance)
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 20)

                                DuplicateGroupsList(
                                    groups: displayGroups,
                                    selectedItems: currentSelection,
                                    expanded: $expandedGroups,
                                    reference: reference?.root,
                                    actionMode: actionMode,
                                    keepRule: keepRule,
                                    onKeep: applyKeepRule
                                )
                                .disabled(consolidateConfirm)
                            }
                        )
                    },
                    actionLabel: actionMode == .consolidate
                        ? L10n.tr("合并", "Consolidate", "Объединить")
                        : nil
                )
            } else if completion != nil {
                ModuleContainerView(
                    title: L10n.tr("重复文件", "Duplicates", "Дубликаты"),
                    subtitle: "",
                    theme: .files,
                    results: [],
                    selectedItems: $selectedItems,
                    isScanning: false,
                    completion: completion,
                    cleaning: cleaning,
                    onScan: scan, onClean: clean,
                    onCancelClean: { cleanTask?.cancel() },
                    onReset: reset
                )
            } else {
                idleView
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .taskStage(isScanning)
        .onDisappear { if isScanning { cancelScan() } }
        .onChange(of: options) { _, _ in
            if isScanning { cancelScan() }
            scanNotice = nil
        }
        // Idle / scanning paths don't use ModuleContainerView; relay ⌘R here.
        // When ModuleContainerView is shown it also listens to the same nonces —
        // outer must NOT accept ⌘K (canClean: false), or clean() runs twice and
        // the second pass can overwrite the completion summary with "0 freed".
        .respondsToModuleShortcuts(
            onScan: scan,
            canScan: !isScanning && cleaning == nil && completion == nil && results.isEmpty && !scanComplete,
            canClean: false
        )
        .confirmationDialog(
            L10n.tr("合并所选副本？", "Consolidate selected copies?", "Объединить выбранные копии?"),
            isPresented: $consolidateConfirm, titleVisibility: .visible
        ) {
            Button(L10n.tr("合并", "Consolidate", "Объединить")) { consolidate() }
            Button(L10n.tr("取消", "Cancel", "Отмена"), role: .cancel) { consolidationSelection = nil }
        } message: {
            // Reads a cached value only — no disk I/O, no per-toggle work (#128).
            Text(L10n.format(
                "保留所有副本，预计释放 \(FileSizeFormatter.format(consolidateEstimate))",
                "Keeps every copy, frees about \(FileSizeFormatter.format(consolidateEstimate))",
                "Сохраняет все копии, освободит примерно \(FileSizeFormatter.format(consolidateEstimate))"))
        }
    }

    private var actionGuidance: String {
        if actionMode == .consolidate {
            return L10n.tr(
                "所选副本会保留在原位并转为克隆，仅释放重复占用的空间，不删除任何文件。",
                "Selected copies stay in place as clones. Only the wasted duplicate space is freed, nothing is deleted.",
                "Выбранные копии остаются на месте как клоны. Освобождается только место, занятое дубликатами, ничего не удаляется.")
        }
        if reference != nil { return DuplicateReferenceFolder.guidance }
        return L10n.tr(
            "所选副本会被移到废纸篓，每组保留一个原件。",
            "Selected copies are moved to the Trash, one original is kept per group.",
            "Выбранные копии перемещаются в Корзину, в каждой группе остаётся один оригинал.")
    }

    /// Ignore a delayed toggle from a cell belonging to a previous scan or
    /// keeper layout. The active list is the only writer of this selection.
    private var currentSelection: Binding<Set<URL>> {
        let snapshot = revision
        return Binding(get: { selectedItems }, set: { selection in
            guard snapshot == revision, cleaning == nil, !consolidateConfirm else { return }
            selectedItems = selection
        })
    }

    private var idleView: some View {
        ScanIntro(title: SidebarItem.duplicates.title,
                  subtitle: options.referenceFolder != nil ? DuplicateReferenceFolder.guidance :
                            L10n.tr("按文件内容比对，每组保留一个原件。大型目录可能需要几分钟。",
                                    "One original is kept per group. Comparing large folders may take a few minutes.",
                                    "Один оригинал в группе будет сохранён. Проверка может занять несколько минут."),
                  theme: .files, action: scan, duplicateOptions: $options)
    }

    private var scanningView: some View {
        let phase = switch comparison {
        case .none: L10n.tr("正在读取目录…", "Reading folder…")
        case .sample: L10n.tr("正在抽样比对…", "Comparing samples…")
        case .full: L10n.tr("正在比对完整内容…", "Comparing full contents…")
        }
        let elapsed = L10n.format("已用时：\(formatElapsed(elapsedSeconds))", "Elapsed: \(formatElapsed(elapsedSeconds))", "Прошло: \(formatElapsed(elapsedSeconds))")
        let scope = options.downloadsOnly ? L10n.tr("下载文件夹", "Downloads") : L10n.tr("个人文件夹", "Home folder")
        let count = filesToCompare > 0 ? "\(comparedFiles.formatted()) / \(filesToCompare.formatted())  ·  " : ""
        let reference = options.referenceFolder.map { "\n" + DuplicateReferenceFolder.title + " · " + $0.path(percentEncoded: false) } ?? ""
        return OperationPanel(item: .duplicates, title: SidebarItem.duplicates.title + " · " + scope, phase: phase,
                              detail: count + elapsed + reference, cancel: cancelScan)
    }

    private func formatElapsed(_ seconds: Int) -> String {
        let m = seconds / 60
        let s = seconds % 60
        return String(format: "%d:%02d", m, s)
    }

    private func scan() {
        guard !isScanning, cleaning == nil, completion == nil, !consolidateConfirm else { return }
        let scope = options
        let scanID = UUID()
        revision = scanID
        reference = nil
        consolidationSelection = nil
        results = []
        selectedItems = []
        displayGroups = []
        expandedGroups = []
        isScanning = true
        scanComplete = false
        elapsedSeconds = 0
        comparison = nil
        comparedFiles = 0
        filesToCompare = 0

        scanTask?.cancel()
        scanTimerTask?.cancel()

        // Elapsed timer
        scanTimerTask = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, revision == scanID else { return }
                elapsedSeconds += 1
            }
        }

        scanNotice = nil
        scanTask = Task {
            let report: DuplicatesModule.Report
            do {
                report = try await DuplicatesModule().report(options: scope) { step, total, delta in
                    guard !Task.isCancelled, scanID == revision, isScanning else { return }
                    if comparison != step { comparedFiles = 0 }
                    comparison = step
                    filesToCompare = total
                    comparedFiles += delta
                }
            } catch {
                guard !Task.isCancelled, revision == scanID else { return }
                cancelScan()
                scanNotice = error.localizedDescription
                return
            }
            guard !Task.isCancelled, revision == scanID else { return }
            reference = report.reference
            if report.partial {
                scanNotice = L10n.tr("部分文件夹无法读取，以下仅显示可访问的文件。",
                                     "Some folders could not be read. Only accessible files are shown.")
            }
            scanTimerTask?.cancel()
            expandedGroups = []
            keepRule = .recommended
            uncheckedKeepers = []
            show(report.groups, selection: nil)
            isScanning = false
            scanComplete = true
            scanTask = nil
            scanTimerTask = nil
        }
    }

    private func applyKeepRule(_ rule: DuplicateKeepRule) {
        guard reference == nil, scanComplete, !isScanning, cleaning == nil, completion == nil, !consolidateConfirm else { return }
        if case .specific(let id, let copy) = rule,
           !displayGroups.contains(where: { $0.id == id && $0.duplicates.contains { $0.url == copy } }) { return }
        var selection = selectedItems
        var unchecked = uncheckedKeepers
        let groups = displayGroups.map {
            rule.apply(to: $0, selection: &selection, uncheckedKeepers: &unchecked)
        }
        keepRule = rule
        uncheckedKeepers = unchecked
        show(groups, selection: selection)
    }

    /// Keep the selection, removal input and APFS master in sync. A fresh
    /// scan preselects copies; subsequent choices preserve manual exclusions.
    private func show(_ groups: [DuplicateDisplayGroup], selection: Set<URL>?) {
        revision = UUID()
        displayGroups = groups
        let removable = groups.flatMap(\.duplicates)
        results = removable.isEmpty ? [] : [ScanResult(category: .duplicates, items: removable, autoSelect: false)]
        let allowed = Set(removable.map(\.url))
        selectedItems = selection?.intersection(allowed) ?? allowed
    }

    /// Stop an in-flight duplicates scan and return to the idle screen (#3).
    private func cancelScan() {
        revision = UUID()
        scanTask?.cancel()
        scanTimerTask?.cancel()
        scanTask = nil
        scanTimerTask = nil
        isScanning = false
        scanComplete = false
        elapsedSeconds = 0
    }

    private func clean() {
        guard cleaning == nil, scanComplete, !isScanning, completion == nil,
              actionMode == .remove, !consolidateConfirm, !selectedItems.isEmpty else { return }
        let selection = selectedItems
        let plan = DuplicateRemovalPlan(groups: displayGroups, selection: selection, reference: reference)
        let preCleanSelectedCount = plan.copies.count
        guard preCleanSelectedCount == selection.count else { return }
        let snapshot = revision
        cleaning = CleaningEngine.Progress(
            totalItems: preCleanSelectedCount,
            processedItems: 0, removedSoFar: 0, freedBytesSoFar: 0
        )
        cleanTask = Task {
            let result = await CleanActions.executeUserClean(
                items: plan.copies,
                selectedItems: selection,
                engine: appState.cleaningEngine,
                compareBeforeTrash: { plan.verify($0) },
                verifyBeforeTrash: { plan.verify($0, compareContents: false) },
                onProgress: { progress in
                    Task { @MainActor in
                        guard cleaning != nil, revision == snapshot else { return }
                        cleaning = progress
                    }
                }
            )
            cleanTask = nil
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

    /// Replace the selected copies with APFS clones of each group's kept master,
    /// keeping every path in place (#65). Reuses the shared done-screen via
    /// `completion`; the filesystem work runs off the main actor.
    private func consolidate() {
        guard cleaning == nil, scanComplete, !isScanning, completion == nil, actionMode == .consolidate,
              let selection = consolidationSelection, !selection.isEmpty, selection == selectedItems else { return }
        consolidationSelection = nil
        let plan = DuplicateRemovalPlan(groups: displayGroups, selection: selection, reference: reference)
        let planned = plan.copies.count
        guard planned == selection.count else { return }
        cleaning = CleaningEngine.Progress(
            totalItems: planned,
            processedItems: 0, removedSoFar: 0, freedBytesSoFar: 0
        )
        let snapshot = revision
        let update: @Sendable (CleaningEngine.Progress) -> Void = { progress in
            Task { @MainActor in
                guard let current = cleaning, revision == snapshot,
                      progress.processedItems > current.processedItems else { return }
                cleaning = progress
            }
        }
        cleanTask = Task {
            let worker = Task.detached(priority: .userInitiated) {
                plan.consolidate(onProgress: update)
            }
            let summary = await withTaskCancellationHandler {
                await worker.value
            } onCancel: {
                worker.cancel()
            }
            let processed = summary.consolidatedCount + summary.skipped.count + summary.failed.count
            cleanTask = nil
            cleaning = nil
            completion = CleanSummary(
                selectedCount: planned,
                removedCount: summary.consolidatedCount,
                freedBytes: summary.reclaimedBytes,
                errorMessages: summary.failed.map(\.message)
                    + summary.skipped.map { "\($0.url.lastPathComponent): \(skipLabel($0.reason))" },
                wasCancelled: Task.isCancelled && processed < planned
            )
        }
    }

    private func skipLabel(_ reason: SkipReason) -> String {
        switch reason {
        case .contentChanged: L10n.tr("内容已更改", "content changed", "содержимое изменилось")
        case .notSameVolume: L10n.tr("跨卷", "different volume", "другой том")
        case .cloningUnsupported: L10n.tr("非 APFS 卷", "not an APFS volume", "не том APFS")
        case .notRegularFile: L10n.tr("非普通文件", "not a regular file", "не обычный файл")
        case .notWritable: L10n.tr("不可写", "not writable", "недоступно для записи")
        case .protectedPath: L10n.tr("受保护路径", "protected path", "защищённый путь")
        }
    }

    private func reset() {
        guard cleaning == nil else { return }
        revision = UUID()
        reference = nil
        consolidationSelection = nil
        scanNotice = nil
        scanTask?.cancel()
        scanTimerTask?.cancel()
        scanTask = nil
        scanTimerTask = nil
        consolidateEstimate = 0
        actionMode = .remove
        keepRule = .recommended
        uncheckedKeepers = []
        results = []; displayGroups = []; expandedGroups = []; selectedItems = []
        completion = nil; cleaning = nil; cleanTask = nil
        scanComplete = false; elapsedSeconds = 0; isScanning = false
    }
}
