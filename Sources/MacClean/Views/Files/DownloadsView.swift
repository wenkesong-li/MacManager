import MacCleanKit
import QuickLook
import SwiftUI

private extension DownloadInventory.Kind {
    var title: String {
        switch self {
        case .installer: L10n.tr("安装包", "Installers")
        case .archive: L10n.tr("压缩包", "Archives")
        case .media: L10n.tr("媒体文件", "Media")
        case .document: L10n.tr("文档", "Documents")
        case .other: L10n.tr("其他", "Other")
        }
    }

    var icon: String {
        switch self {
        case .installer: "shippingbox"
        case .archive: "doc.zipper"
        case .media: "photo.on.rectangle"
        case .document: "doc.text"
        case .other: "doc"
        }
    }

    var tint: Color {
        switch self {
        case .installer: .orange
        case .archive: .purple
        case .media: .teal
        case .document: .blue
        case .other: .managerMuted
        }
    }
}

struct DownloadsView: View {
    private typealias Kind = DownloadInventory.Kind
    private typealias Entry = DownloadInventory.Entry
    private typealias Filter = DownloadInventory.Filter

    private struct Request: Equatable {
        var revision = 0
        var filter = Filter()
    }

    private struct Review: Identifiable {
        let id = UUID()
        let entries: [Entry]
        let bytes: UInt64
    }

    @Environment(AppState.self) private var appState
    @Binding var moving: Bool
    var root = MCConstants.downloads
    @State private var inventory: DownloadInventory?
    @State private var request = Request()
    @State private var applied: Request?
    @State private var matches = DownloadInventory.Matches()
    @State private var selected = Set<URL>()
    @State private var selectedBytes: UInt64 = 0
    @State private var review: Review?
    @State private var preview: URL?
    @State private var failure: String?
    @State private var receipt: String?
    @State private var cleanTask: Task<Void, Never>?
    @State private var processed = 0
    @State private var receiptWarning = false
    @State private var showFiltering = false

