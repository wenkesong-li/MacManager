import AppKit
import SwiftUI
import MacCleanKit

struct RuntimePanel: View {
    let runtimes: [DeveloperRuntime]
    let entries: [DeveloperInventory.Entry]
    let scanning: Bool
    @Binding var folders: [String]
    @Binding var containers: Bool
    @Binding var working: Bool
    @State private var query = ""
    @State private var filter = Filter.all

    private enum Filter: CaseIterable, Identifiable {
        case all, languages, services, running
        var id: Self { self }
        var name: String {
            switch self {
            case .all: L10n.tr("全部", "All")
            case .languages: L10n.tr("语言与工具", "Languages & tools")
            case .services: L10n.tr("服务", "Services")
            case .running: L10n.tr("运行中", "Running")
            }
        }

        func accepts(_ item: DeveloperRuntime) -> Bool {
            switch self {
            case .all: true
            case .languages: !item.isService
            case .services: item.isService
            case .running: item.running
            }
        }
    }

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Picker(L10n.tr("环境分类", "Runtime type"), selection: $containers) {
                    Text(L10n.tr("语言与服务", "Languages & services")).tag(false)
                    Text(L10n.tr("Docker 与模拟器", "Docker & simulators")).tag(true)
                }.labelsHidden().pickerStyle(.segmented).frame(maxWidth: 320)
                Spacer()
                if !containers {
                    Button {
                        ManagerStatus.shared.open(.devControl)
                    } label: {
                        Label(SidebarItem.devControl.title, systemImage: "switch.2")
                    }.buttonStyle(ToolActionStyle(.secondary, compact: true))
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
                    .fixedSize().disabled(scanning)
                }
            }.disabled(working)
            if containers {
                DiskHogsView(isWorking: $working)
            } else {
                inventory
            }
        }
    }

    private var inventory: some View {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let visible = runtimes.filter { item in
            filter.accepts(item) && (term.isEmpty ||
              [item.name, item.source, item.version ?? "", item.distributionVersion ?? "", item.root.path, item.executable?.path ?? ""]
                .contains { $0.localizedCaseInsensitiveContains(term) })
        }
        let sizes = Dictionary(entries.filter { $0.kind == .installed }.map { ($0.url.path, $0) },
                               uniquingKeysWith: { first, _ in first })
        return VStack(spacing: 0) {
            HStack(spacing: 9) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(L10n.tr("搜索 Node.js、MySQL、版本或路径", "Search runtime, version or path"), text: $query)
                    .textFieldStyle(.plain)
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).accessibilityLabel(L10n.tr("清除搜索", "Clear search"))
                }
                Text("\(visible.count)").foregroundStyle(.secondary)
                Picker(L10n.tr("筛选", "Filter"), selection: $filter) {
                    ForEach(Filter.allCases) { Text($0.name).tag($0) }
                }.labelsHidden().frame(width: 132)
            }.padding(12)
            Divider()
            if scanning {
                ProgressView(L10n.tr("正在识别版本和进程…", "Checking versions and processes…"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if visible.isEmpty {
                ContentUnavailableView {
                    Label(L10n.tr("未找到匹配的环境", "No matching runtimes"), systemImage: "terminal")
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
                            RuntimeLine(item: item, size: sizes[item.root.path])
                            Divider().padding(.leading, 48)
                        }
                    }.padding(.horizontal, 10)
                }
                .id(filter)
            }
            Divider()
            Text(L10n.tr("点击查看路径和版本。状态以本次扫描为准，目录占用可能包含数据和备份，与「已安装」不重复累计。",
                         "Select for paths and versions. Status is a snapshot. Sizes may include data and backups and overlap Installed."))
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
                    Image(systemName: item.isService ? "server.rack" : "terminal.fill")
                        .foregroundStyle(item.isService ? Color.teal : Color.indigo)
                        .frame(width: 32, height: 32)
                        .background((item.isService ? Color.teal : Color.indigo).opacity(0.1),
                                    in: RoundedRectangle(cornerRadius: 9))
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(item.name).font(.body.weight(.semibold)).layoutPriority(1)
                            if let version = item.version {
                                Text(version).font(.caption.monospacedDigit()).foregroundStyle(.indigo)
                                    .padding(.horizontal, 5).padding(.vertical, 2)
                                    .background(.indigo.opacity(0.1), in: RoundedRectangle(cornerRadius: 5))
                            }
                            if item.active {
                                Text(L10n.tr("默认", "Default")).font(.caption.weight(.medium)).foregroundStyle(.teal)
                            }
                        }
                        Text(item.root.path).font(.caption).foregroundStyle(.secondary).truncationMode(.middle)
                    }.lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    VStack(alignment: .trailing, spacing: 4) {
                        Text(sizeLabel).font(.body.weight(.medium)).monospacedDigit()
                        if item.running {
                            Label(L10n.tr("运行中", "Running"), systemImage: "circle.fill").foregroundStyle(.green)
                        } else if item.isService {
                            Text(L10n.tr("未检测到进程", "Not detected")).foregroundStyle(.secondary)
                        } else {
                            Text(item.source).foregroundStyle(.secondary)
                        }
                    }.font(.caption).lineLimit(1).frame(maxWidth: 112, alignment: .trailing)
                }.padding(.vertical, 10).contentShape(Rectangle())
            }.buttonStyle(.plain).help(item.root.path)
            Button(action: reveal) { Image(systemName: "folder") }
                .buttonStyle(ToolIconStyle()).help(L10n.tr("在访达中显示", "Show in Finder"))
            Button { showDetail.toggle() } label: { Image(systemName: "info.circle") }
                .buttonStyle(ToolIconStyle()).accessibilityLabel(L10n.tr("管理 ", "Manage ") + item.name)
                .popover(isPresented: $showDetail, arrowEdge: .trailing) { details }
        }
        .padding(.horizontal, 8)
        .background(.primary.opacity(hovering ? 0.045 : 0), in: RoundedRectangle(cornerRadius: 10))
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
            if item.active {
                Text(L10n.tr("默认标记来自可识别的环境路径或版本管理器配置，单独的终端可能不同。",
                             "Default is inferred from known paths or version managers. Individual shells may differ."))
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
