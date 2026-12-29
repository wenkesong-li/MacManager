import SwiftUI
import MacCleanKit

struct MailAttachmentsView: View {
    @Environment(AppState.self) private var appState
    @State private var results: [ScanResult] = []
    @State private var selectedItems: Set<URL> = []
    @State private var isScanning = false
    @State private var permissionDenied = false
    @State private var scanTask: Task<Void, Never>?
    @State private var scanComplete = false
    @State private var completion: CleanSummary?
    @State private var cleaning: CleaningEngine.Progress?
    @State private var cleanTask: Task<Void, Never>?

    private let module = MailAttachmentsModule()

    var body: some View {
        ModuleContainerView(
            title: L10n.tr("邮件附件", "Mail Attachments", "Почтовые вложения"),
            subtitle: L10n.tr(
                "检查邮件、Outlook 和 Spark 的本地附件与缓存。清理前请另存需要保留的文件。",
                "Review local attachments and caches from Mail, Outlook and Spark. Save files you need before cleanup.",
                "Проверьте вложения и кэши Почты, Outlook и Spark. Сохраните нужные файлы перед очисткой."),
            theme: .cleanup,
            emptyMessage: L10n.tr("未找到附件", "No attachments found", "Вложения не найдены"),
            results: results,
            selectedItems: $selectedItems,
            isScanning: isScanning,
            scanPhase: L10n.tr("正在扫描邮件附件…", "Scanning mail attachments…", "Поиск вложений…"),
            scanComplete: scanComplete,
            completion: completion,
            cleaning: cleaning,
            permissionDenied: permissionDenied,
            onScan: scan,
            onCancelScan: reset,
            onClean: clean,
            onCancelClean: { cleanTask?.cancel() },
            onReset: reset,
            onGrantAccess: { PermissionManager.shared.openFullDiskAccessSettings() }
        )
        .onAppear {
            if let e = appState.scanResultsStore.entry(for: .mailAttachments) {
                results = e.results
                selectedItems = e.selection
                scanComplete = e.scanComplete
            }
        }
        .onDisappear {
            guard scanComplete, completion == nil, cleaning == nil, !permissionDenied else {
                if isScanning { reset() }
                appState.scanResultsStore.clear(.mailAttachments)
                return
            }
            appState.scanResultsStore.save(
                results: results,
                selection: selectedItems,
                scanComplete: scanComplete,
                for: .mailAttachments
            )
        }
    }

    private func scan() {
        guard !isScanning, cleaning == nil else { return }
        reset()
        isScanning = true
        scanTask = Task {
            let outcome = await module.scanReportingPermissions()
            guard !Task.isCancelled else { return }
            permissionDenied = outcome.permissionDenied
            results = outcome.results
            selectedItems = outcome.results.preselectedURLs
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
        permissionDenied = false
        scanTask?.cancel()
        scanTask = nil
        isScanning = false
        appState.scanResultsStore.clear(.mailAttachments)
        results = []; selectedItems = []; completion = nil; cleaning = nil; cleanTask = nil; scanComplete = false
    }
}
