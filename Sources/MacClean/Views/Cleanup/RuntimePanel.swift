import AppKit
import SwiftUI
import MacCleanKit

/// The presenting view owns the request so changing the default can remove a
/// filtered row without dismissing the picker or discarding its feedback.
struct RuntimeVersionRequest: Identifiable {
    let id = UUID()
    let tool: ToolchainTool?
}

struct RuntimeVersionButton: View {
    @Binding var request: RuntimeVersionRequest?
    let scope: String
    var item: DeveloperRuntime? = nil

    var body: some View {
        let title = L10n.tr("版本切换", "Switch versions")
        if let item {
            if let tool = ToolchainTool(runtimeName: item.name) {
                let name = [tool.title, item.version ?? "", item.source].filter { !$0.isEmpty }.joined(separator: " · ")
                Button { request = RuntimeVersionRequest(tool: tool) } label: {
                    ManagerSymbol("arrow.left.arrow.right")
                        .foregroundStyle(Color.managerAccent)
                }
                .buttonStyle(ToolIconStyle())
                .help(item.isService ? L10n.tr("切换终端客户端版本 · ", "Switch terminal client version · ") + name : title + " · " + name)
                .accessibilityLabel(title + " · " + name + " · " + item.root.path)
                .accessibilityIdentifier(scope + ".versions." + item.id)
            }
        } else {
            Button { request = RuntimeVersionRequest(tool: nil) } label: {
                Label(title, managerSymbol: "arrow.left.arrow.right")
            }
            .buttonStyle(ToolActionStyle(.secondary, compact: true))
            .fixedSize()
            .accessibilityLabel(title)
            .accessibilityIdentifier(scope + ".versions")
            .help(L10n.tr("选择新终端使用的工具版本，预览环境配置。", "Choose defaults for new terminals and preview environment changes."))
        }
    }
}

struct RuntimeDefaultBadge: View {
    let item: DeveloperRuntime

    var body: some View {
        let center = ToolchainCenter.shared
        if center.isDefault(item) {
            let configured = center.hasOverride(item)
            let title = configured ? L10n.tr("终端默认", "Default") : L10n.tr("推断默认", "Inferred")
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(configured ? Color.managerAccent : Color.managerMuted)
                .fixedSize()
                .help(configured
                      ? L10n.tr("Mac Manager 为新终端设置的版本。", "Configured by Mac Manager for new terminals.")
                      : L10n.tr("根据路径或版本管理器推断，终端实际版本可能不同。", "Inferred from paths or version managers. Your shell may differ."))
        }
    }
}

struct RuntimePanel: View {
    let runtimes: [DeveloperRuntime]
    let entries: [DeveloperInventory.Entry]
    let scanning: Bool
    @Binding var folders: [String]
    @Binding var containers: Bool
    @Binding var working: Bool
    @Binding var versions: RuntimeVersionRequest?
    @State private var query = ""
    @State private var filter = Filter.all

    private enum Filter: CaseIterable, Identifiable {
        case all, languages, services, running, active
        var id: Self { self }
        var name: String {
            switch self {
            case .all: L10n.tr("全部", "All")
            case .languages: L10n.tr("语言与工具", "Languages & tools")
            case .services: L10n.tr("服务", "Services")
            case .running: L10n.tr("运行中", "Running")
            case .active: L10n.tr("默认版本", "Default versions")
            }
        }

