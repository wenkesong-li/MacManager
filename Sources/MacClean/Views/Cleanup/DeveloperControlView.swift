import SwiftUI
import AppKit
import UniformTypeIdentifiers
import MacCleanKit

struct DeveloperControlView: View {
    @Environment(\.moduleIsSelected) private var selected
    @State private var control = DeveloperControl.shared
    @State private var launchers = DeveloperLaunchers.shared
    @State private var local = LocalDeveloperServices.shared
    @State private var menu = DeveloperStatusItem.shared
    @State private var query = ""
    @State private var section: Section = .services
    @State private var versions: RuntimeVersionRequest?
    @State private var editingService: DeveloperRuntime?
    @State private var showingDeployment = false
    @State private var pinned = UserDefaults.standard.stringArray(forKey: "developerPinnedApps") ?? []
    @State private var removing: DeveloperLaunchers.App?
    @State private var pendingLogin: DeveloperLaunchers.App?
    private enum Section { case services, apps, tools }
    private enum Activity { case all, running, stopped, login }
    @State private var activity = Activity.all

    private func accepts(running: Bool, login: Bool) -> Bool {
        switch activity {
        case .all: true
        case .running: running
        case .stopped: !running
        case .login: login
        }
    }

    private var searching: Bool { control.scanning || launchers.scanning }
    private var busy: Bool { searching || control.busy || ManagedUpgradeCenter.shared.busy }
    private var term: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var apps: [DeveloperLaunchers.App] {
        launchers.apps.filter { app in
            guard accepts(running: app.running, login: app.atLogin) else { return false }
            return term.isEmpty || [app.name, app.id, app.bundleID, app.version ?? ""].contains { $0.localizedCaseInsensitiveContains(term) }
        }.sorted { a, b in
            let l = pinned.firstIndex(of: a.id) ?? Int.max
            let r = pinned.firstIndex(of: b.id) ?? Int.max
            return l != r ? l < r : a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }
    private var rows: [DeveloperRuntime] {
        (section == .tools ? control.tools : control.runtimes).filter { item in
            if section == .services && activity != .all {
                let state = control.control(for: item)
                guard accepts(running: state.running, login: state.autoStart) else { return false }
            }
            return term.isEmpty || [item.name, ToolchainTool(runtimeName: item.name)?.title ?? "", item.root.path, item.version ?? "", item.source]
                .contains { $0.localizedCaseInsensitiveContains(term) }
        }
    }

    var body: some View {
        VStack(spacing: 10) {
            ToolHeadingLayout {
                ToolHeader(item: .devControl, subtitle: L10n.tr("管理进程、启动项与开发工具", "Manage services, startup and tools"))
                ViewThatFits(in: .horizontal) {
                    headerActions(compact: false)
                    headerActions(compact: true)
                }
                Button { showingDeployment = true } label: {
                    Label(L10n.tr("部署软件", "Deploy software"), managerSymbol: "shippingbox")
                }
                .buttonStyle(ToolActionStyle(.primary)).fixedSize()
                .accessibilityIdentifier("developer.control.deploy")
                .help(L10n.tr("通过 Homebrew 安装工具或使用 Docker 部署容器", "Install tools with Homebrew or deploy Docker containers"))
            }
            DeveloperDeck {
                instrument(.services, L10n.tr("本地服务", "Services"), "server.rack", .managerAccent,
                           control.runtimes.filter { control.control(for: $0).running }.count, control.runtimes.count)
                instrument(.apps, L10n.tr("应用启动", "Applications"), "square.grid.2x2", DeveloperPalette.violet,
                           launchers.apps.filter(\.running).count, launchers.apps.count)
                instrument(.tools, L10n.tr("语言与工具", "Languages & tools"), "terminal", DeveloperPalette.aqua,
                           control.tools.filter { ToolchainCenter.shared.isDefault($0) }.count, control.tools.count)
            }
            if let message = launchers.message ?? control.message {
                HStack {
                    Text(message).font(.callout).lineLimit(3).help(message).textSelection(.enabled)
                    Spacer()
                    Button { launchers.message = nil; control.message = nil } label: { ManagerSymbol("xmark.circle.fill") }
                        .buttonStyle(ToolIconStyle(compact: true))
                        .help(L10n.tr("关闭提示", "Dismiss")).accessibilityLabel(L10n.tr("关闭提示", "Dismiss"))
                }.padding(10).toolSurface()
            }
            if section == .services && !local.missingLoginPaths.isEmpty {
                Menu(L10n.tr("移除失效的登录项", "Remove unavailable login entries")) {
                    ForEach(local.missingLoginPaths, id: \.self) { path in
                        Button(path) { local.removeMissingLogin(path) }
                    }
                }
            }
            VStack(spacing: 0) {
                ToolHeadingLayout(spacing: 8, minimumTitleWidth: 215) {
                    HStack {
                        ToolSearchField(L10n.tr("搜索名称、版本或路径", "Name, version or path"), text: $query)
                            .frame(minWidth: 175)
                        if control.working || (searching && (section == .apps ? !apps.isEmpty : !rows.isEmpty)) {
                            TaskSpinner()
                        }
                    }
                    if section != .tools {
                        Picker(L10n.tr("运行状态", "Activity"), selection: $activity) {
                            Text(L10n.tr("全部状态", "All states")).tag(Activity.all)
                            Text(L10n.tr("运行中", "Running")).tag(Activity.running)
                            Text(L10n.tr("未运行", "Stopped")).tag(Activity.stopped)
                            Text(L10n.tr("登录自启", "At login")).tag(Activity.login)
                        }
                        .labelsHidden().frame(minWidth: 99, maxWidth: 228)
                    }
                    locations
                    if section != .apps {
                        RuntimeVersionButton(request: $versions, scope: "developer.control")
                            .disabled(control.busy || ManagedUpgradeCenter.shared.busy)
                    }
                }.padding(.horizontal, 12).padding(.vertical, 9)
                    .background(Color.managerAccent.opacity(0.025))
                Divider()
                list
                    .taskStage(searching)
                Divider()
                ToolHeadingLayout {
                    Text(footnote).font(.caption).foregroundStyle(Color.managerMuted)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if section == .services && !control.approvedStarts.isEmpty {
                        Menu(L10n.tr("恢复启动确认", "Reset start prompts")) {
                            ForEach(control.runtimes.filter { control.approvedStarts[$0.id] != nil }) { item in
                                Button([item.name, item.version, item.root.lastPathComponent]
                                    .compactMap { $0 }.joined(separator: " · ")) { control.forgetStart(item) }
                            }
                            Divider()
                            Button(L10n.tr("全部恢复", "Reset all")) { control.forgetAllStarts() }
                        }.fixedSize().disabled(control.busy || control.scanning)
                    }
                }.padding(12)
            }.toolSurface()
        }
        .padding(.horizontal, 22).padding(.vertical, 17)
        .onChange(of: selected, initial: true) { _, active in
            if active {
                ToolchainCenter.shared.loadIfNeeded()
                control.refresh()
            }
        }
        .sheet(item: $editingService) { ServiceSettingsSheet(service: $0) }
        .sheet(item: $versions) { request in ToolchainPicker(tool: request.tool) }
        .sheet(isPresented: $showingDeployment) { DeploymentPicker() }
        .onChange(of: section) { query = ""; activity = .all }
        .onChange(of: menu.showApps, initial: true) { _, requested in
            if requested { section = .apps; menu.showApps = false }
        }
        .onChange(of: local.revision) { if !control.busy { control.message = local.lastMessage; control.refresh() } }
        .onChange(of: ManagedUpgradeCenter.shared.revision) { if selected { control.refresh() } }
        .respondsToModuleShortcuts(onScan: control.refresh, canScan: !busy && removing == nil && pendingLogin == nil && versions == nil && editingService == nil && !showingDeployment)
        .alert(L10n.tr("移出启动列表？", "Remove from the launcher?"),
               isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
               presenting: removing) { app in
            Button(L10n.tr("移出", "Remove"), role: .destructive) {
                if pinned.contains(app.id) { pin(app) }
                launchers.remove(app)
            }
            Button(L10n.tr("取消", "Cancel"), role: .cancel) {}
        } message: { app in
            Text(app.name + "\n" + L10n.tr("同时取消本应用管理的自启动，保留软件和数据。", "Also removes managed login startup. Keeps the app and its data."))
        }
        .alert(L10n.tr("登录时启动此应用？", "Launch this app at login?"),
               isPresented: Binding(get: { pendingLogin != nil }, set: { if !$0 { pendingLogin = nil } }),
               presenting: pendingLogin) { app in
            Button(L10n.tr("开启", "Enable")) { launchers.setAutoStart(true, for: app) }
            Button(L10n.tr("取消", "Cancel"), role: .cancel) {}
        } message: { app in
            Text(app.id + "\n" + L10n.tr("由 Mac Manager 在你登录时打开。请核对路径，避免与应用自身的自启动设置重复。",
                                           "Mac Manager will open this path at login. Avoid enabling the app’s own startup option as well."))
        }
    }

    private func instrument(_ page: Section, _ label: String, _ symbol: String, _ tint: Color,
                            _ active: Int, _ total: Int) -> some View {
        let caption = page == .tools
            ? L10n.format("默认 \(active) / \(total)", "\(active) / \(total) default")
            : L10n.format("运行 \(active) / \(total)", "\(active) / \(total) running")
        return DeveloperMetric(title: label, icon: symbol, tint: tint,
                               value: searching && total == 0 ? "—" : caption,
                               share: Double(active) / Double(max(1, total)), selected: page == section,
                               hint: page == .tools ? L10n.tr("默认版本 / 全部工具", "Default / detected tools")
                                                    : L10n.tr("运行中 / 检测总数", "Running / detected")) {
            section = page
        }
    }

    private func headerActions(compact: Bool) -> some View {
        let title = L10n.tr("菜单栏入口", "Menu bar icon")
        let scan = L10n.tr("快速扫描", "Quick scan")
        return HStack(spacing: 10) {
            Toggle(isOn: $menu.enabled) {
                if compact { ManagerSymbol("menubar.rectangle") } else { Text(title) }
            }
            .toggleStyle(.switch).accessibilityLabel(title)
            .help(L10n.tr("在屏幕顶部显示独立的环境控制图标。", "Show a dedicated menu bar icon for developer controls."))
            Button(action: control.refresh) {
                if compact { ManagerSymbol("arrow.clockwise") }
                else { Label(scan, managerSymbol: "arrow.clockwise") }
            }
            .buttonStyle(ToolActionStyle(.secondary)).disabled(busy)
            .accessibilityLabel(scan).help(scan)
        }.fixedSize()
    }

    @ViewBuilder private var locations: some View {
        if section == .apps {
            Button(action: addApps) {
                Label(L10n.tr("添加应用", "Add apps"), managerSymbol: "plus")
            }.buttonStyle(ToolActionStyle(.secondary, compact: true)).disabled(busy)
        } else {
            Menu {
                Button(L10n.tr("添加安装目录…", "Add installation folder…"), action: addFolder)
                if !folders.isEmpty {
                    Divider()
                    Text(L10n.tr("从扫描范围移除", "Remove from scan"))
                    ForEach(folders, id: \.self) { path in
                        Button(path) { updateFolders(folders.filter { $0 != path }) }
                    }
                }
            } label: {
                Label(L10n.tr("安装目录", "Locations"), systemImage: "folder.badge.plus")
            }
            .menuStyle(.button).buttonStyle(ToolActionStyle(.secondary, compact: true))
            .fixedSize().disabled(busy)
            .help(L10n.tr("安装目录", "Locations"))
        }
    }

    private var footnote: String {
        switch section {
        case .services:
            L10n.tr("外部进程请用原工具管理。独立服务随 Mac Manager 退出，Homebrew 服务按各自的启动设置运行。",
                    "Use the original launcher for external processes. Managed local services quit with Mac Manager. Homebrew services run independently.")
        case .apps:
            L10n.tr("图钉将应用置顶到菜单栏。登录自启由 Mac Manager 托管，需先开启它的「登录时启动」。",
                    "Pin apps to the menu. Login startup requires Mac Manager to launch at login.")
        case .tools:
            L10n.tr("版本切换对新终端生效。推断默认来自环境路径或版本管理器，可能与实际终端不同。",
                    "Changes apply to new terminals. Defaults inferred from paths or version managers may differ from your shell.")
        }
    }

    @ViewBuilder private var list: some View {
        if (section == .apps ? apps.isEmpty : rows.isEmpty) {
            if searching {
                if section == .apps {
                    CatalogActivity(L10n.tr("正在读取本机应用…", "Reading installed apps…"))
                } else {
                    CatalogActivity(L10n.tr("正在识别版本和进程…", "Checking versions and processes…"))
                }
            } else {
                ContentUnavailableView {
                    Label(L10n.tr("没有匹配的项目", "No matching items"), managerSymbol: "magnifyingglass")
                } actions: {
                    if !query.isEmpty || activity != .all {
                        Button(L10n.tr("清除筛选", "Clear filters")) { query = ""; activity = .all }
                            .buttonStyle(ToolActionStyle(.secondary, compact: true))
                    } else {
                        locations
                    }
                }
            }
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    if section == .apps {
                        ForEach(apps) { app in
                            application(app)
                            Divider().padding(.leading, 45)
                        }
                    } else {
                        ForEach(rows) { item in
                            DeveloperServiceLine(item: item, tool: section == .tools, versions: $versions, editingService: $editingService)
                            Divider().padding(.leading, 45)
                        }
                    }
                }.padding(.horizontal, 12)
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func application(_ app: DeveloperLaunchers.App) -> some View {
        let fixed = pinned.contains(app.id)
        let pinAction = fixed ? L10n.tr("取消置顶", "Unpin") : L10n.tr("菜单栏置顶", "Pin in menu")
        return ToolHeadingLayout(spacing: 8, minimumTitleWidth: 210) {
            HStack(spacing: 10) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: app.id)).resizable().frame(width: 33, height: 33)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(app.name).fontWeight(.semibold).layoutPriority(1)
                        if let version = app.version { Text(version).font(.caption).foregroundStyle(.secondary) }
                        if app.running { Image(systemName: "circle.fill").font(.system(size: 7)).foregroundStyle(DeveloperPalette.aqua).accessibilityLabel(L10n.tr("运行中", "Running")) }
                    }
                    Text(app.id).font(.caption).foregroundStyle(.secondary).truncationMode(.middle)
                }.lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            }.help(app.id)
            Button { pin(app) } label: {
                ManagerSymbol(fixed ? "pin.fill" : "pin").foregroundStyle(fixed ? Color.managerAccent : .secondary)
            }.buttonStyle(ToolIconStyle()).help(pinAction)
                .accessibilityLabel(app.name + " · " + pinAction)
                .accessibilityAddTraits(fixed ? .isSelected : [])
            Toggle(L10n.tr("登录自启", "At login"), isOn: Binding(get: { app.atLogin }, set: { enabled in
                if enabled { pendingLogin = app } else { launchers.setAutoStart(false, for: app) }
            })).toggleStyle(.switch).controlSize(.small).fixedSize().disabled(!app.available && !app.atLogin)
                .accessibilityLabel(app.name + " · " + L10n.tr("登录自启", "At login"))
            Button(app.running ? L10n.tr("切换", "Show") : L10n.tr("打开", "Open")) {
                launchers.open(app)
            }.buttonStyle(ToolActionStyle(.secondary, compact: true)).disabled(!app.available)
            Menu {
                Button(L10n.tr("在访达中显示", "Reveal in Finder")) {
                    NSWorkspace.shared.activateFileViewerSelecting([app.url])
                }.disabled(!app.available)
                if app.manual { Button(L10n.tr("移出列表…", "Remove…")) { removing = app } }
            } label: { Image(systemName: "ellipsis.circle").frame(width: 26, height: 26).contentShape(Rectangle()) }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .help(L10n.tr("更多操作", "More actions"))
            .accessibilityLabel(app.name + " · " + L10n.tr("更多操作", "More actions"))
        }
        .disabled(launchers.busy.contains(app.id))
        .padding(.vertical, 10)
        .modifier(ToolFeedback(radius: 8, tint: .managerAccent))
    }

    private func pin(_ app: DeveloperLaunchers.App) {
        if pinned.contains(app.id) { pinned.removeAll { $0 == app.id } }
        else { pinned.insert(app.id, at: 0) }
        UserDefaults.standard.set(pinned, forKey: "developerPinnedApps")
    }

    private var folders: [String] { UserDefaults.standard.stringArray(forKey: "developerRuntimeFolders") ?? [] }

    private func updateFolders(_ paths: [String]) {
        UserDefaults.standard.set(paths, forKey: "developerRuntimeFolders")
        control.refresh()
    }

    private func addFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if !folders.contains(url.path) { updateFolders(folders + [url.path]) }
    }

    private func addApps() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK { launchers.add(panel.urls) }
    }
}