    private var ready: Bool { applied == request && !moving && failure == nil }
    private var canReview: Bool { ready && !selected.isEmpty && review == nil && preview == nil }
    private var dateHelp: String {
        L10n.tr("不含未完成的下载，最近添加或修改的文件会按较新的日期归类。",
                "Unfinished downloads are excluded. Files are grouped by the later of their added and modified dates.")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if let receipt {
                HStack {
                    TaskResultMark(systemName: receiptWarning ? "exclamationmark.triangle" : "checkmark",
                                   tint: receiptWarning ? .toolWarning : .managerAccent, size: 28)
                    Text(receipt).font(.callout).lineLimit(3).help(receipt).textSelection(.enabled)
                    Spacer()
                    iconButton("clock.arrow.circlepath", L10n.tr("清理历史", "Cleanup History")) {
                        appState.selectedSidebarItem = .cleanHistory
                    }
                }
            }
            if moving {
                OperationPanel(item: .largeOldFiles, title: L10n.tr("下载整理", "Organize Downloads"),
                               phase: L10n.tr("正在移到废纸篓…", "Moving to Trash…"),
                               detail: "\(processed.formatted()) / \(selected.count.formatted())",
                               progress: selected.isEmpty ? nil : Double(processed) / Double(selected.count),
                               cancel: { cleanTask?.cancel() })
            } else if let failure {
                ToolEmptyState(L10n.tr("无法读取文件夹", "Cannot read folder"), symbol: "folder.badge.questionmark",
                               description: Text(verbatim: failure))
            } else if let inventory {
                if inventory.partial {
                    Label(L10n.tr("部分文件夹无法读取，以下仅显示可访问的文件。",
                                  "Some folders could not be read. Only accessible files are shown."),
                          managerSymbol: "exclamationmark.triangle").font(.callout)
                }
                if inventory.entries.isEmpty {
                    ToolEmptyState(L10n.tr("没有可整理的下载文件", "No downloads to review"),
                                   symbol: "arrow.down.circle", description: Text(dateHelp))
                } else {
                    filters
                    browser
                }
            } else {
                TaskActivity(L10n.tr("正在读取目录…", "Reading folder…"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .taskStage(moving)
        .task(id: request) { await load(request) }
        .task(id: ready) {
            showFiltering = false
            guard !ready else { return }
            do { try await Task.sleep(for: .milliseconds(180)) } catch { return }
            showFiltering = !ready
        }
        .onChange(of: selected) { _, urls in
            if urls.isEmpty { selectedBytes = 0 }
            else if urls.count == matches.entries.count { selectedBytes = matches.bytes }
            else {
                selectedBytes = matches.entries.reduce(into: UInt64.zero) { total, entry in
                    if urls.contains(entry.id) { total.addFileBytes(entry.file.size) }
                }
            }
        }
        .sheet(item: $review) { snapshot in confirmation(snapshot) }
        .quickLookPreview($preview)
        .respondsToModuleShortcuts(
            onScan: { rescan() }, onClean: prepareReview,
            canScan: !moving && preview == nil && review == nil,
            canClean: canReview
        )
    }

    private var header: some View {
        ToolHeadingLayout(spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                Text(L10n.tr("下载整理", "Organize Downloads"))
                    .font(.system(size: 22, weight: .semibold, design: .rounded))
                    .accessibilityAddTraits(.isHeader)
                Text(L10n.tr("只扫描下载文件夹，按类型、大小和时间筛选。勾选后可移到废纸篓。",
                             "Only Downloads is scanned. Filter by kind, size and date, then choose what to move to the Trash."))
                    .font(.callout).foregroundStyle(Color.managerMuted).fixedSize(horizontal: false, vertical: true)
            }
            iconButton("folder", L10n.tr("在访达中显示", "Show in Finder")) {
                NSWorkspace.shared.open(root)
            }
            iconButton("arrow.clockwise", L10n.tr("重新扫描", "Rescan")) { rescan() }
                .disabled(moving || (inventory == nil && failure == nil))
        }
    }

    private var filters: some View {
        VStack(alignment: .leading, spacing: 6) {
            ToolFilter<Kind?>(title: L10n.tr("文件类型", "File type"), selection: $request.filter.kind,
                              options: [.init(nil, L10n.tr("全部", "All"), "square.grid.2x2", count: matches.total)]
                              + Kind.allCases.map { .init($0, $0.title, $0.icon, count: matches.counts[$0, default: 0]) },
                              allowsTwoRows: true)
            FilterToolbar(filterFirst: false, searchWidth: 152, spacing: 8) {
                ToolSearchField(L10n.tr("搜索文件名", "Search filenames"), text: $request.filter.query)
                ToolButtonFlow(spacing: 6) {
                    filterMenu(icon: "calendar", title: ageLabel(request.filter.days), active: request.filter.days > 0) {
                        Picker(L10n.tr("时间", "Time"), selection: $request.filter.days) {
                            ForEach([0, 7, 30, 90, 180, 365], id: \.self) { days in
                                Text(ageLabel(days)).tag(days)
                            }
                        }.pickerStyle(.inline)
                        Divider()
                        Text(dateHelp)
                    }
                    filterMenu(icon: "internaldrive", title: sizeLabel(request.filter.megabytes),
                               active: request.filter.megabytes > 0) {
                        Picker(L10n.tr("文件大小", "File size"), selection: $request.filter.megabytes) {
                            ForEach([0, 1, 10, 50, 100, 500, 1000], id: \.self) { size in
                                Text(sizeLabel(size)).tag(size)
                            }
                        }.pickerStyle(.inline)
                    }
                    filterMenu(icon: "arrow.up.arrow.down", title: orderLabel(request.filter.order),
                               active: request.filter.order != .size, compact: true) {
                        Picker(L10n.tr("排序方式", "Sort by"), selection: $request.filter.order) {
                            ForEach(Filter.Order.allCases, id: \.self) { order in
                                Text(orderLabel(order)).tag(order)
                            }
                        }.pickerStyle(.inline)
                    }
                    if request.filter != Filter() {
                        iconButton("xmark.circle", L10n.tr("清除筛选", "Clear filters")) { request.filter = Filter() }
                    }
                }
            }
        }
    }

    private func filterMenu<Options: View>(icon: String, title: String, active: Bool, compact: Bool = false,
                                            @ViewBuilder options: () -> Options) -> some View {
        Menu(content: options) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                if !compact { Text(title).font(.callout.weight(.medium)) }
                Image(systemName: "chevron.down").font(.caption2)
            }
            .foregroundStyle(active ? Color.managerAccent : .primary)
            .contentShape(Rectangle())
        }
        .menuStyle(.button).menuIndicator(.hidden)
        .buttonStyle(ToolActionStyle(.secondary, compact: true))
        .help(title).accessibilityLabel(title)
    }

    private func ageLabel(_ days: Int) -> String {
        days == 0 ? L10n.tr("不限时间", "Any date") : L10n.format("早于 \(days) 天", "Older than \(days) days")
    }

    private func sizeLabel(_ size: Int) -> String {
        size == 0 ? L10n.tr("文件大小", "File size") : "≥ " + FileSizeFormatter.format(UInt64(size) * 1_000_000)
    }

    private func orderLabel(_ order: Filter.Order) -> String {
        switch order {
        case .size: L10n.tr("大小", "Size")
        case .oldest: L10n.tr("最早优先", "Oldest first")
        case .name: L10n.tr("名称", "Name")
        }
    }

