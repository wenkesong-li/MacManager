import MacCleanKit
import SwiftUI

struct CleanHistoryView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.moduleIsSelected) private var visible
    @State private var sessions: [CleanHistorySession] = []
    @State private var matches: [CleanHistorySession] = []
    @State private var query = ""
    @State private var revision = 0
    @State private var loadedRevision: Int?
    @State private var displayed: Search?
    @State private var confirmClear = false
    @State private var details: Review?

    private struct Search: Equatable {
        let revision: Int
        let query: String
    }

    private var request: Search { Search(revision: revision, query: query) }
    private var loading: Bool { displayed != request }

    private struct Review: Identifiable {
        let session: CleanHistorySession
        let query: String
        let preselect: Bool
        var id: UUID { session.id }
    }

    var body: some View {
        VStack(spacing: 12) {
            ToolHeadingLayout {
                ToolHeader(item: .cleanHistory, subtitle: L10n.tr(
                    "从废纸篓批量恢复。已清空或原路径被占用的项目将跳过。",
                    "Restore from Trash. Missing items and occupied paths are skipped.",
                    "Возврат из Корзины. Отсутствующие файлы и занятые пути пропускаются."))
                if loading && !matches.isEmpty { TaskSpinner() }
                Button { confirmClear = true } label: {
                    Label(L10n.tr("清除历史", "Clear History", "Очистить историю"), managerSymbol: "trash.slash")
                }
                .buttonStyle(ToolIconStyle(destructive: true))
                .disabled(sessions.isEmpty || loading || !query.isEmpty)
                .labelStyle(.iconOnly)
                .help(L10n.tr("清除历史", "Clear History", "Очистить историю"))
                Button { revision &+= 1 } label: {
                    Label(L10n.tr("刷新", "Refresh", "Обновить"), managerSymbol: "arrow.clockwise")
                }
                .buttonStyle(ToolActionStyle(.secondary))
                .disabled(loading)
            }
            ToolSearchField(L10n.tr("搜索完整路径", "Search full paths", "Поиск по пути"), text: $query)
            Group {
                if loading && matches.isEmpty {
                    CatalogActivity(L10n.tr("正在加载项目...", "Loading items...", "Загрузка объектов..."))
                } else if sessions.isEmpty {
                    ToolEmptyState(
                        L10n.tr("暂无可恢复的清理记录", "No cleans to restore yet", "Пока нет очисток для восстановления"),
                        symbol: "clock.arrow.circlepath",
                        description: Text(L10n.tr("清理后可在这里查看记录并核对原路径。", "Review original paths here after cleanup.", "После очистки здесь можно проверить исходные пути.")))
                } else if matches.isEmpty {
                    ToolEmptyState.search(text: query)
                } else {
                    List(matches) { session in
                        sessionRow(session)
                    }
                    .listStyle(.inset)
                    .scrollContentBackground(.hidden)
                    .disabled(loading)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .toolSurface()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        .onChange(of: visible) { _, active in if active { revision &+= 1 } }
        .onChange(of: appState.localTrashRevision) { _, _ in if visible { revision &+= 1 } }
        .task(id: request) {
            let search = request
            if loadedRevision != search.revision {
                let loaded = await Task.detached { CleanHistoryRecorder.load() }.value
                guard !Task.isCancelled, search == request else { return }
                sessions = loaded
                loadedRevision = search.revision
            }
            if !search.query.isEmpty {
                do { try await Task.sleep(for: .milliseconds(140)) } catch { return }
            }
            await filter(search)
        }
        .sheet(item: $details, onDismiss: { revision &+= 1 }) { review in
            CleanHistoryDetails(session: review.session, query: review.query, preselect: review.preselect)
        }
        .alert(
            L10n.tr("清除清理历史？", "Clear clean history?", "Очистить историю очистки?"),
            isPresented: $confirmClear
        ) {
            Button(L10n.tr("取消", "Cancel", "Отмена"), role: .cancel) {}
            Button(L10n.tr("清除", "Clear", "Очистить"), role: .destructive) {
                CleanHistoryRecorder.clear()
                revision &+= 1
            }
        } message: {
            Text(L10n.tr(
                "这只会忘掉恢复记录，废纸篓里的文件不会被动。之后就不能一键恢复这些清理了。",
                "This only forgets the restore list. Nothing in the Trash is touched, but these cleans can no longer be restored in one click.",
                "Это удалит только список для восстановления. Файлы в Корзине останутся, но вернуть эти очистки одним нажатием будет нельзя."
            ))
        }
    }

    private func filter(_ search: Search) async {
        let snapshot = sessions
        let filtered = await Task.detached {
            snapshot.compactMap { session -> CleanHistorySession? in
                let items = session.matching(search.query)
                guard !items.isEmpty else { return nil }
                return CleanHistorySession(id: session.id, date: session.date, items: items, omittedCount: session.omittedCount)
            }
        }.value
        guard !Task.isCancelled, search == request else { return }
        matches = filtered
        displayed = search
    }

    private func sessionRow(_ result: CleanHistorySession) -> some View {
        HStack(spacing: 12) {
            Button { review(result, preselect: false) } label: {
                HStack(spacing: 12) {
                    ManagerSymbol("clock.arrow.circlepath")
                        .font(.title3).foregroundStyle(.teal)
                        .frame(width: 38, height: 38)
                        .background(.teal.opacity(0.12), in: Circle())
                    VStack(alignment: .leading, spacing: 4) {
                        Text(result.date.displayString(date: .abbreviated, time: .shortened))
                            .font(.system(size: 13, weight: .medium))
                        Text(CleanupStrings.itemCount(result.items.count) + " · " + FileSizeFormatter.format(result.totalBytes))
                            .foregroundStyle(.secondary)
                        if let first = result.items.first {
                            Text(verbatim: first.originalPath).font(.caption).foregroundStyle(Color.managerMuted)
                                .lineLimit(1).truncationMode(.middle).help(first.originalPath)
                        }
                        if result.isPartial {
                            Label(L10n.tr("部分可恢复", "Partly restorable", "Восстанавливается частично"),
                                  managerSymbol: "exclamationmark.triangle")
                                .font(.caption).foregroundStyle(.orange)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .modifier(ToolFeedback(radius: 8, tint: .managerAccent))
            .help(L10n.tr("查看文件", "View files", "Файлы"))
            Button(L10n.tr("查看文件", "View files", "Файлы")) { review(result, preselect: false) }
                .buttonStyle(ToolActionStyle(.secondary, compact: true))
            Button(L10n.tr("恢复", "Restore", "Восстановить")) { review(result, preselect: true) }
                .buttonStyle(ToolActionStyle(.primary, compact: true))
        }
        .monospacedDigit()
    }

    private func review(_ result: CleanHistorySession, preselect: Bool) {
        guard !loading, let session = sessions.first(where: { $0.id == result.id }) else { return }
        details = Review(session: session, query: query, preselect: preselect)
    }
}

extension CleanHistorySession {
    func matching(_ query: String) -> [CleanHistoryItem] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return items }
        return items.filter { $0.originalPath.localizedStandardContains(term) || $0.trashPath.localizedStandardContains(term) }
    }
}
