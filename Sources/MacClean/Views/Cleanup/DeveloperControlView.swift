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
    @State private var pinned = UserDefaults.standard.stringArray(forKey: "developerPinnedApps") ?? []
    @State private var removing: DeveloperLaunchers.App?
    @State private var pendingLogin: DeveloperLaunchers.App?
    private enum Section { case services, apps, tools }

    private var searching: Bool { control.scanning || launchers.scanning }
    private var busy: Bool { searching || control.busy || ManagedUpgradeCenter.shared.busy }
    private var term: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var apps: [DeveloperLaunchers.App] {
        launchers.apps.filter { app in
            term.isEmpty || [app.name, app.id, app.bundleID, app.version ?? ""].contains { $0.localizedCaseInsensitiveContains(term) }
        }.sorted { a, b in
            let l = pinned.firstIndex(of: a.id) ?? Int.max
            let r = pinned.firstIndex(of: b.id) ?? Int.max
            return l != r ? l < r : a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }
    private var rows: [DeveloperRuntime] {
        (section == .tools ? control.tools : control.runtimes).filter { item in
            term.isEmpty || [item.name, item.root.path, item.version ?? "", item.source]
                .contains { $0.localizedCaseInsensitiveContains(term) }
        }
    }

    var body: some View {
        VStack(spacing: 13) {
            HStack {
                ToolHeader(item: .diskHogs, subtitle: L10n.tr("快速识别本机环境，管理服务和应用启动。", "Find local environments and manage services and apps."))
                Toggle(L10n.tr("菜单栏入口", "Menu bar icon"), isOn: $menu.enabled)
                    .toggleStyle(.switch).fixedSize()
                    .help(L10n.tr("在屏幕顶部显示独立的环境控制图标。", "Show a dedicated menu bar icon for developer controls."))
                Button(action: control.refresh) {
                    Label(L10n.tr("快速扫描", "Quick scan"), systemImage: "arrow.clockwise")
                }.buttonStyle(ToolActionStyle(.primary)).disabled(busy).fixedSize()
            }
            DeveloperNavigation(page: .devControl)
            HStack(spacing: 10) {
                Picker(L10n.tr("环境控制", "Environment Control"), selection: $section) {
                    Text(L10n.tr("本地服务", "Services") + " \(control.runtimes.count)").tag(Section.services)
                    Text(L10n.tr("应用启动", "Apps") + " \(launchers.apps.count)").tag(Section.apps)
                    Text(L10n.tr("语言与工具", "Tools") + " \(control.tools.count)").tag(Section.tools)
                }
                .labelsHidden().pickerStyle(.segmented).frame(maxWidth: 405)
                Spacer(minLength: 0)
                if section == .apps {
                    Button(action: addApps) {
                        Label(L10n.tr("添加应用", "Add apps"), systemImage: "plus")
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
                    }.fixedSize().disabled(busy)
                }
            }
            if let message = launchers.message ?? control.message {
                HStack {
                    Text(message).font(.callout).lineLimit(3).help(message).textSelection(.enabled)
                    Spacer()
                    Button { launchers.message = nil; control.message = nil } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).accessibilityLabel(L10n.tr("关闭提示", "Dismiss"))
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
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField(L10n.tr("搜索名称、版本或路径", "Name, version or path"), text: $query)
                        .textFieldStyle(.plain)
                    if !query.isEmpty {
                        Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain).accessibilityLabel(L10n.tr("清空", "Clear"))
                    }
                    if searching || control.busy { ProgressView().controlSize(.small) }
                    Text(summary).font(.callout).foregroundStyle(.secondary)
                }.padding(13)
                Divider()
                list
                Divider()
                Text(footnote).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(12)
            }.toolSurface()
        }
        .padding(.horizontal, 22).padding(.vertical, 17)
        .onChange(of: selected, initial: true) { _, active in if active { control.refresh() } }
        .onChange(of: section) { query = "" }
        .onChange(of: menu.showApps, initial: true) { _, requested in
            if requested { section = .apps; menu.showApps = false }
        }
        .onChange(of: local.revision) { if !control.busy { control.message = local.lastMessage; control.refresh() } }
        .onChange(of: ManagedUpgradeCenter.shared.revision) { if selected { control.refresh() } }
        .respondsToModuleShortcuts(onScan: control.refresh, canScan: !busy && removing == nil && pendingLogin == nil)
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

    private var summary: String {
        if section == .tools { return L10n.tr("共 \(control.tools.count) 项", "\(control.tools.count) tools") }
        let count = section == .apps ? launchers.apps.filter(\.running).count
            : control.runtimes.filter { control.control(for: $0).running }.count
        return L10n.tr("\(count) 项运行中", "\(count) running")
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
            L10n.tr("仅识别路径和版本，不执行发现的程序。可在「开发工具 → 运行环境」查看详细信息。",
                    "Discovery reads paths and versions without running tools. See Developer tools → Runtimes for details.")
        }
    }

    @ViewBuilder private var list: some View {
        if (section == .apps ? apps.isEmpty : rows.isEmpty) {
            if searching {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ContentUnavailableView(L10n.tr("没有匹配的项目", "No matching items"), systemImage: "magnifyingglass")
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
                            DeveloperServiceLine(item: item, tool: section == .tools)
                            Divider().padding(.leading, 45)
                        }
                    }
                }.padding(.horizontal, 12)
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func application(_ app: DeveloperLaunchers.App) -> some View {
        let fixed = pinned.contains(app.id)
        return HStack(spacing: 10) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: app.id)).resizable().frame(width: 33, height: 33)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(app.name).fontWeight(.semibold)
                    if let version = app.version { Text(version).font(.caption).foregroundStyle(.secondary) }
                    if app.running { Image(systemName: "circle.fill").font(.system(size: 7)).foregroundStyle(.green) }
                }
                Text(app.id).font(.caption).foregroundStyle(.secondary).truncationMode(.middle)
            }.lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            Button { pin(app) } label: {
                Image(systemName: fixed ? "pin.fill" : "pin").foregroundStyle(fixed ? Color.indigo : .secondary)
            }.buttonStyle(ToolIconStyle()).help(L10n.tr("菜单栏置顶", "Pin in menu"))
                .accessibilityLabel(L10n.tr("菜单栏置顶", "Pin in menu"))
            Toggle(L10n.tr("登录自启", "At login"), isOn: Binding(get: { app.atLogin }, set: { enabled in
                if enabled { pendingLogin = app } else { launchers.setAutoStart(false, for: app) }
            })).toggleStyle(.switch).controlSize(.small).fixedSize().disabled(!app.available && !app.atLogin)
            Button(app.running ? L10n.tr("切换", "Show") : L10n.tr("打开", "Open")) {
                launchers.open(app)
            }.buttonStyle(ToolActionStyle(.secondary, compact: true)).disabled(!app.available)
            Menu {
                Button(L10n.tr("在访达中显示", "Reveal in Finder")) {
                    NSWorkspace.shared.activateFileViewerSelecting([app.url])
                }.disabled(!app.available)
                if app.manual { Button(L10n.tr("移出列表…", "Remove…")) { removing = app } }
            } label: { Image(systemName: "ellipsis.circle") }
            .menuStyle(.borderlessButton).fixedSize()
        }
        .disabled(launchers.busy.contains(app.id))
        .padding(.vertical, 11)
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
    @State private var control = DeveloperControl.shared
    @State private var details = false

    var body: some View {
        let state = control.control(for: item)
        HStack(spacing: 10) {
            Button { details.toggle() } label: {
                HStack(spacing: 11) {
                    if tool {
                        Image(systemName: "terminal").foregroundStyle(.indigo)
                            .frame(width: 32, height: 32)
                            .background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 10))
                    } else {
                        DeveloperServiceIcon(name: item.name).frame(width: 32, height: 32)
                    }
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 7) {
                            Text(item.name).fontWeight(.semibold)
                            if let version = item.version { Text(version).font(.caption).foregroundStyle(.indigo) }
                            if !tool {
                                Text(state.status).font(.caption.weight(.medium))
                                    .foregroundStyle(state.running ? Color.green : .secondary)
                            }
                        }
                        Text(item.root.path).font(.caption).foregroundStyle(.secondary).truncationMode(.middle)
                    }.lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain).help(state.reason ?? item.root.path)
            .popover(isPresented: $details) {
                VStack(alignment: .leading, spacing: 9) {
                    Text(item.name + " · " + item.source).font(.headline)
                    Text(item.executable?.path ?? item.root.path).textSelection(.enabled)
                    if let version = item.distributionVersion {
                        Text(L10n.tr("发行包版本 ", "Package version ") + version)
                    }
                    if !tool, let reason = state.reason { Text(reason).foregroundStyle(.secondary) }
                }.fixedSize(horizontal: false, vertical: true).frame(width: 330, alignment: .leading).padding()
            }
            if !tool {
                if let console = LocalDeveloperServices.shared.consoleURL(for: item) {
                    Button { NSWorkspace.shared.open(console) } label: {
                        Image(systemName: "globe")
                    }.buttonStyle(ToolIconStyle())
                        .help(L10n.tr("打开控制台", "Open console") + " · " + console.absoluteString)
                        .accessibilityLabel(item.name + " · " + L10n.tr("打开控制台", "Open console"))
                }
                if state.canToggleLogin || state.autoStart || state.canStart || state.canStop {
                    Toggle(L10n.tr("登录自启", "At login"), isOn: Binding(get: { state.autoStart }, set: { enabled in
                        control.request(enabled ? .enableLogin : .disableLogin, for: item)
                    })).toggleStyle(.switch).controlSize(.small).fixedSize().disabled(!state.canToggleLogin)
                    if state.canRestart {
                        Button { control.request(.restart, for: item) } label: { Image(systemName: "arrow.clockwise") }
                            .buttonStyle(ToolIconStyle()).help(L10n.tr("重启", "Restart"))
                            .accessibilityLabel(item.name + " · " + L10n.tr("重启", "Restart"))
                    }
                    Button(state.running ? L10n.tr("停止", "Stop") : L10n.tr("启动", "Start")) {
                        control.request(state.running ? .stop : .start, for: item)
                    }.buttonStyle(ToolActionStyle(state.running ? .secondary : .primary, compact: true))
                        .disabled(state.running ? !state.canStop : !state.canStart)
                } else {
                    Button(L10n.tr("查看限制", "Details")) { details.toggle() }
                        .buttonStyle(ToolActionStyle(.secondary, compact: true))
                }
            } else {
                Text(item.source).foregroundStyle(.secondary).font(.callout).lineLimit(1)
            }
            Button { NSWorkspace.shared.activateFileViewerSelecting([item.root]) } label: {
                Image(systemName: "folder")
            }.buttonStyle(ToolIconStyle()).help(L10n.tr("在访达中显示", "Reveal in Finder"))
        }.padding(.vertical, 11)
        .disabled(control.busy || control.scanning || ManagedUpgradeCenter.shared.busy)
    }
}
