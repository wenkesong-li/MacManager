import AppKit
import SwiftUI
import MacCleanKit

struct UnusedAppsView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.moduleIsSelected) private var visible
    @State private var horizon: UnusedAppHorizon = .sixMonths
    @State private var query = ""
    @State private var records: [UnusedAppRecord] = []
    @State private var isLoading = true
    @State private var loadGeneration = 0
    @State private var loadedRevision: UInt64?

    private func filtered(_ apps: [UnusedAppRecord]) -> [UnusedAppRecord] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return apps }
        return apps.filter { app in
            [app.name, app.bundleIdentifier, app.path].contains { $0.localizedCaseInsensitiveContains(term) }
        }
    }

    var body: some View {
        // One definition of "unused": Spotlight usage, excluding Apple and running apps.
        let candidates = UnusedApps.unused(from: records, horizon: horizon)
        let apps = filtered(candidates)
        let unavailable = UnusedApps.usageDataUnavailable(in: records)
        VStack(spacing: 0) {
            HStack {
                ToolHeader(item: .unusedApps, subtitle: L10n.tr("按占用空间排序，选择应用可查看关联文件", "Sorted by disk space. Review associated files before uninstalling.", "По размеру. Проверьте файлы перед удалением."))
                Spacer()
                Button {
                    Task { await reload() }
                } label: {
                    Label(L10n.tr("刷新", "Refresh", "Обновить"), systemImage: "arrow.clockwise")
                }
                .buttonStyle(ToolActionStyle(.secondary))
                .disabled(isLoading)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)

            VStack(spacing: 0) {
                if !isLoading && !unavailable {
                    CatalogSearch(
                        query: $query,
                        placeholder: L10n.tr("搜索应用、标识符或路径", "Search apps, IDs or paths", "Поиск по имени, идентификатору или пути"),
                        visible: apps.count, total: candidates.count
                    ) {
                        Picker(L10n.tr("未使用时长", "Inactive for"), selection: $horizon) {
                            ForEach(UnusedAppHorizon.allCases) { h in
                                Text(h.label).tag(h)
                            }
                        }
                        .pickerStyle(.menu).labelsHidden().frame(width: 120)
                        .help(L10n.tr("选择未使用时长", "Choose an inactivity period"))
                    }
                    if !apps.isEmpty {
                        let size = apps.reduce(UInt64(0)) { sum, app in
                            let next = sum.addingReportingOverflow(app.totalBytes)
                            return next.overflow ? UInt64.max : next.partialValue
                        }
                        HStack {
                            Text(L10n.tr("应用与支持文件", "Apps and support files"))
                            Spacer()
                            Text(FileSizeFormatter.format(size))
                                .fontWeight(.semibold).monospacedDigit()
                                .foregroundStyle(Color.managerAccent)
                        }
                        .font(.callout).foregroundStyle(Color.managerMuted)
                        .padding(.horizontal, 16).padding(.vertical, 7)
                        .background(Color.managerAccent.opacity(0.05))
                    }
                }
                if isLoading {
                    VStack(spacing: 12) {
                        Spacer()
                        ProgressView().controlSize(.large)
                        Text(L10n.tr("正在查找未使用的应用…", "Looking for unused apps…", "Поиск неиспользуемых приложений…"))
                            .font(.system(size: 13))
                            .foregroundStyle(Color.managerMuted)
                        Spacer()
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if unavailable {
                    VStack(spacing: 8) {
                        Spacer()
                        Image(systemName: "magnifyingglass.circle")
                            .font(.system(size: 44)).foregroundStyle(Color.managerMuted)
                        Text(L10n.tr("Spotlight 没有应用的使用记录", "Spotlight has no usage history for your apps", "В Spotlight нет истории использования приложений"))
                            .font(.system(size: 13, weight: .medium))
                        Text(L10n.tr(
                            "无法判断哪些应用未被使用。请检查 Spotlight 索引是否已开启。",
                            "Mac Manager can't tell which apps are unused. Check that Spotlight indexing is turned on.",
                            "Невозможно определить неиспользуемые приложения. Проверьте, что индексация Spotlight включена."
                        ))
                        .font(.system(size: 12))
                        .foregroundStyle(Color.managerMuted)
                        Spacer()
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if !candidates.isEmpty && apps.isEmpty {
                    CatalogNoMatches { query = "" }
                } else if apps.isEmpty {
                    VStack {
                        Spacer()
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 44)).foregroundStyle(Color.managerAccent)
                        Text(L10n.tr("没有符合条件的应用", "No unused apps in this window", "Нет неиспользуемых приложений за этот период"))
                            .font(.headline).foregroundStyle(Color.managerMuted)
                        Spacer()
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List(apps) { app in
                        Button {
                            appState.openUninstaller(forAppPath: app.path)
                        } label: {
                            HStack(spacing: 12) {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: app.path))
                                    .resizable()
                                    .frame(width: 34, height: 34)
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(app.name)
                                            .font(.system(size: 13, weight: .medium)).lineLimit(1).truncationMode(.middle)
                                        if app.runsInBackground {
                                            Text(L10n.tr("后台", "Background", "Фоновое"))
                                                .font(.system(size: 10))
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 1)
                                                .background(.orange.opacity(0.2))
                                                .clipShape(Capsule())
                                        }
                                    }
                                    Text(subtitle(for: app))
                                        .font(.system(size: 11))
                                        .foregroundStyle(Color.managerMuted)
                                }
                                Spacer()
                                Text(FileSizeFormatter.format(app.totalBytes))
                                    .font(.callout.weight(.semibold)).monospacedDigit().fixedSize()
                                Image(systemName: "chevron.forward").foregroundStyle(Color.managerAccent)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 9)
                            .padding(.horizontal, 12)
                            .contentShape(Rectangle())
                        }
                        .listRowInsets(EdgeInsets())
                        .buttonStyle(.plain)
                        .modifier(ToolFeedback(radius: 8, tint: .managerAccent))
                        .contextMenu {
                            Button(L10n.tr("查看关联文件", "Review related files")) {
                                appState.openUninstaller(forAppPath: app.path)
                            }
                            Button(L10n.tr("在访达中显示", "Reveal in Finder")) {
                                NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: app.path)])
                            }
                        }
                        .help(L10n.tr("在卸载器中查看关联文件", "Review associated files in the uninstaller"))
                    }
                    .listStyle(.inset)
                    .scrollContentBackground(.hidden)
                }
            }
            .toolSurface()
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
        // The tab stays mounted. Refresh after an uninstall without rescanning
        // every application while a different module is in use.
        .onChange(of: visible ? appState.localTrashRevision : nil, initial: true) { _, revision in
            guard let revision, revision != loadedRevision else { return }
            Task { await reload() }
        }
        .respondsToModuleShortcuts(onScan: { Task { await reload() } }, canScan: !isLoading)
    }

    private func subtitle(for app: UnusedAppRecord) -> String {
        let last: String
        if let date = app.lastUsed {
            last = date.formatted(date: .abbreviated, time: .omitted)
        } else {
            last = L10n.tr("未知", "Unknown", "Неизвестно")
        }
        let support = FileSizeFormatter.format(app.supportBytes)
        let lastLabel = L10n.tr("上次打开", "Last opened", "Открывалось")
        let supportLabel = L10n.tr("支持文件", "Support files", "Файлы поддержки")
        return "\(lastLabel) \(last) · \(supportLabel) \(support)"
    }

    private func reload() async {
        loadedRevision = appState.localTrashRevision
        loadGeneration &+= 1
        let generation = loadGeneration
        isLoading = true
        let running = Set(NSWorkspace.shared.runningApplications.compactMap {
            $0.bundleURL?.path(percentEncoded: false)
        })
        let listed = await Task.detached {
            await UnusedAppsClient().records(runningAppPaths: running)
        }.value
        // A newer refresh started while this one ran: drop the stale result.
        guard generation == loadGeneration else { return }
        records = listed
        isLoading = false
    }
}
