import SwiftUI
import AppKit
import MacCleanKit

struct UninstallerView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.layoutDirection) private var layoutDirection
    @State private var apps: [AppInfo] = []
    @State private var sharingIndex = AppSharingIndex(apps: [])
    @State private var sharedFiles: [URL: [AppInfo]] = [:]
    @State private var selectedApp: AppInfo?
    @State private var returnToRow: UUID?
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

    @State private var largestFirst = false

    enum AppFilter: String, CaseIterable {
        case all = "全部"
        case thirdParty = "第三方"
        case apple = "Apple"

        var label: String {
            switch self {
            case .all: L10n.tr("全部", "All")
            case .thirdParty: L10n.tr("第三方", "Third-party")
            case .apple: "Apple"
            }
        }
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
                    .frame(minWidth: 335)
            }
        }
    }

    @ViewBuilder
    private var detailPane: some View {
        if let app = selectedApp {
            appDetailView(app)
                .frame(minWidth: 280, maxWidth: .infinity)
        } else {
            VStack(spacing: 10) {
                Spacer()
                ManagerSymbol("square.grid.2x2")
                    .font(.system(size: 28, weight: .medium))
                    .foregroundStyle(Color.managerAccent)
                let bytes = filteredApps.reduce(UInt64(0)) { Self.combinedSize($0, $1.size) }
                Text(FileSizeFormatter.format(bytes)).font(.title.bold()).monospacedDigit()
                Text(L10n.tr("列表中应用的安装大小", "Installation size of listed apps"))
                    .foregroundStyle(Color.managerMuted)
                    .multilineTextAlignment(.center)
                Divider().frame(maxWidth: 180).padding(.vertical, 6)
                Text(L10n.tr("选择一个应用以查看相关文件", "Select an app to see its files", "Выберите приложение, чтобы увидеть связанные с ним файлы"))
                    .foregroundStyle(Color.managerMuted)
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
            ToolHeadingLayout {
                ToolHeader(item: .uninstaller, subtitle: L10n.tr("彻底移除应用及其残留文件", "Completely remove apps and their leftover files", "Полностью удаляйте приложения и оставшиеся после них файлы"))
                Button(action: refreshApps) {
                    Label(L10n.tr("刷新", "Refresh", "Обновить"), managerSymbol: "arrow.clockwise")
                }
                .buttonStyle(ToolActionStyle(.secondary))
                .disabled(!canRefresh)
                .help(L10n.tr("重新读取已安装的应用", "Reload installed apps", "Обновить список приложений"))
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)

            if isLoading {
                CatalogActivity(L10n.tr("正在发现已安装应用...", "Discovering installed apps...", "Поиск установленных приложений..."))
            } else {
                let rows = filteredApps
                VStack(spacing: 0) {
                    CatalogSearch(
                        query: $searchText,
                        placeholder: L10n.tr("搜索应用、标识符或路径", "Search apps, IDs or paths", "Поиск по имени, идентификатору или пути"),
                        visible: rows.count, total: apps.count
                    ) {
                        Picker(L10n.tr("筛选", "Filter", "Фильтр"), selection: $filter) {
                            ForEach(AppFilter.allCases, id: \.self) { f in
                                Text(f.label).tag(f)
                            }
                        }
                        .pickerStyle(.menu)
                        .labelsHidden()
                        .frame(minWidth: 105, maxWidth: 245)
                        Menu {
                            Picker(L10n.tr("排序", "Sort"), selection: $largestFirst) {
                                Text(L10n.tr("按名称", "Name")).tag(false)
                                Text(L10n.tr("占用从大到小", "Largest first")).tag(true)
                            }
                            .pickerStyle(.inline)
                        } label: {
                            Image(systemName: "arrow.up.arrow.down")
                                .foregroundStyle(largestFirst ? Color.managerAccent : .secondary)
                                .frame(width: 26, height: 28).contentShape(Rectangle())
                        }
                        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                        .help(L10n.tr("按名称或大小排序", "Sort by name or size"))
                        .accessibilityLabel(L10n.tr("排序", "Sort"))
                    }
                    .disabled(busy)
                    if !rows.isEmpty {
                        GeometryReader { bounds in
                            if bounds.size.width >= 620 {
                                splitPanes
                            } else if let selectedApp {
                                appDetailView(selectedApp, compact: true)
                            } else {
                                appList
                            }
                        }
                    } else if !apps.isEmpty {
                        CatalogNoMatches { searchText = ""; filter = .all }
                    } else {
                        ProtectionMessage(symbol: "app.dashed", text: L10n.tr("没有找到应用，请刷新后重试。", "No applications found. Refresh to try again."))
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 13))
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
        .alert(L10n.format("将 \(appPendingUninstall?.name ?? "此应用") 移到废纸篓？", "Move \(appPendingUninstall?.name ?? "this app") to the Trash?", "Переместить \(appPendingUninstall?.name ?? "это приложение") в Корзину?"),
               isPresented: Binding(get: { appPendingUninstall != nil },
                                    set: { if !$0 { appPendingUninstall = nil } }),
               presenting: appPendingUninstall) { app in
            Button(L10n.tr("取消", "Cancel", "Отмена"), role: .cancel) { appPendingUninstall = nil }
            Button(L10n.tr("移到废纸篓", "Move to Trash", "Переместить в Корзину"), role: .destructive) {
                let target = app; appPendingUninstall = nil; uninstall(target)
            }
        } message: { app in
            let files = associatedFiles.filter { selectedFiles.contains($0.url) }
            let bytes = files.reduce(app.size) { Self.combinedSize($0, $1.size) }
            Text(L10n.format(
                "将把 \(app.name) 和已勾选的 \(files.count) 个关联文件移到废纸篓，共 \(FileSizeFormatter.format(bytes))。未勾选的文件会保留。",
                "\(app.name) and \(files.count) selected files (\(FileSizeFormatter.format(bytes))) will move to Trash. Unchecked files will stay where they are.",
                "Приложение \(app.name) и выбранные файлы (\(files.count), \(FileSizeFormatter.format(bytes))) будут перемещены в Корзину. Остальные файлы сохранятся."
            ) + sharedWarning(for: selectedFiles))
        }
        .alert(L10n.tr("卸载", "Uninstall"),
               isPresented: Binding(get: { uninstallError != nil },
                                    set: { if !$0 { uninstallError = nil } })) {
            Button(L10n.tr("好", "OK"), role: .cancel) { uninstallError = nil }
        } message: {
            Text(uninstallError ?? "")
        }
        .alert(
            L10n.format(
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
            let bytes = plan?.items.reduce(0 as UInt64) { Self.combinedSize($0, $1.size) } ?? 0
            Text(L10n.format(
                "将把 \(app.name) 的缓存、偏好设置和保存的状态（\(count) 项，\(FileSizeFormatter.format(bytes))）移到废纸篓。应用本身会保留。若应用正在运行，请先退出，否则它可能会重新写入这些文件。",
                "Caches, preferences, and saved state for \(app.name) (\(count) items, \(FileSizeFormatter.format(bytes))) will be moved to the Trash. The app stays installed. Quit the app first if it is running, or it may rewrite these files.",
                "Кэш, настройки и сохранённое состояние \(app.name) (\(count) \(L10n.russianPlural(count, one: "объект", few: "объекта", many: "объектов")), \(FileSizeFormatter.format(bytes))) будут перемещены в Корзину. Само приложение останется. Если оно запущено, сначала закройте его — иначе файлы могут быть записаны заново."
            ) + sharedWarning(for: plan?.selection ?? []))
        }
        .alert(L10n.tr("恢复默认", "Reset to Defaults", "Сброс настроек"),
               isPresented: Binding(get: { resetError != nil },
                                    set: { if !$0 { resetError = nil } })) {
            Button(L10n.tr("好", "OK"), role: .cancel) { resetError = nil }
        } message: {
            Text(resetError ?? "")
        }
    }

    private static func combinedSize(_ lhs: UInt64, _ rhs: UInt64) -> UInt64 {
        let result = lhs.addingReportingOverflow(rhs)
        return result.overflow ? .max : result.partialValue
    }

    private var sharingNotice: String {
        L10n.tr("其他安装版本可能仍在使用这些文件。移除后可能影响它们的设置或数据。",
                "Other installations may still use these files. Removing them could affect their settings or data.")
    }

    private func sharedWarning(for selection: Set<URL>) -> String {
        let count = sharedFiles.keys.filter { selection.contains($0) }.count
        guard count > 0 else { return "" }
        return "\n\n" + L10n.tr("可能共享", "Possibly shared") + " · " + count.formatted() + "\n" + sharingNotice
    }

    private func associationHelp(_ file: FileItem) -> String {
        let path = file.url.path(percentEncoded: false)
        guard let peers = sharedFiles[file.url] else { return path }
        let installations = peers.map { peer in
            let version = peer.version.map { " v" + $0 } ?? ""
            return peer.name + version + " · " + peer.path.path(percentEncoded: false)
        }
        return ([path, sharingNotice] + installations).joined(separator: "\n")
    }

    private var filteredApps: [AppInfo] {
        var filtered = apps
        switch filter {
        case .all: break
        case .apple: filtered = filtered.filter { $0.isAppleApp }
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
        return largestFirst ? filtered.sorted { $0.size > $1.size } : filtered
    }

    private var appList: some View {
        ScrollViewReader { scroll in
            listRows
                .onChange(of: selectedApp?.id, initial: true) { _, id in
                    if let id {
                        scroll.scrollTo(id)
                    } else if let returnToRow {
                        scroll.scrollTo(returnToRow, anchor: .center)
                        self.returnToRow = nil
                    }
                }
        }
    }

    private var listRows: some View {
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
                            Text(FileSizeFormatter.format(app.size))
                                .font(.caption2)
                                .foregroundStyle(Color.managerMuted)
                        }

                        Spacer(minLength: 0)
                        ManagerSymbol(safetyGuard.isProtectedApp(app.bundleIdentifier) ? "lock" : "chevron.forward")
                            .font(.caption)
                            .foregroundStyle(selectedApp?.id == app.id ? Color.managerAccent : Color.managerMuted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 8)
                    .background(selectedApp?.id == app.id ? Color.managerAccent.opacity(0.13) : .clear,
                                in: RoundedRectangle(cornerRadius: 9))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .modifier(ToolFeedback(radius: 9, tint: .managerAccent))
                .id(app.id)
                .listRowInsets(EdgeInsets())
                .disabled(busy)
                .help(app.path.path(percentEncoded: false))
                .accessibilityAddTraits(selectedApp?.id == app.id ? .isSelected : [])
            }
        }
        .listStyle(.inset)
        .scrollContentBackground(.hidden)

    }

    private func appDetailView(_ app: AppInfo, compact: Bool = false) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                if compact {
                    Button {
                        returnToRow = app.id
                        clearSelection()
                    } label: {
                        Label(L10n.tr("返回应用列表", "Back to apps"), managerSymbol: "chevron.backward")
                            .labelStyle(.iconOnly)
                    }
                    .buttonStyle(ToolIconStyle())
                    .help(L10n.tr("返回应用列表", "Back to apps"))
                    .disabled(!canRefresh)
                }
                Image(nsImage: NSWorkspace.shared.icon(forFile: app.path.path(percentEncoded: false)))
                    .resizable()
                    .frame(width: 44, height: 44)

                VStack(alignment: .leading, spacing: 2) {
                    Text(app.name).font(.headline)
                        .lineLimit(1).truncationMode(.middle).help(app.name)
                    Text(app.bundleIdentifier).font(.caption).foregroundStyle(Color.managerMuted)
                        .lineLimit(1).truncationMode(.middle).help(app.bundleIdentifier)
                    if let version = app.version {
                        Text("v\(version)").font(.caption).foregroundStyle(Color.managerMuted).lineLimit(1)
                    }
                }
                Spacer()
                Text(FileSizeFormatter.format(app.size)).monospacedDigit().font(.headline).fixedSize()
                Button { NSWorkspace.shared.activateFileViewerSelecting([app.path]) } label: {
                    ManagerSymbol("folder")
                }
                .buttonStyle(ToolIconStyle(compact: true))
                .help(L10n.tr("在访达中显示", "Reveal in Finder") + " · " + app.path.path)
                .accessibilityLabel(L10n.tr("在访达中显示", "Reveal in Finder"))
                .disabled(busy)
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            Divider()

            if isLoadingFiles {
                CatalogActivity(L10n.tr("正在查找关联文件...", "Finding associated files...", "Поиск связанных файлов..."), detail: app.name)
            } else if !associatedFiles.isEmpty {
                let picked = associatedFiles.filter { selectedFiles.contains($0.url) }
                let selectedSize = picked.reduce(UInt64(0)) { Self.combinedSize($0, $1.size) }
                let all = picked.count == associatedFiles.count
                ToolHeadingLayout(spacing: 6, minimumTitleWidth: 142) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.tr("关联文件", "Related files", "Связанные файлы"))
                            .fontWeight(.semibold).fixedSize(horizontal: false, vertical: true)
                        Text("\(picked.count)/\(associatedFiles.count) · \(FileSizeFormatter.format(selectedSize))")
                            .foregroundStyle(Color.managerMuted).monospacedDigit()
                    }
                    Button(all ? L10n.tr("取消全选", "Deselect all") : L10n.tr("全选", "Select all")) {
                        selectedFiles = all ? [] : Set(associatedFiles.map(\.url))
                    }
                    .buttonStyle(ToolActionStyle(.secondary, compact: true)).disabled(busy)
                }
                .font(.callout)
                .padding(.horizontal, 13)

                List(associatedFiles) { file in
                    Toggle(isOn: Binding(
                        get: { selectedFiles.contains(file.url) },
                        set: { on in
                            if on { selectedFiles.insert(file.url) }
                            else { selectedFiles.remove(file.url) }
                        }
                    )) {
                        HStack(spacing: 8) {
                            ManagerSymbol(file.isDirectory ? "folder" : "doc")
                                .foregroundStyle(Color.managerMuted)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(file.name).font(.callout).lineLimit(1).truncationMode(.middle)
                                Text(file.url.deletingLastPathComponent().path(percentEncoded: false))
                                    .font(.caption).foregroundStyle(Color.managerMuted)
                                    .lineLimit(1).truncationMode(.middle)
                                if let peers = sharedFiles[file.url] {
                                    HStack(spacing: 4) {
                                        Label(L10n.tr("可能共享", "Possibly shared"), managerSymbol: "person.2")
                                            .fontWeight(.medium).foregroundStyle(Color.managerAccent)
                                        if let peer = peers.first {
                                            Text(peer.name + (peer.version.map { " v" + $0 } ?? ""))
                                                .foregroundStyle(Color.managerMuted)
                                                .lineLimit(1).truncationMode(.middle)
                                        }
                                    }
                                    .font(.caption)
                                }
                            }
                            Spacer(minLength: 0)
                            Text(FileSizeFormatter.format(file.size))
                                .font(.caption.monospacedDigit()).fixedSize()
                                .foregroundStyle(Color.managerMuted)
                        }
                        .padding(.vertical, 6)
                    }
                    .toggleStyle(ToolRowToggleStyle())
                    .contextMenu {
                        Button(L10n.tr("在访达中显示", "Reveal in Finder")) {
                            NSWorkspace.shared.activateFileViewerSelecting([file.url])
                        }
                    }
                    .help(associationHelp(file))
                    .disabled(busy)
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
                .environment(\.defaultMinListRowHeight, 42)
            } else {
                Spacer()
                Text(L10n.tr("未找到关联文件", "No associated files found", "Связанные файлы не найдены"))
                    .foregroundStyle(Color.managerMuted)
                    .font(.system(size: 12))
                Spacer()
            }
            Divider()
            appActions(app)
                .padding(.horizontal, 12)
                .padding(.bottom, 10)
        }
        .background(Color.managerPanel)
    }

    @ViewBuilder
    private func appActions(_ app: AppInfo) -> some View {
        if busy {
            HStack {
                TaskSpinner()
                Text(isResetting
                     ? L10n.tr("正在恢复默认…", "Resetting…", "Сброс…")
                     : L10n.tr("正在卸载…", "Uninstalling…", "Удаление…"))
            }
            .foregroundStyle(Color.managerMuted).frame(height: 34)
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
                    Label(L10n.tr("系统保护的应用无法卸载。", "Protected system apps cannot be uninstalled."), managerSymbol: "lock")
                } else if !isLoadingFiles && !canReset {
                    Label(L10n.tr("未选中可重置的缓存、偏好设置或应用状态。", "No resettable caches, preferences or app state selected."), managerSymbol: "info.circle")
                }
            }
            .font(.caption)
            .foregroundStyle(Color.managerMuted)
        }
    }

    @ViewBuilder
    private func actionButtons(_ app: AppInfo, protected: Bool, canReset: Bool) -> some View {
        Button { appPendingReset = app } label: {
            Label(L10n.tr("恢复默认", "Reset to Defaults", "Сбросить настройки"), managerSymbol: "arrow.counterclockwise")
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
                Label(L10n.tr("卸载", "Uninstall", "Удалить"), managerSymbol: "trash")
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
                resetError = L10n.format(
                    "恢复 \(app.name) 的默认设置时部分项目失败（\(result.errors.count) 个）。请确认应用已退出后重试。",
                    "Some items couldn't be reset for \(app.name) (\(result.errors.count)). Quit the app if it is running and try again.",
                    "Не удалось сбросить часть данных \(app.name) (\(result.errors.count)). Закройте приложение, если оно запущено, и повторите попытку."
                )
            }
            if result.removedCount > 0 { appState.localTrashRevision &+= 1 }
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
        let inventory = await discovery.uninstallInventory(level: pathFinder.maxLevel)
        apps = inventory.apps
        sharingIndex = inventory.sharing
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
        guard FileManager.default.fileExists(atPath: path), let match = apps.first(where: {
            $0.path.path == URL(fileURLWithPath: path).path
        }) else {
            clearSelection()
            uninstallError = L10n.tr("未找到所选应用，请刷新应用列表。", "The selected app could not be found. Refresh the app list.")
            return
        }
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
        sharedFiles = [:]
        selectedFiles = []
        isLoadingFiles = false
    }

    private func loadAssociatedFiles(for app: AppInfo) {
        associationTask?.cancel()
        isLoadingFiles = true
        associatedFiles = []
        sharedFiles = [:]
        selectedFiles = []
        let finder = pathFinder
        let index = sharingIndex
        associationTask = Task {
            // Coalesce rapid row changes before walking large library folders.
            try? await Task.sleep(for: .milliseconds(100))
            guard !Task.isCancelled else { return }
            let work = Task.detached(priority: .userInitiated) {
                let files = finder.findAssociatedFiles(for: app)
                return (files, index.sharedFiles(for: app, files: files))
            }
            let (files, shared) = await withTaskCancellationHandler {
                await work.value
            } onCancel: {
                work.cancel()
            }
            guard !Task.isCancelled, selectedApp?.id == app.id else { return }
            associatedFiles = files
            sharedFiles = shared
            selectedFiles = Set(files.map(\.url)).subtracting(shared.keys)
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
            uninstallError = L10n.format(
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
                uninstallError = L10n.format(
                    "移除 \(app.name) 时部分项目失败（\(result.errors.count) 个）。请查看该应用是否仍在，如仍在可重试。",
                    "Some items couldn't be removed while uninstalling \(app.name) (\(result.errors.count)). Check whether the app is still there and try again.")
            }
            if result.removedCount > 0 { appState.localTrashRevision &+= 1 }
            await loadApps()
            clearSelection()
            isUninstalling = false
        }
    }
}
