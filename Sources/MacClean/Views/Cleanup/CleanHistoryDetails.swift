import AppKit
import MacCleanKit
import SwiftUI

struct CleanHistoryDetails: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppState.self) private var appState
    private let session: CleanHistorySession
    @State private var query: String
    @State private var preselect: Bool
    @State private var states: [UUID: HistoryFileRestore.Status] = [:]
    @State private var selected: Set<UUID> = []
    @State private var restored: Set<UUID> = []
    @State private var checking = true
    @State private var restoring = false
    @State private var refresh = 0
    @State private var confirm = false
    @State private var summary: CleanHistoryRestoreSummary?

    init(session: CleanHistorySession, query: String, preselect: Bool) {
        self.session = session
        _query = State(initialValue: query)
        _preselect = State(initialValue: preselect)
    }

    private var visibleItems: [CleanHistoryItem] {
        session.matching(query).filter { !restored.contains($0.id) }
    }

    private func eligible(_ items: [CleanHistoryItem]) -> Set<UUID> {
        Set(items.lazy.filter { states[$0.id] == .available }.map(\.id))
    }

    var body: some View {
        let items = visibleItems
        let available = eligible(items)
        // Always intersect with the visible list, even while a search or
        // refresh is publishing a new result. Never restore a hidden choice.
        let picked = items.filter { available.contains($0.id) && selected.contains($0.id) }
        let bytes = picked.reduce(into: UInt64.zero) { $0.addFileBytes($1.bytes) }
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(session.date.displayString(date: .abbreviated, time: .shortened))
                    .font(.title2.bold())
                Spacer()
                if checking || restoring { TaskSpinner() }
                Button { refresh &+= 1 } label: {
                    Label(L10n.tr("刷新", "Refresh", "Обновить"), managerSymbol: "arrow.clockwise")
                }
                .buttonStyle(ToolActionStyle(.secondary, compact: true))
                .disabled(checking || restoring)
            }
            if let omitted = session.omittedCount, omitted > 0 {
                Label(String(format: L10n.tr(
                    "这次清理太大，只能恢复前 %ld 项。其余 %ld 项仍在废纸篓中，可在访达里手动放回。",
                    "This clean was too large to track in full: only the first %ld items can be restored. The other %ld are still in the Trash, and you can put them back from Finder.",
                    "Эта очистка слишком большая: восстановить можно только первые %ld. Остальные (%ld) по-прежнему в Корзине, их можно вернуть через Finder."
                ), CleanHistoryStore.maxItemsPerSession, omitted), managerSymbol: "exclamationmark.triangle")
                .font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                ToolSearchField(L10n.tr("搜索完整路径", "Search full paths", "Поиск по пути"), text: $query)
                let all = !available.isEmpty && available.isSubset(of: selected)
                Button(all ? L10n.tr("取消全选", "Deselect All", "Снять всё")
                       : L10n.tr("全选", "Select All", "Выбрать всё")) {
                    selected = all ? [] : available
                }
                .buttonStyle(ToolActionStyle(.secondary, compact: true))
                .disabled(checking || available.isEmpty)
            }
            .disabled(restoring)
            List(items) { item in
                row(item)
            }
            .scrollContentBackground(.hidden)
            .overlay { if items.isEmpty && !checking { ToolEmptyState.search(text: query) } }
            .toolSurface()
            .disabled(checking || restoring)
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(CleanupStrings.selectionSummary(selected: picked.count, total: items.count))
                    Text(FileSizeFormatter.format(bytes)).foregroundStyle(Color.managerMuted)
                }.monospacedDigit()
                Spacer()
                Button(L10n.tr("完成", "Done", "Готово")) { dismiss() }
                    .buttonStyle(ToolActionStyle(.secondary)).keyboardShortcut(.cancelAction)
                    .disabled(restoring)
                Button(L10n.tr("恢复", "Restore", "Восстановить")) { confirm = true }
                    .buttonStyle(ToolActionStyle(.primary))
                    .disabled(checking || restoring || picked.isEmpty)
            }
        }
        .padding(20)
        .frame(minWidth: 520, idealWidth: 650, minHeight: 340, idealHeight: 460)
        .interactiveDismissDisabled(restoring)
        .onChange(of: query) { _, _ in
            preselect = false
            selected.formIntersection(eligible(visibleItems))
        }
        .onChange(of: appState.localTrashRevision) { _, _ in
            if !restoring { refresh &+= 1 }
        }
        .task(id: refresh) { await inspect() }
        .alert(L10n.tr("恢复所选项目？", "Restore selected items?"), isPresented: $confirm) {
            Button(L10n.tr("取消", "Cancel", "Отмена"), role: .cancel) {}
            Button(L10n.tr("恢复", "Restore", "Восстановить")) { restore(picked) }
        } message: {
            Text(CleanupStrings.itemCount(picked.count) + " · " + FileSizeFormatter.format(bytes) + "\n\n" + L10n.tr(
                "每一项都会放回原位置。原位置已有的文件绝不会被覆盖。",
                "Each item goes back to its original place. A file already at that place is never overwritten.",
                "Каждый элемент вернётся на прежнее место. Файл, который уже там лежит, никогда не перезаписывается."
            ))
        }
        .alert(L10n.tr("恢复完成", "Restore finished", "Восстановление завершено"),
               isPresented: Binding(get: { summary != nil }, set: { if !$0 { summary = nil } }),
               presenting: summary) { _ in
            Button(L10n.tr("好", "OK"), role: .cancel) {
                if restored.count == session.items.count { dismiss() }
            }
        } message: { result in
            Text(summaryMessage(result))
        }
    }

    private func row(_ item: CleanHistoryItem) -> some View {
        let status = states[item.id]
        let title = L10n.tr("在访达中显示", "Reveal in Finder")
        return HStack(spacing: 8) {
            let description = VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: (item.originalPath as NSString).lastPathComponent)
                    .fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                Text(verbatim: item.originalPath).foregroundStyle(Color.managerMuted)
                    .lineLimit(1).truncationMode(.middle).help(item.originalPath)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if status == .available {
                Toggle(isOn: Binding(
                    get: { selected.contains(item.id) },
                    set: { checked in
                        if checked { selected.insert(item.id) } else { selected.remove(item.id) }
                    }
                )) { description }
                .toggleStyle(ToolRowToggleStyle())
            } else {
                HStack(spacing: 10) {
                    ManagerSymbol("minus.circle")
                        .foregroundStyle(Color.managerMuted).frame(width: 18).accessibilityHidden(true)
                    description
                }
                .padding(.horizontal, 6)
            }
            VStack(alignment: .trailing, spacing: 3) {
                Text(FileSizeFormatter.format(item.bytes)).monospacedDigit()
                if let status {
                    Text(status.label).font(.caption)
                        .foregroundStyle(status == .available ? Color.managerAccent : Color.managerMuted)
                }
            }
            Button { reveal(item) } label: { ManagerSymbol("folder") }
                .buttonStyle(ToolIconStyle())
                .disabled(status != .available && status != .occupied)
                .accessibilityLabel(title)
                .help(title + " · " + item.trashPath)
        }
        .padding(.vertical, 4)
    }

    private func inspect() async {
        checking = true
        let remaining = session.items.filter { !restored.contains($0.id) }
        let worker = Task.detached {
            var results: [UUID: HistoryFileRestore.Status] = [:]
            for item in remaining {
                if Task.isCancelled { break }
                results[item.id] = HistoryFileRestore.check(item)
            }
            return results
        }
        let result = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
        guard !Task.isCancelled else { return }
        states = result
        let available = eligible(visibleItems)
        selected = preselect ? available : selected.intersection(available)
        preselect = false
        checking = false
    }

    private func reveal(_ item: CleanHistoryItem) {
        Task {
            let status = await Task.detached { HistoryFileRestore.check(item) }.value
            guard !restoring, !restored.contains(item.id) else { return }
            states[item.id] = status
            if status != .available { selected.remove(item.id) }
            guard status == .available || status == .occupied else { return }
            NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: HistoryFileRestore.path(item.trashPath))])
        }
    }

    private func restore(_ items: [CleanHistoryItem]) {
        guard !items.isEmpty, !restoring, !checking else { return }
        let subset = CleanHistorySession(id: session.id, date: session.date, items: items)
        restoring = true
        Task {
            defer { restoring = false }
            guard let activity = try? await AppOperationActivity.shared.begin() else { return }
            defer { AppOperationActivity.shared.end(activity) }
            let result = await Task.detached { CleanHistoryRecorder.restore(subset) }.value
            if result.restored > 0 { appState.localTrashRevision &+= 1 }
            restored.formUnion(result.restoredItemIDs)
            selected.removeAll()
            summary = result
            refresh &+= 1
        }
    }

    private func summaryMessage(_ result: CleanHistoryRestoreSummary) -> String {
        var lines = [String(format: L10n.tr("已恢复：%ld", "Restored: %ld", "Восстановлено: %ld"), result.restored)]
        if result.emptied > 0 {
            lines.append(HistoryFileRestore.Status.missing.label + " · " + CleanupStrings.itemCount(result.emptied))
        }
        if result.reappeared > 0 {
            lines.append(String(format: L10n.tr(
                "原位置已有文件，已跳过：%ld", "Skipped, original place taken: %ld", "Пропущено, место занято: %ld"
            ), result.reappeared))
        }
        if result.failed > 0 {
            lines.append(String(format: L10n.tr(
                "无法恢复：%ld", "Couldn't restore: %ld", "Не удалось восстановить: %ld"
            ), result.failed))
        }
        return lines.joined(separator: "\n")
    }
}

private extension HistoryFileRestore.Status {
    var label: String {
        switch self {
        case .available: L10n.tr("可恢复", "Ready to restore")
        case .occupied: L10n.tr("原位置已占用", "Original path occupied")
        case .missing: L10n.tr("废纸篓中未找到", "Not found in Trash")
        case .unverified: L10n.tr("无法验证", "Unable to verify")
        case .restored: L10n.tr("恢复完成", "Restore finished", "Восстановление завершено")
        }
    }
}
