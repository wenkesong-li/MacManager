import SwiftUI
import AppKit
import MacCleanKit

func fileListResultsSignature(sort: FileListSort, results: [ScanResult]) -> String {
    sort.rawValue + "#" + results.map {
        let generation = $0.items.first?.id.uuidString ?? "empty"
        return "\($0.category.rawValue):\($0.items.count):\(generation)"
    }
        .joined(separator: ",")
}

/// Scan-results list: a sort control over an AppKit-backed table.
///
/// The table is `NSTableView` (see `FileTableView`) because SwiftUI's `List`
/// re-diffs every row on each view update, which froze the UI once scans
/// produced tens of thousands of items. Sorting runs off the main thread into
/// `displayResults`; the render path never sorts.
public struct FileListView: View {
    let results: [ScanResult]
    let showsBulkSelection: Bool
    @Binding var selectedItems: Set<URL>
    @State private var expansion = FileListExpansion()
    @State private var reviewing = false
    @State private var sort: FileListSort = .default
    @Environment(\.moduleIsSelected) private var visible
    @State private var runningBundleIDs: Set<String> = []
    /// Item URLs whose owning app is running. Precomputed off the render path
    /// (the path→bundle-id work is expensive) so selection toggles stay snappy.
    @State private var appRunningURLs: Set<URL> = []
    @State private var ownershipRevision: UInt64 = 0
    /// Results with each category's items already sorted, computed off-main
    /// in the `.task` below. Seeded unsorted so content shows immediately.
    @State private var displayResults: [ScanResult]
    @State private var displayedResultsSignature = ""
    /// Memoized flattened rows. Rebuilt only when `rowsKey` changes, NOT on
    /// every body evaluation: ContentView keeps this view alive and re-renders
    /// it on every sidebar switch, and re-flattening tens of thousands of rows
    /// each time (plus the table's O(n) diff) caused a multi-second stall when
    /// switching away from a finished junk scan and back.
    @State private var rows: [FileListRow] = []

    public init(results: [ScanResult], selectedItems: Binding<Set<URL>>, showsBulkSelection: Bool = false) {
        self.results = results
        self.showsBulkSelection = showsBulkSelection
        self._selectedItems = selectedItems
        self._displayResults = State(initialValue: results)
    }

