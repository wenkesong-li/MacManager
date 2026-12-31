import SwiftUI
import MacCleanKit

struct OptimizationView: View {
    @Environment(AppState.self) private var state
    @State private var resourceSort: MonitorMetric = .cpu
    @State private var monitorRequest = 0
    @State private var loginItems: [AutoStartItem] = []
    @State private var launchAgents: [AutoStartItem] = []
    @State private var launchDaemons: [AutoStartItem] = []
    @State private var selectedTab = 0
    @State private var isLoading = true
    @State private var scanID = 0
    @State private var startupPhase: String?
    @State private var search = ""
    @State private var showAlert = false
    @State private var alertMessage = ""

    private let manager = AutoStartManager()

    var body: some View {
        VStack(spacing: 0) {
            ToolHeadingLayout {
                ToolHeader(item: .optimization, subtitle: L10n.tr("查看资源占用，管理启动项和文件打开方式", "Monitor resource usage, startup items and file associations", "Ресурсы, автозапуск и связи файлов"))
                if selectedTab == 0 {
                    HealthControls()
                    let panel = PerformancePanel.shared
                    Button { panel.toggle() } label: {
                        Label(panel.actionTitle, managerSymbol: panel.isVisible ? "pin.slash" : "pin")
                    }
                    .buttonStyle(ToolActionStyle(panel.isVisible ? .primary : .secondary, compact: true))
                    .accessibilityAddTraits(panel.isVisible ? .isSelected : [])
                    .help(L10n.tr("性能浮窗", "Performance panel") + " · " + panel.actionTitle)
                } else if (1...3).contains(selectedTab) {
                    // The view is kept alive across navigation, so `.task` only runs
                    // once and the list would otherwise go stale (issue #93: rescans
                    // showed old data until the app was relaunched). This button
                    // re-reads login items and launch agents from disk on demand.
                    Button {
                        refresh()
                    } label: {
                        Label(L10n.tr("刷新", "Refresh", "Обновить"), managerSymbol: "arrow.clockwise")
                    }
                    .buttonStyle(ToolActionStyle(.secondary))
                    .disabled(isLoading)
                    .help(L10n.tr("重新扫描启动项", "Rescan startup items", "Повторно проверить объекты автозапуска"))
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)

            sectionPicker
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 24)
                .padding(.bottom, 10)

            Group {
                if selectedTab == 0 {
                    ResourceHogsView(sortBy: $resourceSort)
                        .id(monitorRequest)
                } else if selectedTab == 4 {
                    FileHandlerView()
                } else if isLoading {
                    CatalogActivity(L10n.tr("正在加载项目...", "Loading items...", "Загрузка объектов..."), detail: startupPhase)
                } else {
                    Group {
                        switch selectedTab {
                        case 1:  itemList(items: loginItems)
                        case 2:  itemList(items: launchAgents)
                        case 3:  itemList(items: launchDaemons)
                        default: itemList(items: loginItems)
                        }
                    }
                }
            }
            .taskStage(isLoading && (1...3).contains(selectedTab))
            .toolSurface()
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
        .alert(alertMessage, isPresented: $showAlert) {
            Button(L10n.tr("好", "OK", "ОК")) { showAlert = false }
        }
        .task(id: (1...3).contains(selectedTab) ? scanID : nil) {
            // Reading process statistics never needs System Events permission.
            guard (1...3).contains(selectedTab), isLoading else { return }
            await loadStartupItems()
        }
        .onChange(of: state.requestedResourceSort, initial: true) { _, requested in
            guard let requested else { return }
            selectedTab = 0
            resourceSort = requested
            // A deep link must not inherit a stale search, pause or scope.
            monitorRequest &+= 1
            state.requestedResourceSort = nil
        }
        .onChange(of: selectedTab) { _, _ in search = "" }
    }

    private var sectionPicker: some View {
        ToolFilter(title: L10n.tr("分区", "Section", "Раздел"), selection: $selectedTab, options: [
            .init(0, L10n.tr("进程监控", "Process monitor"), "waveform.path.ecg"),
            .init(1, L10n.tr("登录项", "Login Items", "Объекты входа"), "person.crop.circle"),
            .init(2, L10n.tr("启动代理", "Launch Agents", "Агенты запуска"), "play.rectangle"),
            .init(3, L10n.tr("启动守护进程", "Launch Daemons", "Демоны запуска"), "server.rack"),
            .init(4, L10n.tr("文件打开方式", "File Associations", "Связи файлов"), "doc.badge.gearshape")
        ], allowsTwoRows: true)
    }

    // MARK: - Item List

    @ViewBuilder
    private func itemList(items: [AutoStartItem]) -> some View {
        if items.isEmpty {
            VStack(spacing: 8) {
                Spacer()
                ManagerSymbol("tray")
                    .font(.system(size: 32))
                    .foregroundStyle(.tertiary)
                Text(L10n.tr("没有找到项目", "No items found", "Объекты не найдены"))
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .frame(maxWidth: .infinity)
        } else {
            let filtered = search.isEmpty ? items : items.filter { item in
                item.name.localizedCaseInsensitiveContains(search)
                    || item.bundleIdentifier?.localizedCaseInsensitiveContains(search) == true
                    || item.programPath?.localizedCaseInsensitiveContains(search) == true
            }
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    ToolSearchField(L10n.tr("搜索名称、标识符或路径", "Search names, identifiers or paths", "Поиск по имени, идентификатору или пути"), text: $search)
                    Text("\(filtered.count) / \(items.count)")
                        .font(.callout.monospacedDigit()).foregroundStyle(Color.managerMuted).fixedSize()
                }.padding(.horizontal, 16).padding(.vertical, 12)
                Divider()
                if filtered.isEmpty {
                    VStack(spacing: 12) {
                        Label(L10n.tr("没有匹配的启动项", "No matching startup items", "Нет совпадений"), managerSymbol: "magnifyingglass")
                            .foregroundStyle(Color.managerMuted)
                        Button(L10n.tr("清空搜索", "Clear search", "Очистить поиск")) { search = "" }
                            .buttonStyle(ToolActionStyle(.secondary, compact: true))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List {
                        ForEach(filtered, id: \.id) { item in
                            ItemRow(item: item, onToggle: { newVal in
                                do {
                                    try manager.toggleItem(item, enabled: newVal)
                                    refresh()
                                } catch {
                                    alertMessage = error.localizedDescription
                                    showAlert = true
                                }
                            }, onOpenConfig: {
                                manager.openConfigInFinder(item)
                            })
                        }
                    }
                    .listStyle(.inset)
                    .scrollContentBackground(.hidden)
                }
            }
        }
    }

    // MARK: - Refresh

    private func refresh() {
        guard !isLoading else { return }
        isLoading = true
        scanID &+= 1
    }

    // System Events can wait on a permission prompt. Keep both that wait
    // and plist reads off the UI thread, then publish one complete snapshot.
    private func loadStartupItems() async {
        isLoading = true
        let request = scanID
        startupPhase = AutoStartItem.SourceType.loginItem.localizedName
        let login = await Task.detached(priority: .userInitiated) { [manager] in
            manager.getLoginItems()
        }.value
        guard !Task.isCancelled, request == scanID else { return }
        startupPhase = AutoStartItem.SourceType.launchAgent.localizedName
        let agents = await Task.detached(priority: .userInitiated) { [manager] in
            manager.getLaunchAgents()
        }.value
        guard !Task.isCancelled, request == scanID else { return }
        startupPhase = AutoStartItem.SourceType.launchDaemon.localizedName
        let daemons = await Task.detached(priority: .userInitiated) { [manager] in
            manager.getLaunchDaemons()
        }.value
        guard !Task.isCancelled, request == scanID else { return }
        loginItems = login
        launchAgents = agents
        launchDaemons = daemons
        startupPhase = nil
        isLoading = false
    }
}

// MARK: - Item Row

private struct ItemRow: View {
    let item: AutoStartItem
    let onToggle: (Bool) -> Void
    let onOpenConfig: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            // App Icon
            if let bid = item.bundleIdentifier,
               let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bid) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                    .resizable()
                    .frame(width: 34, height: 34)
            } else if let path = item.programPath,
                      FileManager.default.fileExists(atPath: path) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: path))
                    .resizable()
                    .frame(width: 34, height: 34)
            } else {
                ManagerSymbol("app.dashed")
                    .font(.system(size: 20))
                    .foregroundStyle(.tertiary)
                    .frame(width: 34, height: 34)
            }

            // Name and subtitle
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1).truncationMode(.middle).help(item.name)

                HStack(spacing: 6) {
                    if item.isSystem {
                        Text(L10n.tr("系统", "System", "Системный")).fontWeight(.medium)
                    }
                    let detail = item.programPath ?? item.bundleIdentifier ?? item.sourceType.localizedName
                    Text(verbatim: detail).lineLimit(1).truncationMode(.middle).help(detail)
                }.font(.caption).foregroundStyle(Color.managerMuted)
            }

            Spacer(minLength: 0)

            // Toggle (or lock for read-only system items)
            if item.sourceType != .loginItem && item.isSystem {
                ManagerSymbol("lock.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(Color.managerMuted)
                    .help(L10n.tr("系统只读项目", "Read-only system item", "Системный объект только для чтения"))
                    .accessibilityLabel(L10n.tr("系统只读项目", "Read-only system item", "Системный объект только для чтения"))
            } else {
                Toggle("", isOn: Binding(
                    get: { item.isEnabled },
                    set: { onToggle($0) }
                ))
                .toggleStyle(.switch).labelsHidden()
                .accessibilityLabel(item.name)
            }

            // Folder button (right of toggle)
            if item.hasConfigFile {
                Button(action: onOpenConfig) {
                    ManagerSymbol("folder")
                        .font(.system(size: 11))
                }
                .buttonStyle(ToolIconStyle())
                .help(L10n.tr("在 Finder 中查看配置文件", "Show config in Finder", "Показать файл конфигурации в Finder"))
                .accessibilityLabel(item.name + " · " + L10n.tr("在 Finder 中查看配置文件", "Show config in Finder", "Показать файл конфигурации в Finder"))
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
    }
}
