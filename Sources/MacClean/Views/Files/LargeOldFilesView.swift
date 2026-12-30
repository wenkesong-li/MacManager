import SwiftUI
import MacCleanKit

struct LargeOldFilesView: View {
    @Environment(AppState.self) private var appState
    @State private var results: [ScanResult] = []
    @State private var selectedItems: Set<URL> = []
    @State private var isScanning = false
    @State private var scanTask: Task<Void, Never>?
    @State private var scanComplete = false
    @State private var deniedPaths: [URL] = []
    @State private var completion: CleanSummary?
    @State private var cleaning: CleaningEngine.Progress?
    @State private var cleanTask: Task<Void, Never>?

    @State private var downloads = false
    @State private var movingDownloads = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ToolFilter(title: L10n.tr("文件范围", "File scope"), selection: $downloads, options: [
                .init(false, L10n.tr("大文件与旧文件", "Large & Old Files"), "doc.text.magnifyingglass"),
                .init(true, L10n.tr("下载整理", "Organize Downloads"), "arrow.down.circle")
            ])
            .padding(.horizontal, 20).padding(.top, 10)
            .disabled(isScanning || cleaning != nil || movingDownloads)
            if downloads {
                DownloadsView(moving: $movingDownloads)
            } else {
                if scanComplete, !deniedPaths.isEmpty, !results.isEmpty, cleaning == nil, completion == nil {
                    HStack {
                        Label(L10n.tr("部分文件夹无法读取，以下仅显示可访问的文件。",
                                      "Some folders could not be read. Only accessible files are shown."),
                              managerSymbol: "exclamationmark.triangle")
                            .font(.callout)
                            .help(deniedPaths.prefix(10).map(\.path).joined(separator: "\n"))
                        Spacer()
                        Button(L10n.tr("打开设置", "Open Settings")) {
                            PermissionManager.shared.openFullDiskAccessSettings()
                        }
                        .buttonStyle(ToolActionStyle(.secondary, compact: true))
                    }
                    .padding(.horizontal, 20).padding(.top, 8)
                }
                largeFiles
            }
        }
    }

    private var largeFiles: some View {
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
            permissionDenied: !deniedPaths.isEmpty,
            onScan: scan,
            onCancelScan: reset,
            onClean: clean,
            onCancelClean: { cleanTask?.cancel() },
            onReset: reset,
            onGrantAccess: { PermissionManager.shared.openFullDiskAccessSettings() }
        )
        .onAppear {
            if let e = appState.scanResultsStore.entry(for: .largeOldFiles) {
                results = e.results
                selectedItems = e.selection
                scanComplete = e.scanComplete
                deniedPaths = e.permissionDeniedPaths
            } else if scanComplete && completion == nil && cleaning == nil {
                // Downloads may have removed files while this tab was hidden.
                reset()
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
                for: .largeOldFiles,
                permissionDeniedPaths: deniedPaths
            )
        }
    }

    private func scan() {
        guard !isScanning, cleaning == nil else { return }
        reset()
        isScanning = true
        scanTask = Task {
            let found = await LargeOldFilesModule().scanReportingPermissions()
            guard !Task.isCancelled else { return }
            results = found.results
            deniedPaths = found.permissionDeniedPaths
            scanTask = nil
            isScanning = false
            scanComplete = true
        }
    }

    private func clean() {
        let selection = selectedItems
        let snapshot = results
        let preCleanSelectedCount = selection.count
        cleaning = CleaningEngine.Progress(
            totalItems: preCleanSelectedCount,
            processedItems: 0, removedSoFar: 0, freedBytesSoFar: 0
        )
        cleanTask = Task {
            let result = await CleanActions.executeUserClean(
                items: snapshot.flatMap(\.items),
                selectedItems: selection,
                engine: appState.cleaningEngine,
                verifyBeforeTrash: LargeOldFilesModule.isCurrent,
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
        deniedPaths = []
        appState.scanResultsStore.clear(.largeOldFiles)
        results = []; selectedItems = []; completion = nil; cleaning = nil; cleanTask = nil; scanComplete = false
    }
}
