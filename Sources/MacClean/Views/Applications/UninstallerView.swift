import SwiftUI
import AppKit
import MacCleanKit

struct UninstallerView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.layoutDirection) private var layoutDirection
    @State private var apps: [AppInfo] = []
    @State private var selectedApp: AppInfo?
    @State private var associatedFiles: [FileItem] = []
    @State private var selectedFiles: Set<URL> = []
    @State private var isLoading = true
    @State private var isLoadingFiles = false
    @State private var associationTask: Task<Void, Never>?
    @State private var isUninstalling = false
    @State private var isResetting = false
    @State private var appPendingUninstall: AppInfo?
    @State private var appPendingReset: AppInfo?
    @State private var uninstallError: String?
    @State private var resetError: String?
    @State private var filter: AppFilter = .all
    @State private var searchText = ""

    enum AppFilter: String, CaseIterable {
        case all = "全部"
        case unused = "未使用"
        case thirdParty = "第三方"

        var label: String { L10n.tr(rawValue) }
    }

    private var busy: Bool { isUninstalling || isResetting }
    private var canRefresh: Bool {
        !isLoading && !busy && appPendingUninstall == nil && appPendingReset == nil
    }

    private let discovery = AppDiscovery()
    private let pathFinder = AppPathFinder()
    private let safetyGuard = SafetyGuard()

    /// HSplitView wraps NSSplitView, which ignores SwiftUI's right-to-left
    /// layout: in Farsi it squeezed the details pane into a thin column. A
    /// plain HStack mirrors correctly, so right-to-left languages use that.
    @ViewBuilder
    private var splitPanes: some View {
        if layoutDirection == .rightToLeft {
            HStack(spacing: 0) {
                appList
                    .frame(minWidth: 185, idealWidth: 265, maxWidth: 300)
                Divider()
                detailPane
                    .frame(maxWidth: .infinity)
            }
        } else {
            HSplitView {
                appList
                    .frame(minWidth: 185, idealWidth: 275, maxWidth: 332)
                detailPane
                    .frame(minWidth: 300)
            }
        }
    }

    @ViewBuilder
    private var detailPane: some View {
        if let app = selectedApp {
            appDetailView(app)
                .frame(minWidth: 280, maxWidth: .infinity)
        } else {
            VStack {
                Spacer()
                Image(systemName: "rectangle.split.2x1")
                    .font(.system(size: 36, weight: .light))
                    .foregroundStyle(.secondary)
                Text(L10n.tr("选择一个应用以查看相关文件", "Select an app to see its files", "Выберите приложение, чтобы увидеть связанные с ним файлы"))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)
                    .font(.system(size: 13))
                Spacer()
            }
            .frame(maxWidth: .infinity)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                ToolHeader(item: .uninstaller, subtitle: L10n.tr("彻底移除应用及其残留文件", "Completely remove apps and their leftover files", "Полностью удаляйте приложения и оставшиеся после них файлы"))
                Spacer()
                Button(action: refreshApps) {
                    Label(L10n.tr("刷新", "Refresh", "Обновить"), systemImage: "arrow.clockwise")
                }
                .buttonStyle(ToolActionStyle(.secondary))
                .disabled(!canRefresh)
                .help(L10n.tr("重新读取已安装的应用", "Reload installed apps", "Обновить список приложений"))
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)

            if isLoading {
                Spacer()
                VStack(spacing: 12) {
                    ProgressView()
                        .controlSize(.large)
                        .tint(.primary)
                    Text(L10n.tr("正在发现已安装应用...", "Discovering installed apps...", "Поиск установленных приложений..."))
                        .font(.system(size: 13))
                        .foregroundStyle(.primary.opacity(0.6))
                }
                Spacer()
            } else {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField(L10n.tr("搜索应用、标识符或路径", "Search apps, IDs or paths", "Поиск по имени, идентификатору или пути"), text: $searchText)
                        .textFieldStyle(.plain)
                    if !searchText.isEmpty {
                        Button { searchText = "" } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(ToolIconStyle())
                            .accessibilityLabel(L10n.tr("清除搜索", "Clear search", "Очистить поиск"))
                    }
                    Text(filteredApps.count, format: .number)
                        .monospacedDigit().foregroundStyle(.secondary)

                    Picker(L10n.tr("筛选", "Filter", "Фильтр"), selection: $filter) {
                        ForEach(AppFilter.allCases, id: \.self) { f in
                            Text(f.label).tag(f)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 240)
                }
                .disabled(busy)
                .padding(12)
                .toolSurface()
                .padding(.horizontal, 24)
                .padding(.bottom, 12)

                splitPanes
                    .clipShape(RoundedRectangle(cornerRadius: 17))
                    .toolSurface()
                    .padding(.horizontal, 24)
                    .padding(.bottom, 24)
            }
        }
        .task { await loadApps() }
        .respondsToModuleShortcuts(onScan: refreshApps, canScan: canRefresh)
        .onChange(of: filteredApps.map(\.id)) { _, visible in
            if !busy, let current = selectedApp, !visible.contains(current.id) {
                clearSelection()
            }
        }
        .onChange(of: appState.pendingUninstallerAppPath) { _, path in
            guard let path else { return }
            selectPendingApp(path: path)
        }
        .onChange(of: busy) { _, working in
            if !working, let path = appState.pendingUninstallerAppPath { selectPendingApp(path: path) }
        }
        // Attached to the top-level body (not the conditionally-rendered
        // detail pane) so the confirmation can't be torn down mid-present
        // when selectedApp changes. `appPendingUninstall` is the anchor.
        .alert(L10n.tr("将 \(appPendingUninstall?.name ?? "此应用") 移到废纸篓？", "Move \(appPendingUninstall?.name ?? "this app") to the Trash?", "Переместить \(appPendingUninstall?.name ?? "это приложение") в Корзину?"),
               isPresented: Binding(get: { appPendingUninstall != nil },
                                    set: { if !$0 { appPendingUninstall = nil } }),
               presenting: appPendingUninstall) { app in
            Button(L10n.tr("取消", "Cancel", "Отмена"), role: .cancel) { appPendingUninstall = nil }
            Button(L10n.tr("移到废纸篓", "Move to Trash", "Переместить в Корзину"), role: .destructive) {
                let target = app; appPendingUninstall = nil; uninstall(target)
            }
        } message: { app in
            Text(L10n.tr("\(app.name) 及其关联文件将被移到废纸篓。如有需要，你可以从废纸篓恢复。", "\(app.name) and its associated files will be moved to the Trash. You can restore them from the Trash if needed.", "Приложение \(app.name) и связанные с ним файлы будут перемещены в Корзину. При необходимости их можно восстановить."))
        }
        .alert(L10n.tr("卸载", "Uninstall"),
               isPresented: Binding(get: { uninstallError != nil },
                                    set: { if !$0 { uninstallError = nil } })) {
            Button(L10n.tr("好", "OK"), role: .cancel) { uninstallError = nil }
        } message: {
            Text(uninstallError ?? "")
        }
        .alert(
            L10n.tr(
                "将 \(appPendingReset?.name ?? "此应用") 恢复为默认设置？",
                "Reset \(appPendingReset?.name ?? "this app") to defaults?",
                "Сбросить \(appPendingReset?.name ?? "это приложение") к настройкам по умолчанию?"
            ),
            isPresented: Binding(get: { appPendingReset != nil },
                                 set: { if !$0 { appPendingReset = nil } }),
            presenting: appPendingReset
        ) { app in
            Button(L10n.tr("取消", "Cancel", "Отмена"), role: .cancel) { appPendingReset = nil }
            Button(L10n.tr("恢复默认", "Reset to Defaults", "Сбросить настройки"), role: .destructive) {
                let target = app; appPendingReset = nil; resetToDefaults(target)
            }
        } message: { app in
            let plan = AppReset.plan(app: app, associatedFiles: associatedFiles, selectedFiles: selectedFiles)
            let count = plan?.items.count ?? 0
            let bytes = plan?.items.reduce(0 as UInt64) { $0 + $1.size } ?? 0
            Text(L10n.tr(
                "将把 \(app.name) 的缓存、偏好设置和保存的状态（\(count) 项，\(FileSizeFormatter.format(bytes))）移到废纸篓。应用本身会保留。若应用正在运行，请先退出，否则它可能会重新写入这些文件。",
                "Caches, preferences, and saved state for \(app.name) (\(count) items, \(FileSizeFormatter.format(bytes))) will be moved to the Trash. The app stays installed. Quit the app first if it is running, or it may rewrite these files.",
                "Кэш, настройки и сохранённое состояние \(app.name) (\(count) \(L10n.russianPlural(count, one: "объект", few: "объекта", many: "объектов")), \(FileSizeFormatter.format(bytes))) будут перемещены в Корзину. Само приложение останется. Если оно запущено, сначала закройте его — иначе файлы могут быть записаны заново."
            ))
        }
        .alert(L10n.tr("恢复默认", "Reset to Defaults", "Сброс настроек"),
               isPresented: Binding(get: { resetError != nil },
                                    set: { if !$0 { resetError = nil } })) {
            Button(L10n.tr("好", "OK"), role: .cancel) { resetError = nil }
        } message: {
            Text(resetError ?? "")
        }
    }

    private var filteredApps: [AppInfo] {
        var filtered = apps
        switch filter {
        case .all: break
        case .unused: filtered = filtered.filter(\.isUnused)
        case .thirdParty: filtered = filtered.filter { !$0.isAppleApp }
        }
        let term = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !term.isEmpty {
            filtered = filtered.filter {
                $0.name.localizedCaseInsensitiveContains(term) ||
                $0.bundleIdentifier.localizedCaseInsensitiveContains(term) ||
                $0.path.path(percentEncoded: false).localizedCaseInsensitiveContains(term)
            }
        }
        return filtered
    }

    private var appList: some View {
        List {
            ForEach(filteredApps) { app in
                Button {
                    guard selectedApp?.id != app.id else { return }
                    selectedApp = app
                    loadAssociatedFiles(for: app)
                } label: {
                    HStack(spacing: 10) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: app.path.path(percentEncoded: false)))
                            .resizable()
                            .frame(width: 34, height: 34)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(app.name)
                                .font(.system(size: 13, weight: .medium))
                                .lineLimit(1).truncationMode(.middle)
                            Text(app.formattedSize)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        if app.isUnused {
                            Text(L10n.tr("未使用", "Unused", "Не используется"))
                                .font(.system(size: 10))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(.orange.opacity(0.2))
                                .clipShape(Capsule())
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 8)
                    .background(selectedApp?.id == app.id ? Color.accentColor.opacity(0.16) : .clear,
                                in: RoundedRectangle(cornerRadius: 9))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .listRowInsets(EdgeInsets())
                .disabled(busy)
                .help(app.path.path(percentEncoded: false))
                .accessibilityAddTraits(selectedApp?.id == app.id ? .isSelected : [])
            }
        }
        .listStyle(.inset)
        .scrollContentBackground(.hidden)
        .overlay {
            if filteredApps.isEmpty {
                ContentUnavailableView {
                    Label(L10n.tr("没有找到应用", "No applications found", "Приложений не найдено"),
                          systemImage: "magnifyingglass")
                } actions: {
                    if !apps.isEmpty {
                        Button(L10n.tr("显示全部应用", "Show all apps", "Все приложения")) {
                            filter = .all
                            searchText = ""
                        }
                        .buttonStyle(ToolActionStyle(.secondary, compact: true))
                        .disabled(busy)
                    }
                }
            }
        }
    }

    private func appDetailView(_ app: AppInfo) -> some View {
        VStack(spacing: 12) {
            HStack {
                Image(nsImage: NSWorkspace.shared.icon(forFile: app.path.path(percentEncoded: false)))
                    .resizable()
                    .frame(width: 44, height: 44)

                VStack(alignment: .leading, spacing: 2) {
                    Text(app.name).font(.headline)
                        .lineLimit(1).truncationMode(.middle).help(app.name)
                    Text(app.bundleIdentifier).font(.caption).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.middle).help(app.bundleIdentifier)
                    if let version = app.version {
                        Text("v\(version)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer()
                Text(app.formattedSize).monospacedDigit().font(.headline).fixedSize()
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            appActions(app).padding(.horizontal, 16)
            Divider()

            if isLoadingFiles {
                Spacer()
                ProgressView(L10n.tr("正在查找关联文件...", "Finding associated files...", "Поиск связанных файлов..."))
                    .tint(.secondary)
                    .font(.system(size: 12))
                Spacer()
            } else if !associatedFiles.isEmpty {
                let totalSize = associatedFiles.reduce(0 as UInt64) { $0 + $1.size }
                Text(L10n.tr("\(associatedFiles.count) 个关联文件（\(FileSizeFormatter.format(totalSize))）", "\(associatedFiles.count) associated files (\(FileSizeFormatter.format(totalSize)))", "\(associatedFiles.count) \(L10n.russianPlural(associatedFiles.count, one: "связанный файл", few: "связанных файла", many: "связанных файлов")) (\(FileSizeFormatter.format(totalSize)))"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)

                List(associatedFiles) { file in
                    Toggle(isOn: Binding(
                        get: { selectedFiles.contains(file.url) },
                        set: { on in
                            if on { selectedFiles.insert(file.url) }
                            else { selectedFiles.remove(file.url) }
                        }
                    )) {
                        HStack(spacing: 8) {
                            Image(systemName: file.isDirectory ? "folder" : "doc")
                                .foregroundStyle(.secondary)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(file.name).font(.callout).lineLimit(1).truncationMode(.middle)
                                Text(file.url.deletingLastPathComponent().path(percentEncoded: false))
                                    .font(.caption).foregroundStyle(.secondary)
                                    .lineLimit(1).truncationMode(.middle)
                            }
                            Spacer(minLength: 0)
                            Text(file.formattedSize)
                                .font(.caption.monospacedDigit()).fixedSize()
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 6)
                    }
                    .toggleStyle(ToolRowToggleStyle())
                    .help(file.url.path(percentEncoded: false))
                    .disabled(busy)
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
                .environment(\.defaultMinListRowHeight, 42)
            } else {
                Spacer()
                Text(L10n.tr("未找到关联文件", "No associated files found", "Связанные файлы не найдены"))
                    .foregroundStyle(.secondary)
                    .font(.system(size: 12))
                Spacer()
            }
        }
    }

    @ViewBuilder
    private func appActions(_ app: AppInfo) -> some View {
        if busy {
            HStack {
                ProgressView().controlSize(.small)
                Text(isResetting
                     ? L10n.tr("正在恢复默认…", "Resetting…", "Сброс…")
                     : L10n.tr("正在卸载…", "Uninstalling…", "Удаление…"))
            }
            .foregroundStyle(.secondary).frame(height: 34)
        } else {
            let protected = safetyGuard.isProtectedApp(app.bundleIdentifier)
            let canReset = AppReset.plan(app: app, associatedFiles: associatedFiles, selectedFiles: selectedFiles) != nil
            VStack(alignment: .leading, spacing: 8) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) { actionButtons(app, protected: protected, canReset: canReset) }
                        .fixedSize(horizontal: true, vertical: false)
                    VStack(alignment: .trailing, spacing: 6) { actionButtons(app, protected: protected, canReset: canReset) }
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
                if protected {
                    Label(L10n.tr("系统保护的应用无法卸载。", "Protected system apps cannot be uninstalled."), systemImage: "lock")
                } else if !isLoadingFiles && !canReset {
                    Label(L10n.tr("未选中可重置的缓存、偏好设置或应用状态。", "No resettable caches, preferences or app state selected."), systemImage: "info.circle")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func actionButtons(_ app: AppInfo, protected: Bool, canReset: Bool) -> some View {
        Button { appPendingReset = app } label: {
            Label(L10n.tr("恢复默认", "Reset to Defaults", "Сбросить настройки"), systemImage: "arrow.counterclockwise")
        }
        .buttonStyle(ToolActionStyle(.secondary))
        .disabled(isLoadingFiles || !canReset)
        .help(L10n.tr(
            "清除缓存、偏好设置和保存的状态，保留应用本身。",
            "Clears caches, preferences, and saved state. The app stays installed.",
            "Очищает кэш, настройки и сохранённое состояние. Само приложение остаётся."
        ))
        if !protected {
            Button { appPendingUninstall = app } label: {
                Label(L10n.tr("卸载", "Uninstall", "Удалить"), systemImage: "trash")
            }
            .buttonStyle(ToolActionStyle(.destructive))
            .disabled(isLoadingFiles)
        }
    }

    private func resetToDefaults(_ app: AppInfo) {
        guard !busy, !isLoadingFiles, selectedApp?.id == app.id else { return }
        guard let plan = AppReset.plan(
            app: app,
            associatedFiles: associatedFiles,
            selectedFiles: selectedFiles
        ) else { return }

        isResetting = true
        Task {
            let result = await CleanActions.executeUserClean(
                items: plan.items,
                selectedItems: plan.selection,
                engine: appState.cleaningEngine
            )
            if !result.errors.isEmpty {
                resetError = L10n.tr(
                    "恢复 \(app.name) 的默认设置时部分项目失败（\(result.errors.count) 个）。请确认应用已退出后重试。",
                    "Some items couldn't be reset for \(app.name) (\(result.errors.count)). Quit the app if it is running and try again.",
                    "Не удалось сбросить часть данных \(app.name) (\(result.errors.count)). Закройте приложение, если оно запущено, и повторите попытку."
                )
            }
            loadAssociatedFiles(for: app)
            isResetting = false
        }
    }

    private func refreshApps() {
        guard canRefresh else { return }
        // The module stays mounted between sidebar visits. A refreshed app
        // may have replaced an old bundle at the same path.
        isLoading = true
        clearSelection()
        Task { await loadApps() }
    }

    private func loadApps() async {
        apps = await discovery.discoverApps()
        isLoading = false
        if let path = appState.pendingUninstallerAppPath {
            selectPendingApp(path: path)
        }
    }

    private func selectPendingApp(path: String) {
        guard !isLoading, !busy else { return }
        // Consume the request either way, so a stale path (app removed since
        // Unused Apps listed it) can't select something on a later visit.
        appState.pendingUninstallerAppPath = nil
        guard let match = apps.first(where: {
            $0.path.path == URL(fileURLWithPath: path).path
        }) else { return }
        selectedApp = match
        loadAssociatedFiles(for: match)
        filter = .all
        searchText = ""
    }

    private func clearSelection() {
        associationTask?.cancel()
        associationTask = nil
        selectedApp = nil
        associatedFiles = []
        selectedFiles = []
        isLoadingFiles = false
    }

    private func loadAssociatedFiles(for app: AppInfo) {
        associationTask?.cancel()
        isLoadingFiles = true
        associatedFiles = []
        selectedFiles = []
        let finder = pathFinder
        associationTask = Task {
            // Coalesce rapid row changes before walking large library folders.
            try? await Task.sleep(for: .milliseconds(100))
            guard !Task.isCancelled else { return }
            let files = await Task.detached(priority: .userInitiated) {
                finder.findAssociatedFiles(for: app)
            }.value
            guard !Task.isCancelled, selectedApp?.id == app.id else { return }
            associatedFiles = files
            selectedFiles = Set(files.map(\.url))
            isLoadingFiles = false
            associationTask = nil
        }
    }

    private func uninstall(_ app: AppInfo) {
        guard !busy, !isLoadingFiles, selectedApp?.id == app.id else { return }

        // Build the validated plan. Refuses protected system apps (bundle-id
        // check that SafetyGuard.validatePath can't do) and routes the app
        // bundle through the same validated, logged, trash-first engine as its
        // leftovers, instead of a raw try? trashItem that skipped every guard.
        guard let plan = AppUninstaller.plan(
            app: app,
            associatedFiles: associatedFiles,
            selectedFiles: selectedFiles,
            safetyGuard: safetyGuard
        ) else {
            uninstallError = L10n.tr(
                "\(app.name) 是受保护的系统应用，无法移除。",
                "\(app.name) is a protected system app and can't be removed.")
            return
        }

        isUninstalling = true
        Task {
            let result = await CleanActions.executeUserClean(
                items: plan.items,
                selectedItems: plan.selection,
                engine: appState.cleaningEngine
            )
            // Surface failures instead of silently swallowing them: if the
            // bundle or a leftover couldn't be removed, tell the user.
            if !result.errors.isEmpty {
                uninstallError = L10n.tr(
                    "移除 \(app.name) 时部分项目失败（\(result.errors.count) 个）。请查看该应用是否仍在，如仍在可重试。",
                    "Some items couldn't be removed while uninstalling \(app.name) (\(result.errors.count)). Check whether the app is still there and try again.")
            }
            await loadApps()
            clearSelection()
            isUninstalling = false
        }
    }
}