        @MainActor func accepts(_ item: DeveloperRuntime) -> Bool {
            switch self {
            case .all: true
            case .languages: !item.isService
            case .services: item.isService
            case .running: item.running
            case .active: ToolchainCenter.shared.isDefault(item)
            }
        }
    }

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                runtimeTab(false, "terminal", L10n.tr("语言与服务", "Languages & services"))
                runtimeTab(true, "cube", L10n.tr("Docker 与模拟器", "Docker & simulators"))
                Spacer(minLength: 0)
                if !containers {
                    Button {
                        ManagerStatus.shared.open(.devControl)
                    } label: {
                        ViewThatFits(in: .horizontal) {
                            Label(SidebarItem.devControl.title, managerSymbol: "switch.2").fixedSize()
                            ManagerSymbol("switch.2")
                        }
                    }
                    .buttonStyle(ToolActionStyle(.secondary, compact: true))
                    .accessibilityLabel(SidebarItem.devControl.title)
                    .help(SidebarItem.devControl.title)
                }
            }.disabled(working)
            if containers {
                DiskHogsView(isWorking: $working)
            } else {
                inventory
            }
        }
    }

    private func runtimeTab(_ isContainer: Bool, _ icon: String, _ title: String) -> some View {
        let active = containers == isContainer
        return Button { containers = isContainer } label: {
            Label(title, managerSymbol: icon)
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(1).minimumScaleFactor(0.8)
                .foregroundStyle(active ? Color.managerAccent : Color.managerMuted)
                .padding(.horizontal, 9).frame(height: 30)
                .background(Color.managerAccent.opacity(active ? 0.095 : 0), in: RoundedRectangle(cornerRadius: 8))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .modifier(ToolFeedback(radius: 8, tint: .managerAccent))
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private var directories: some View {
        Menu {
            Button(L10n.tr("添加安装目录…", "Add install directory…"), action: addDirectory)
            if !folders.isEmpty {
                Divider()
                Text(L10n.tr("从扫描范围移除，不删除文件", "Remove from scans only"))
                ForEach(folders, id: \.self) { path in
                    Button(path) { folders.removeAll { $0 == path } }
                }
            }
        } label: {
            Label(L10n.tr("扫描目录", "Directories"), systemImage: "folder.badge.plus")
        }
        .menuStyle(.button).buttonStyle(ToolActionStyle(.secondary, compact: true))
        .fixedSize().disabled(scanning)
        .help(L10n.tr("扫描目录", "Directories"))
    }

    private var inventory: some View {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let visible = runtimes.filter { item in
            filter.accepts(item) && (term.isEmpty ||
              [item.name, ToolchainTool(runtimeName: item.name)?.title ?? "", item.source, item.version ?? "",
               item.distributionVersion ?? "", item.root.path, item.executable?.path ?? ""]
                .contains { $0.localizedCaseInsensitiveContains(term) })
        }
        let sizes = Dictionary(entries.filter { $0.kind == .installed }.map { ($0.url.path, $0) },
                               uniquingKeysWith: { first, _ in first })
        return VStack(spacing: 0) {
            ToolHeadingLayout(spacing: 8, minimumTitleWidth: 215) {
                HStack {
                    ToolSearchField(L10n.tr("搜索 Node.js、MySQL、版本或路径", "Search runtime, version or path"), text: $query)
                        .frame(minWidth: 170)
                    Text("\(visible.count)").font(.callout).monospacedDigit().foregroundStyle(Color.managerMuted)
                }
                Picker(L10n.tr("筛选", "Filter"), selection: $filter) {
                    ForEach(Filter.allCases) { Text($0.name).tag($0) }
                }.labelsHidden().frame(minWidth: 110, maxWidth: 245)
                directories
            }.padding(.horizontal, 12).padding(.vertical, 9)
                .background(Color.managerAccent.opacity(0.025))
            Divider()
            if scanning {
                CatalogActivity(L10n.tr("正在识别版本和进程…", "Checking versions and processes…"))
            } else if visible.isEmpty {
                ContentUnavailableView {
                    Label(L10n.tr("未找到匹配的环境", "No matching runtimes"), managerSymbol: "terminal")
                } actions: {
                    if !term.isEmpty || filter != .all {
                        Button(L10n.tr("清除筛选", "Clear filters")) { query = ""; filter = .all }
                            .buttonStyle(ToolActionStyle(.secondary, compact: true))
                    } else {
                        Button(L10n.tr("添加安装目录…", "Add install directory…"), action: addDirectory)
                            .buttonStyle(ToolActionStyle(.secondary, compact: true))
                    }
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(visible) { item in
                            RuntimeLine(item: item, size: sizes[item.root.path], versions: $versions)
                            Divider().padding(.leading, 48)
                        }
                    }.padding(.horizontal, 10)
                }
                .id(filter)
            }
            Divider()
            Text(L10n.tr("版本切换仅影响新终端。进程状态以扫描时为准，目录占用可能包含数据和备份，与「已安装」不重复累计。",
                         "Versions apply to new terminals. Process status is a snapshot. Sizes can include data and backups and overlap Installed."))
                .font(.caption).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true).padding(12)
        }.toolSurface()
    }

    private func addDirectory() {
        let picker = NSOpenPanel()
        picker.canChooseFiles = false
        picker.canChooseDirectories = true
        picker.allowsMultipleSelection = true
        picker.prompt = L10n.tr("加入扫描", "Include in scans")
        guard picker.runModal() == .OK else { return }
        let paths = picker.urls.map { $0.resolvingSymlinksInPath().path }
        folders = Array(Set(folders + paths)).sorted()
    }
}