    @ViewBuilder private var browser: some View {
        if matches.entries.isEmpty, !ready {
            CatalogActivity(L10n.tr("正在读取…", "Loading…"))
        } else if matches.entries.isEmpty {
            ToolEmptyState.search(text: request.filter.query)
        } else {
            VStack(spacing: 0) {
                HStack {
                    Toggle(isOn: Binding(get: { selected.count == matches.entries.count },
                                         set: { selected = $0 ? Set(matches.entries.map(\.id)) : [] })) {
                        Text(L10n.tr("全选", "Select all"))
                    }.toggleStyle(ToolRowToggleStyle())
                    Spacer(minLength: 0)
                    Text(CleanupStrings.itemCount(matches.entries.count) + " · " + FileSizeFormatter.format(matches.bytes))
                        .foregroundStyle(Color.managerMuted).monospacedDigit()
                }.font(.callout.weight(.medium)).padding(.horizontal, 10).padding(.vertical, 5)
                Divider()
                DirectionalScrollView {
                    LazyVStack(spacing: 3) {
                        ForEach(matches.entries) { entry in
                            DownloadRow(entry: entry, root: root, selected: $selected, preview: $preview, dateHelp: dateHelp)
                        }
                    }.padding(6)
                }
            }
            .toolSurface()
            // Keep the list in place during a quick query. Old rows must
            // never be actionable while the new filter is being evaluated.
            .disabled(!ready)
            .allowsHitTesting(ready)
            .accessibilityHidden(!ready)
            .overlay {
                if !ready && showFiltering {
                    TaskSpinner(size: 20)
                        .padding(14)
                        .background(.regularMaterial, in: Circle())
                }
            }
            ToolHeadingLayout(spacing: 8, minimumTitleWidth: 136) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(CleanupStrings.selectionSummary(selected: selected.count, total: matches.entries.count))
                        .font(.callout).foregroundStyle(Color.managerMuted)
                    if !selected.isEmpty {
                        Text(FileSizeFormatter.format(selectedBytes)).font(.callout.bold()).monospacedDigit()
                    }
                }
                Button(action: prepareReview) {
                    Label(L10n.tr("复核并移到废纸篓", "Review and move to Trash"), managerSymbol: "trash")
                }.buttonStyle(ToolActionStyle(.primary)).disabled(!canReview)
            }
        }
    }

    private func confirmation(_ snapshot: Review) -> some View {
        let count = snapshot.entries.count
        return VStack(alignment: .leading, spacing: 14) {
            Text(L10n.format("将 \(count) 项移到废纸篓？", "Move \(count) items to Trash?"))
                .font(.title2.bold())
            Text(L10n.format("\(FileSizeFormatter.format(snapshot.bytes)) 将被移到废纸篓。如有需要，你可以从废纸篓恢复。",
                             "\(FileSizeFormatter.format(snapshot.bytes)) will move to the Trash. You can restore the files from there."))
                .foregroundStyle(Color.managerMuted)
            DirectionalScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(snapshot.entries) { entry in
                        HStack {
                            Text(verbatim: entry.id.path(percentEncoded: false))
                                .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                            Spacer()
                            Text(entry.file.formattedSize).monospacedDigit().fixedSize()
                        }
                        Divider()
                    }
                }.padding(12)
            }.frame(maxHeight: 260).toolSurface()
            HStack {
                Spacer()
                Button(L10n.tr("取消", "Cancel")) { review = nil }
                    .keyboardShortcut(.cancelAction).buttonStyle(ToolActionStyle(.secondary))
                Button(L10n.tr("移到废纸篓", "Move to Trash"), role: .destructive) { move(snapshot) }
                    .buttonStyle(ToolActionStyle(.destructive))
            }
        }.padding(22).frame(width: 510)
    }

    private func iconButton(_ symbol: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { ManagerSymbol(symbol) }
            .buttonStyle(ToolIconStyle()).help(title).accessibilityLabel(title)
    }

    private func load(_ key: Request) async {
        do {
            if inventory == nil {
                let scanned = try await DownloadInventory.scan(root: root)
                try Task.checkCancellation()
                inventory = scanned
            }
            guard let inventory else { return }
            if !key.filter.query.isEmpty { try await Task.sleep(for: .milliseconds(115)) }
            let page = try await inventory.matches(key.filter)
            guard !Task.isCancelled, key == request else { return }
            // Never include a hidden selection in the review or trash action.
            if !selected.isEmpty { selected.formIntersection(page.entries.map(\.id)) }
            matches = page
            applied = key
        } catch {
            if !Task.isCancelled { failure = error.localizedDescription }
        }
    }

    private func rescan(keepingReceipt: Bool = false) {
        guard !moving else { return }
        selected.removeAll()
        inventory = nil
        matches = .init()
        failure = nil
        if !keepingReceipt { receipt = nil }
        request.revision += 1
    }

    private func prepareReview() {
        guard canReview else { return }
        let chosen = matches.entries.filter { selected.contains($0.id) }
        guard !chosen.isEmpty else { return }
        review = Review(entries: chosen, bytes: chosen.reduce(into: UInt64.zero) { $0.addFileBytes($1.file.size) })
    }

    private func move(_ snapshot: Review) {
        guard ready, review?.id == snapshot.id else { return }
        review = nil
        moving = true
        processed = 0
        receipt = nil
        let engine = appState.cleaningEngine
        cleanTask = Task {
            let approved = Dictionary(uniqueKeysWithValues: snapshot.entries.map { ($0.id, $0) })
            let result = await CleanActions.executeUserClean(
                items: snapshot.entries.map(\.file), selectedItems: Set(approved.keys), engine: engine,
                verifyBeforeTrash: { approved[$0.url]?.isCurrent() == true },
                onProgress: { progress in
                    Task { @MainActor in
                        if moving { processed = max(processed, progress.processedItems) }
                    }
                })
            if result.removedCount > 0 {
                appState.localTrashRevision &+= 1
                appState.scanResultsStore.clear(.largeOldFiles)
            }
            let failed = result.errors.count
            let skipped = max(0, approved.count - result.removedCount - failed)
            receipt = L10n.format("已移到废纸篓 \(result.removedCount) 项，跳过 \(skipped) 项，失败 \(failed) 项。",
                                  "Moved \(result.removedCount) to Trash, skipped \(skipped), failed \(failed).")
            receiptWarning = failed > 0 || skipped > 0 || result.wasCancelled
            if result.wasCancelled {
                receipt = L10n.tr("操作已停止", "Operation stopped", "Операция остановлена") + " · " + (receipt ?? "")
            }
            if let error = result.errors.first { receipt = (receipt ?? "") + " " + error.error }
            moving = false
            cleanTask = nil
            rescan(keepingReceipt: true)
        }
    }
}