private struct DeveloperServiceLine: View {
    let item: DeveloperRuntime
    let tool: Bool
    @Binding var versions: RuntimeVersionRequest?
    @Binding var editingService: DeveloperRuntime?
    @State private var control = DeveloperControl.shared
    @State private var details = false

    var body: some View {
        let state = control.control(for: item)
        ToolHeadingLayout(spacing: 8, minimumTitleWidth: 251) {
            Button { details.toggle() } label: {
                HStack(spacing: 11) {
                    if tool {
                        ManagerSymbol("terminal").foregroundStyle(Color.managerAccent)
                            .frame(width: 32, height: 32)
                            .background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 10))
                    } else {
                        DeveloperServiceIcon(name: item.name).frame(width: 32, height: 32)
                    }
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 7) {
                            Text(item.name).fontWeight(.semibold).layoutPriority(2)
                            if let version = item.version {
                                Text(version).font(.caption.monospacedDigit()).foregroundStyle(Color.managerMuted)
                                    .truncationMode(.middle)
                            }
                            if !tool {
                                let statusTint = state.running ? DeveloperPalette.aqua : Color.managerMuted
                                HStack(spacing: 4) {
                                    Circle().fill(statusTint).frame(width: 6, height: 6)
                                    Text(state.status).font(.caption.weight(.medium))
                                }
                                .foregroundStyle(statusTint)
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(statusTint.opacity(0.09), in: Capsule())
                                .layoutPriority(1)
                            }
                        }
                        HStack(spacing: 6) {
                            RuntimeDefaultBadge(item: item)
                            Text(item.root.path).font(.caption).foregroundStyle(.secondary).truncationMode(.middle)
                        }
                    }.lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain).help(state.reason ?? item.root.path)
            .accessibilityHint(L10n.tr("查看详情", "Details"))
            .popover(isPresented: $details) {
                VStack(alignment: .leading, spacing: 9) {
                    Text(item.name + " · " + item.source).font(.headline)
                    if let version = item.version { Text(version).monospacedDigit().textSelection(.enabled) }
                    RuntimeDefaultBadge(item: item)
                    if !tool { Text(state.status).foregroundStyle(state.running ? DeveloperPalette.aqua : Color.managerMuted) }
                    Text(item.executable?.path ?? item.root.path).textSelection(.enabled)
                    if let version = item.distributionVersion {
                        Text(L10n.tr("发行包版本 ", "Package version ") + version)
                    }
                    if !tool, let reason = state.reason { Text(reason).foregroundStyle(.secondary) }
                }.fixedSize(horizontal: false, vertical: true).frame(width: 330, alignment: .leading).padding()
            }
            if !tool {
                if control.services[item.id] == nil, LocalDeveloperServices.shared.supportsPorts(for: item) {
                    Button { editingService = item } label: { ManagerSymbol("slider.horizontal.3") }
                        .buttonStyle(ToolIconStyle())
                        .help(L10n.tr("端口与密码", "Ports and password"))
                        .accessibilityLabel(item.name + " · " + L10n.tr("端口与密码", "Ports and password"))
                }
                if let console = LocalDeveloperServices.shared.consoleURL(for: item) {
                    Button { NSWorkspace.shared.open(console) } label: {
                        ManagerSymbol("globe")
                    }.buttonStyle(ToolIconStyle())
                        .help(L10n.tr("打开控制台", "Open console") + " · " + console.absoluteString)
                        .accessibilityLabel(item.name + " · " + L10n.tr("打开控制台", "Open console"))
                }
                if state.canToggleLogin || state.autoStart || state.canStart || state.canStop {
                    Toggle(L10n.tr("登录自启", "At login"), isOn: Binding(get: { state.autoStart }, set: { enabled in
                        control.request(enabled ? .enableLogin : .disableLogin, for: item)
                    })).toggleStyle(.switch).controlSize(.small).fixedSize().disabled(!state.canToggleLogin)
                        .accessibilityLabel(item.name + " · " + L10n.tr("登录自启", "At login"))
                    if state.canRestart {
                        Button { control.request(.restart, for: item) } label: { ManagerSymbol("arrow.clockwise") }
                            .buttonStyle(ToolIconStyle()).help(L10n.tr("重启", "Restart"))
                            .accessibilityLabel(item.name + " · " + L10n.tr("重启", "Restart"))
                    }
                    Button(state.running ? L10n.tr("停止", "Stop") : L10n.tr("启动", "Start")) {
                        control.request(state.running ? .stop : .start, for: item)
                    }.buttonStyle(ToolActionStyle(state.running ? .secondary : .primary, compact: true))
                        .accessibilityLabel(item.name + " · " + (state.running ? L10n.tr("停止", "Stop") : L10n.tr("启动", "Start")))
                        .disabled(state.running ? !state.canStop : !state.canStart)
                } else {
                    Button(L10n.tr("查看限制", "Details")) { details.toggle() }
                        .buttonStyle(ToolActionStyle(.secondary, compact: true))
                }
            } else {
                Text(item.source).foregroundStyle(.secondary).font(.callout).lineLimit(1)
            }
            RuntimeVersionButton(request: $versions, scope: "developer.control", item: item)
            Button { NSWorkspace.shared.activateFileViewerSelecting([item.root]) } label: {
                ManagerSymbol("folder")
            }.buttonStyle(ToolIconStyle()).help(L10n.tr("在访达中显示", "Reveal in Finder") + " · " + item.root.path)
                .accessibilityLabel(item.name + " · " + L10n.tr("在访达中显示", "Reveal in Finder"))
        }.padding(.vertical, 10)
        .modifier(ToolFeedback(radius: 8, tint: .managerAccent))
        .disabled(control.busy || control.scanning || ManagedUpgradeCenter.shared.busy)
    }
}