    public var body: some View {
        VStack(spacing: 0) {
            sortBar
                .sheet(isPresented: $reviewing) {
                    SelectionReview(selection: $selectedItems)
                }
            Divider()

            FileTableView(
                rows: rows,
                onToggleItem: { toggle($0) },
                onToggleAll: { toggleAll($0) },
                onToggleExpand: { expansion.toggle($0) }
            )
        }
        .onChange(of: visible, initial: true) { refreshRunningApps() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didLaunchApplicationNotification)) { _ in
            refreshRunningApps()
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didTerminateApplicationNotification)) { _ in
            refreshRunningApps()
        }
        // Rebuild the flattened rows only when something they depend on actually
        // changes (displayed result generation, selection, expansion, running
        // apps). Returning to an unchanged list does not rebuild rows.
        .onChange(of: rowsKey, initial: true) { _, _ in
            rows = FileListRows.flatten(
                results: displayResults,
                isExpanded: { expansion.isExpanded($0) },
                selectedItems: selectedItems,
                appRunningURLs: appRunningURLs
            )
        }
        .onChange(of: selectedItems) { _, _ in
            rows = FileListRows.flatten(
                results: displayResults,
                isExpanded: { expansion.isExpanded($0) },
                selectedItems: selectedItems,
                appRunningURLs: appRunningURLs
            )
        }
        // Recompute "app open" URLs only when the results or running apps change,
        // off the main thread — never on a selection toggle.
        .task(id: OwnershipKey(results: fileListResultsSignature(sort: .default, results: results),
                               running: runningBundleIDs)) {
            let snapshot = results
            let running = runningBundleIDs
            let urls = await Task.detached(priority: .utility) {
                AppCacheOwnership.runningOwnedURLs(in: snapshot, runningBundleIDs: running)
            }.value
            guard !Task.isCancelled, urls != appRunningURLs else { return }
            appRunningURLs = urls
            ownershipRevision &+= 1
        }
        // Re-sort off the main thread whenever the sort or the result set
        // changes. Keyed on a cheap per-category generation signature so
        // same-count rescans refresh without re-running on selection toggles.
        .task(id: sortSignature) {
            let signature = sortSignature
            let snapshot = results
            let order = sort
            let sorted = await Task.detached(priority: .userInitiated) {
                order.sorted(snapshot)
            }.value
            guard !Task.isCancelled else { return }
            displayResults = sorted
            // Publish the completed sort, even if the first item stayed first.
            displayedResultsSignature = signature
        }
    }

    private func refreshRunningApps() {
        guard visible else { return }
        runningBundleIDs = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
    }

    private struct OwnershipKey: Equatable {
        let results: String
        let running: Set<String>
    }

    /// Cheap key for `.task(id:)`: the sort plus each category's count and the
    /// first item's scan-unique identity. A rescan constructs fresh FileItems,
    /// so same-count result sets still start new sorting and ownership tasks.
    /// Computed per render but only O(number of categories).
    private var sortSignature: String {
        fileListResultsSignature(sort: sort, results: results)
    }

    /// Selection is observed separately: bulk actions can replace the URLs
    /// without changing their count. This key covers the displayed rows only.
    private var rowsKey: String {
        "\(displayedResultsSignature)|exp:\(expansion.signature)|run:\(ownershipRevision)"
    }

    /// Compact sort control above the list. Defaults to largest-first; lets the
    /// user flip to smallest-first or name order.
    private var sortBar: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                if showsBulkSelection { selectionControls }
                Spacer(minLength: 8)
                sortControl
            }
            VStack(alignment: .leading, spacing: 8) {
                if showsBulkSelection { selectionControls }
                HStack { Spacer(); sortControl }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var selectionControls: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                selectAllButton
                selectSafeButton
                deselectAllButton
            }
            .fixedSize(horizontal: true, vertical: false)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) { selectAllButton; selectSafeButton }
                deselectAllButton
            }
        }
        .buttonStyle(ToolActionStyle(.secondary, compact: true))
        .font(.caption)
        .disabled(results.isEmpty)
    }

    private var selectAllButton: some View {
        Button(L10n.tr("全选", "Select All", "Выбрать всё")) {
            selectedItems = CleanupSelectionPolicy.allURLs(in: results)
        }
        .help(L10n.tr(
            "选择所有允许自动勾选的项目。需要手动检查的类别和可能的威胁保持不选。",
            "Selects all items eligible for automatic selection. Manual-review categories and Possible Threats stay unchecked.",
            "Выбирает все объекты, для которых разрешён автоматический выбор. Категории для ручной проверки и возможные угрозы остаются неотмеченными."))
    }

    private var selectSafeButton: some View {
        Button(L10n.tr("选择安全项目", "Select Safe Items", "Выбрать безопасные")) {
            selectedItems = CleanupSelectionPolicy.safeURLs(in: results)
        }
        .help(L10n.tr(
            "仅保留安全的临时文件、缓存、日志和残留文件。不选择个人数据、废纸篓或应用修改。",
            "Keeps safe temporary files, caches, logs and leftovers selected. Excludes personal data, Trash and application changes.",
            "Оставляет безопасные временные файлы, кэш, журналы и остатки. Личные данные, Корзина и изменения приложений не выбираются."))
    }

    private var deselectAllButton: some View {
        Button(L10n.tr("取消全选", "Deselect All", "Снять всё")) {
            selectedItems.removeAll()
        }
        .disabled(selectedItems.isEmpty)
    }

    private var sortControl: some View {
        HStack(spacing: 6) {
            Button {
                reviewing = true
            } label: {
                Label(L10n.tr("核对所选", "Review selection", "Проверить выбор"), systemImage: "checklist")
            }
            .disabled(selectedItems.isEmpty)
            .buttonStyle(ToolActionStyle(.secondary, compact: true))
            Menu {
                Picker(L10n.tr("排序方式", "Sort by", "Сортировать по"), selection: $sort) {
                    ForEach(FileListSort.allCases, id: \.self) { option in
                        Text(option.label).tag(option)
                    }
                }
                .pickerStyle(.inline)
            } label: {
                Label(sort.label, systemImage: "arrow.up.arrow.down")
            }
            .menuStyle(.button)
            .buttonStyle(ToolActionStyle(.secondary, compact: true))
            .fixedSize()
        }
    }

    /// Toggle selection of a single file by URL.
    private func toggle(_ url: URL) {
        if selectedItems.contains(url) {
            selectedItems.remove(url)
        } else {
            selectedItems.insert(url)
        }
    }

    /// Explicit category selection keeps review-only items available. Possible
    /// threats can only be cleared here; adding one requires its own checkbox.
    private func toggleAll(_ category: ScanCategory) {
        selectedItems = CleanupSelectionPolicy.togglingCategory(category, in: results, selection: selectedItems)
    }
}

private struct SelectionReview: View {
    @Binding var selection: Set<URL>
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var paths: [URL] = []
    @State private var loading = true

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(L10n.tr("核对所选", "Review selection", "Проверить выбор")).font(.title2.bold())
                Spacer()
                Text("\(paths.count) / \(selection.count)").monospacedDigit().foregroundStyle(.secondary)
            }
            TextField(L10n.tr("搜索完整路径", "Search full paths", "Поиск по пути"), text: $query)
                .textFieldStyle(.roundedBorder)
            List(paths, id: \.self) { url in
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(url.lastPathComponent).fontWeight(.medium)
                        Text(url.path).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                    }.help(url.path)
                    Spacer()
                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    } label: { Image(systemName: "folder") }
                    .buttonStyle(ToolIconStyle())
                    .help(L10n.tr("在访达中显示", "Reveal in Finder", "Показать в Finder"))
                    Button(L10n.tr("取消勾选", "Deselect", "Снять выбор")) {
                        selection.remove(url)
                    }
                }.buttonStyle(ToolActionStyle(.secondary, compact: true)).padding(.vertical, 4)
            }
            .overlay {
                if loading { ProgressView() }
                else if paths.isEmpty {
                    Text(L10n.tr("没有匹配的已选项目", "No matching selected items", "Нет совпадений"))
                }
            }
            HStack {
                Spacer()
                Button(L10n.tr("完成", "Done", "Готово")) { dismiss() }.buttonStyle(ToolActionStyle(.primary)).keyboardShortcut(.defaultAction)
            }
        }
        .padding(22).frame(width: 580, height: 440)
        .task(id: Filter(query: query, selection: selection)) {
            loading = true
            let snapshot = selection
            let term = query
            let filtered = await Task.detached(priority: .userInitiated) {
                snapshot.filter { term.isEmpty || $0.path.localizedCaseInsensitiveContains(term) }
                    .sorted { $0.path < $1.path }
            }.value
            guard !Task.isCancelled else { return }
            paths = filtered
            loading = false
        }
    }

    private struct Filter: Equatable {
        let query: String
        let selection: Set<URL>
    }
}