private struct DownloadRow: View {
    let entry: DownloadInventory.Entry
    let root: URL
    @Binding var selected: Set<URL>
    @Binding var preview: URL?
    let dateHelp: String

    private var folder: String {
        let base = SafetyGuard.canonicalizeMacOSFirmlinks(root.path)
        let parent = SafetyGuard.canonicalizeMacOSFirmlinks(entry.id.deletingLastPathComponent().path)
        guard PathExclusion.isInside(parent, root: base) else { return parent }
        let parents = parent.dropFirst(base.count).split(separator: "/").map(String.init)
        return ([L10n.tr("下载", "Downloads")] + parents).joined(separator: " / ")
    }

    var body: some View {
        let selectedHere = selected.contains(entry.id)
        HStack(spacing: 6) {
            Button {
                if selectedHere { selected.remove(entry.id) } else { selected.insert(entry.id) }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: selectedHere ? "checkmark.square.fill" : "square")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(selectedHere ? Color.managerAccent : .managerMuted)
                        .accessibilityHidden(true)
                    ManagerSymbol(entry.kind.icon).foregroundStyle(entry.kind.tint)
                        .frame(width: 30, height: 30)
                        .background(entry.kind.tint.opacity(0.11), in: RoundedRectangle(cornerRadius: 9))
                        .accessibilityLabel(entry.kind.title)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: entry.file.name).font(.body.weight(.medium)).truncationMode(.middle)
                        Text(verbatim: folder)
                            .font(.caption).foregroundStyle(Color.managerMuted).truncationMode(.head)
                    }
                    Spacer(minLength: 2)
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(entry.file.formattedSize).monospacedDigit()
                        Text(verbatim: entry.date.displayString(date: .numeric, time: .omitted))
                            .font(.caption).foregroundStyle(Color.managerMuted)
                            .help(dateHelp)
                    }.fixedSize()
                }.lineLimit(1).frame(minHeight: 46).contentShape(Rectangle())
            }
            .buttonStyle(.plain).help(entry.id.path(percentEncoded: false))
            .accessibilityAddTraits(selectedHere ? .isSelected : [])
            Button { preview = entry.id } label: { ManagerSymbol("eye") }
                .help(L10n.tr("预览文件", "Preview file")).accessibilityLabel(entry.file.name + " · " + L10n.tr("预览文件", "Preview file"))
            Button { NSWorkspace.shared.activateFileViewerSelecting([entry.id]) } label: { ManagerSymbol("folder") }
                .help(L10n.tr("在访达中显示", "Show in Finder")).accessibilityLabel(entry.file.name + " · " + L10n.tr("在访达中显示", "Show in Finder"))
        }
        .buttonStyle(ToolIconStyle(compact: true))
        .padding(.horizontal, 8).padding(.vertical, 2)
        .background(selectedHere ? Color.managerAccent.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 10))
        .modifier(ToolFeedback(radius: 10, tint: .managerAccent))
    }
}