private struct RuntimeLine: View {
    let item: DeveloperRuntime
    let size: DeveloperInventory.Entry?
    @Binding var versions: RuntimeVersionRequest?
    @State private var hovering = false
    @State private var showDetail = false

    private var sizeLabel: String {
        guard let size else { return "—" }
        return (size.partial ? "≥ " : "") + FileSizeFormatter.format(size.bytes)
    }

    var body: some View {
        HStack(spacing: 9) {
            Button { showDetail.toggle() } label: {
                HStack(spacing: 10) {
                    if item.isService {
                        DeveloperServiceIcon(name: item.name).frame(width: 32, height: 32)
                    } else {
                        ManagerSymbol("terminal").foregroundStyle(DeveloperPalette.violet)
                            .frame(width: 32, height: 32)
                            .background(DeveloperPalette.violet.opacity(0.1), in: RoundedRectangle(cornerRadius: 9))
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(item.name).font(.body.weight(.semibold)).layoutPriority(1)
                            if let version = item.version {
                                Text(version).font(.caption.monospacedDigit()).foregroundStyle(Color.managerAccent)
                                    .padding(.horizontal, 5).padding(.vertical, 2)
                                    .background(Color.managerAccent.opacity(0.1), in: RoundedRectangle(cornerRadius: 5))
                            }
                        }
                        HStack(spacing: 6) {
                            RuntimeDefaultBadge(item: item)
                            Text(item.root.path).font(.caption).foregroundStyle(Color.managerMuted).truncationMode(.middle)
                        }
                    }.lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    VStack(alignment: .trailing, spacing: 4) {
                        Text(sizeLabel).font(.body.weight(.medium)).monospacedDigit()
                        if item.running {
                            Label(L10n.tr("运行中", "Running"), managerSymbol: "circle.fill").foregroundStyle(DeveloperPalette.aqua)
                        } else if item.isService {
                            Text(L10n.tr("未检测到进程", "Not detected")).foregroundStyle(.secondary)
                        } else {
                            Text(item.source).foregroundStyle(.secondary)
                        }
                    }.font(.caption).lineLimit(1).frame(maxWidth: 112, alignment: .trailing)
                }.padding(.vertical, 10).contentShape(Rectangle())
            }.buttonStyle(.plain).help(item.root.path)
            RuntimeVersionButton(request: $versions, scope: "runtime", item: item)
                .disabled(ManagedUpgradeCenter.shared.busy)
            Button(action: reveal) { ManagerSymbol("folder") }
                .buttonStyle(ToolIconStyle()).help(L10n.tr("在访达中显示", "Show in Finder"))
                .accessibilityLabel(item.name + " · " + L10n.tr("在访达中显示", "Show in Finder"))
            Button { showDetail.toggle() } label: { ManagerSymbol("info.circle") }
                .buttonStyle(ToolIconStyle()).accessibilityLabel(L10n.tr("管理 ", "Manage ") + item.name)
                .help(L10n.tr("版本、路径与管理", "Version, path and actions"))
                .popover(isPresented: $showDetail, arrowEdge: .trailing) { details }
        }
        .padding(.horizontal, 8)
        .background(Color.managerAccent.opacity(hovering ? 0.055 : 0), in: RoundedRectangle(cornerRadius: 10))
        .onHover { hovering = $0 }
        .contextMenu {
            Button(L10n.tr("在访达中显示", "Show in Finder"), action: reveal)
            Button(L10n.tr("复制路径", "Copy path")) { copy(item.root.path) }
            if let executable = item.executable {
                Button(L10n.tr("复制可执行文件路径", "Copy executable path")) { copy(executable.path) }
            }
        }
    }

    private var details: some View {
        // Inspect the receipt on demand. Eager row tasks can finish before
        // SwiftUI creates the popover and leave it with an old snapshot.
        let upgrade = item.root.path.contains("/Cellar/") ? HomebrewUpgrade.formula(at: item.root) : nil
        return VStack(alignment: .leading, spacing: 12) {
            Text(item.name).font(.headline)
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                detail(L10n.tr("版本", "Version"), item.version ?? L10n.tr("未识别", "Unknown"))
                if let distribution = item.distributionVersion, distribution != item.version {
                    detail(L10n.tr("发行包版本", "Package version"), distribution)
                }
                detail(L10n.tr("来源", "Source"), item.source)
                detail(L10n.tr("目录占用", "On disk"), sizeLabel)
                detail(L10n.tr("进程", "Process"), item.running ? L10n.tr("运行中", "Running") : L10n.tr("未检测到进程", "Not detected"))
                detail(L10n.tr("安装目录", "Location"), item.root.path)
                if let executable = item.executable { detail(L10n.tr("可执行文件", "Executable"), executable.path) }
            }.textSelection(.enabled)
            if ToolchainCenter.shared.isDefault(item) {
                Text(ToolchainCenter.shared.hasOverride(item)
                     ? L10n.tr("已设为新终端的默认版本。现有终端和运行中的服务保持不变。",
                               "Default for new terminals. Existing shells and running services are unchanged.")
                     : L10n.tr("根据路径或版本管理器推断，终端实际版本可能不同。",
                               "Inferred from paths or version managers. Your shell may differ."))
                    .font(.callout).foregroundStyle(.secondary)
            }
            Divider()
            HStack {
                Button(L10n.tr("复制路径", "Copy path")) { copy(item.root.path); showDetail = false }
                Button(L10n.tr("访达定位", "Reveal"), action: reveal)
                if let upgrade, !item.isService, !item.running {
                    ManagedUpgradeButton(item: upgrade, name: item.name, version: item.version ?? "—")
                }
            }.buttonStyle(ToolActionStyle(.secondary, compact: true))
            if item.isService || upgrade == nil || item.running {
                Text(item.isService ? L10n.tr("服务可能包含数据库和配置，请通过原安装工具维护。", "Manage services and databases with the original installer.") :
                        item.running ? L10n.tr("请先结束相关进程并刷新。", "Stop related processes and refresh.") :
                        L10n.tr("请通过原版本管理器或安装来源更新。", "Update through the original version manager or installer."))
                    .font(.callout).foregroundStyle(.secondary)
            }
        }.fixedSize(horizontal: false, vertical: true).frame(width: 350, alignment: .leading).padding(16)
    }

    private func detail(_ name: String, _ value: String) -> some View {
        GridRow(alignment: .top) {
            Text(name).foregroundStyle(.secondary).fixedSize()
            Text(value).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func reveal() {
        showDetail = false
        NSWorkspace.shared.activateFileViewerSelecting([item.root])
    }

    private func copy(_ value: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
    }
}
