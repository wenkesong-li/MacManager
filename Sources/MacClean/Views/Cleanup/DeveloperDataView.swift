import SwiftUI
import MacCleanKit

private typealias DevEntry = DeveloperInventory.Entry
private typealias DevKind = DeveloperInventory.Kind

private extension DevEntry {
    var canMove: Bool { kind != .installed && !partial && file != nil && location != nil }
    var application: Bool { kind == .installed && url.pathExtension.lowercased() == "app" }
    var sizeText: String { (partial ? "≥ " : "") + FileSizeFormatter.format(bytes) }
}

struct DeveloperDataView: View {
    @Environment(AppState.self) private var state
    @Environment(\.moduleIsSelected) private var visible
    @State private var entries: [DevEntry] = []
    @State private var kind: DevKind? = .installed
    @State private var selected: Set<String> = []
    @State private var query = ""
    @State private var sort = Order.size
    @State private var measured = 0
    @State private var scanned = false
    @State private var runtimes: [DeveloperRuntime] = []
    @State private var folders = UserDefaults.standard.stringArray(forKey: "developerRuntimeFolders") ?? []
    @State private var containers = false
    @State private var runtimeBusy = false
    @State private var upgrades = ManagedUpgradeCenter.shared
    @State private var moving = false
    @State private var task: Task<Void, Never>?
    @State private var generation = 0
    @State private var review: Review?
    @State private var feedback: String?

    private enum Order: CaseIterable, Identifiable {
        case size, name, date
        var id: Self { self }
        var title: String {
            switch self {
            case .size: L10n.tr("占用从大到小", "Largest first")
            case .name: L10n.tr("名称", "Name")
            case .date: L10n.tr("最近修改", "Recently modified")
            }
        }
    }

    private struct Review: Identifiable {
        let id = UUID()
        let items: [DevEntry]
    }

    private var matches: [DevEntry] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return entries.filter { entry in
            entry.kind == kind && (term.isEmpty ||
                [entry.name, entry.version ?? "", entry.source, entry.url.path, entry.bundleID ?? ""]
                    .contains { $0.localizedCaseInsensitiveContains(term) })
        }.sorted { lhs, rhs in
            switch sort {
            case .size where lhs.bytes != rhs.bytes: return lhs.bytes > rhs.bytes
            case .date where lhs.modified != rhs.modified: return (lhs.modified ?? .distantPast) > (rhs.modified ?? .distantPast)
            default:
                let order = lhs.name.localizedStandardCompare(rhs.name)
                return order == .orderedSame ? lhs.id < rhs.id : order == .orderedAscending
            }
        }
    }

    var body: some View {
        let items = matches
        let chosen = items.filter { $0.canMove && selected.contains($0.id) }
        VStack(spacing: 13) {
            HStack {
                ToolHeader(item: .diskHogs, subtitle: DiskHogsText.subtitle)
                Spacer(minLength: 4)
                if kind != nil || !containers {
                    if task != nil {
                        ProgressView().controlSize(.small)
                        Button(L10n.tr("停止扫描", "Stop scan")) { stop() }
                            .buttonStyle(ToolActionStyle(.secondary, compact: true))
                    } else {
                        Button { scan() } label: {
                            Label(scanned ? L10n.tr("重新扫描", "Rescan") : L10n.tr("扫描", "Scan"),
                                  systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(ToolActionStyle(.primary)).fixedSize().disabled(moving || upgrades.busy)
                    }
                }
            }
            DeveloperNavigation(page: .diskHogs)
            HStack(spacing: 9) {
                tab(.installed, L10n.tr("已安装", "Installed"), "terminal", .indigo)
                tab(.installer, L10n.tr("安装包", "Installers"), "shippingbox", .orange)
                tab(.cache, L10n.tr("开发缓存", "Caches"), "externaldrive", .teal)
                tab(nil, L10n.tr("运行环境", "Runtimes"), "cube", .blue)
            }
            .disabled(moving || runtimeBusy)
            ManagedUpgradeStatus()
            if kind == nil {
                RuntimePanel(runtimes: runtimes, entries: entries, scanning: task != nil,
                             folders: $folders, containers: $containers, working: $runtimeBusy)
            } else {
                if let feedback {
                    HStack {
                        Text(feedback).font(.callout).lineLimit(5).textSelection(.enabled)
                        Spacer()
                        Button { self.feedback = nil } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain).accessibilityLabel(L10n.tr("关闭提示", "Dismiss"))
                    }.padding(10).toolSurface()
                }
                inventory(items, chosen: chosen)
            }
        }
        .padding(.horizontal, 22).padding(.vertical, 17)
        .onAppear { if !scanned && task == nil { scan() } }
        .onChange(of: query) { selected.removeAll() }
        .onChange(of: kind) { query = ""; selected.removeAll(); feedback = nil }
        .onDisappear { stop() }
        .onChange(of: visible) { _, active in
            if active { folders = UserDefaults.standard.stringArray(forKey: "developerRuntimeFolders") ?? [] }
        }
        .onChange(of: folders) {
            UserDefaults.standard.set(folders, forKey: "developerRuntimeFolders")
            stop()
            scan()
        }
        .onChange(of: upgrades.revision) { stop(); scan() }
        .respondsToModuleShortcuts(onScan: scan, onClean: { review = Review(items: chosen) },
            canScan: (kind != nil || !containers) && task == nil && !moving && !upgrades.busy && review == nil,
            canClean: !chosen.isEmpty && task == nil && !moving && !upgrades.busy && review == nil)
        .sheet(item: $review) { snapshot in
            DeveloperRemovalReview(items: snapshot.items) {
                review = nil
                move(snapshot.items)
            }
        }
    }

    private func tab(_ value: DevKind?, _ title: String, _ icon: String, _ color: Color) -> some View {
        let rows = entries.filter { $0.kind == value }
        let current = value == kind
        let size = FileSizeFormatter.format(rows.reduce(0) { $0 + $1.bytes })
        let label = rows.contains(where: \.partial) ? "≥ " + size : size
        return Button { kind = value } label: {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    Image(systemName: icon).foregroundStyle(color)
                    Text(title).font(.system(size: 12, weight: .medium))
                    Spacer(minLength: 0)
                    if value != nil && scanned {
                        Text("\(rows.count)").font(.caption).foregroundStyle(.secondary)
                    }
                }
                if value == nil {
                    Text(scanned ? L10n.tr("\(runtimes.count) 个环境", "\(runtimes.count) runtimes") : "—")
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                } else {
                    Text(scanned ? label : "—").font(.system(size: 16, weight: .bold, design: .rounded))
                        .monospacedDigit()
                }
            }
            .lineLimit(1).minimumScaleFactor(0.75)
            .padding(.horizontal, 11).frame(maxWidth: .infinity, minHeight: 68, alignment: .leading)
            .background(color.opacity(current ? 0.13 : 0.025), in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(color.opacity(current ? 0.65 : 0.13),
                                                                      lineWidth: current ? 1.5 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(title).accessibilityValue(value == nil ? String(runtimes.count) : label)
        .accessibilityAddTraits(current ? .isSelected : [])
    }

    private func inventory(_ items: [DevEntry], chosen: [DevEntry]) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 9) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(L10n.tr("搜索名称、版本或路径", "Search name, version or path"), text: $query)
                    .textFieldStyle(.plain)
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).accessibilityLabel(L10n.tr("清除搜索", "Clear search"))
                }
                Text("\(items.count)").foregroundStyle(.secondary).monospacedDigit()
                Picker(L10n.tr("排序", "Sort"), selection: $sort) {
                    ForEach(Order.allCases) { Text($0.title).tag($0) }
                }.labelsHidden().frame(width: 133)
            }.padding(14)
            Divider()
            if task != nil {
                VStack(spacing: 12) {
                    ProgressView().controlSize(.regular)
                    Text(L10n.tr("正在扫描，已统计 \(measured) 项", "Scanning · \(measured) measured"))
                        .foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if items.isEmpty {
                ContentUnavailableView {
                    Label(emptyTitle, systemImage: query.isEmpty ? "externaldrive" : "magnifyingglass")
                } actions: {
                    if !query.isEmpty {
                        Button(L10n.tr("清除搜索", "Clear search")) { query = "" }
                            .buttonStyle(ToolActionStyle(.secondary, compact: true))
                    }
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(items) { entry in
                            DeveloperDataRow(entry: entry, checked: selected.contains(entry.id),
                                toggle: {
                                    if !selected.insert(entry.id).inserted { selected.remove(entry.id) }
                                },
                                uninstall: { state.openUninstaller(forAppPath: entry.url.path(percentEncoded: false)) })
                            Divider().padding(.leading, 12)
                        }
                    }.padding(.horizontal, 8)
                }
                .id(kind)
            }
            Divider()
            footer(items, chosen: chosen).padding(12)
        }
        .toolSurface()
        .disabled(moving || upgrades.busy)
    }

    private var emptyTitle: String {
        if !query.isEmpty { return L10n.tr("没有匹配的项目", "No matches") }
        if !scanned { return L10n.tr("扫描已停止", "Scan stopped") }
        return L10n.tr("未发现可读取的项目", "No readable items found")
    }

    private func footer(_ items: [DevEntry], chosen: [DevEntry]) -> some View {
        let eligible = Set(items.filter(\.canMove).map(\.id))
        let size = FileSizeFormatter.format(chosen.reduce(0) { $0 + $1.bytes })
        return HStack(spacing: 10) {
            if moving {
                ProgressView().controlSize(.small)
                Text(L10n.tr("正在移到废纸篓…", "Moving to Trash…"))
                Spacer()
            } else if kind == .installed || eligible.isEmpty || task != nil {
                Text(scopeNote).foregroundStyle(.secondary).font(.callout).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            } else {
                let all = !eligible.isEmpty && selected == eligible
                Button(all ? L10n.tr("取消全选", "Deselect all") : L10n.tr("全选可清理项", "Select eligible")) {
                    selected = all ? [] : eligible
                }.buttonStyle(ToolActionStyle(.secondary, compact: true)).fixedSize()
                if chosen.isEmpty {
                    Text(scopeNote).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                } else {
                    Text(L10n.tr("已选 \(chosen.count) 项 · \(size)", "\(chosen.count) selected · \(size)"))
                        .monospacedDigit()
                }
                Spacer(minLength: 1)
                Button(L10n.tr("移到废纸篓…", "Move to Trash…")) { review = Review(items: chosen) }
                    .buttonStyle(ToolActionStyle(.destructive, compact: true)).disabled(chosen.isEmpty).fixedSize()
            }
        }
    }

    private var scopeNote: String {
        switch kind {
        case .installed: L10n.tr("统计开发应用与常见工具链。应用可转到卸载器，命令行工具请使用原包管理器管理。",
                              "Review developer apps and toolchains. Use Uninstaller for apps and the original package manager for command-line tools.")
        case .installer: L10n.tr("包含下载和桌面及下一级文件夹中的各类安装包。移除前请核对文件。",
                              "Includes installers in Downloads and Desktop, one folder deep. Review the files first.")
        default: L10n.tr("清理前请停止构建和包管理命令。只读项目不会被选中。",
                         "Stop builds and package managers before cleanup. Read-only items cannot be selected.")
        }
    }

    private func scan() {
        guard !moving, task == nil, !upgrades.busy else { return }
        generation &+= 1
        let token = generation
        measured = 0
        selected.removeAll()
        task = Task {
            let result = await DeveloperInventory.scanWithRuntimes(folders: folders.map { URL(filePath: $0) }) { count in
                Task { @MainActor in
                    if generation == token, task != nil { measured = count }
                }
            }
            guard !Task.isCancelled, generation == token else { return }
            entries = result.entries
            runtimes = result.runtimes
            scanned = true
            task = nil
        }
    }

    private func stop() {
        generation &+= 1
        task?.cancel()
        task = nil
    }

    private func move(_ items: [DevEntry]) {
        guard !moving, !upgrades.busy, task == nil, !items.isEmpty else { return }
        moving = true
        Task {
            let result = await DeveloperCleanup.moveToTrash(items, engine: state.cleaningEngine)
            moving = false
            feedback = result
            scan()
        }
    }
}

private struct DeveloperDataRow: View {
    let entry: DevEntry
    let checked: Bool
    let toggle: () -> Void
    let uninstall: () -> Void
    @State private var hovered = false
    @State private var showingDetail = false

    private var icon: String {
        switch entry.kind {
        case .installed: "terminal.fill"
        case .cache: "externaldrive.fill"
        case .installer: "shippingbox.fill"
        }
    }

    var body: some View {
        HStack(spacing: 9) {
            Button {
                if entry.canMove { toggle() }
                else { showingDetail.toggle() }
            } label: {
                HStack(spacing: 10) {
                    if entry.kind != .installed {
                        Image(systemName: !entry.canMove ? "lock" : checked ? "checkmark.square.fill" : "square")
                            .font(.system(size: 15)).frame(width: 17)
                            .foregroundStyle(checked ? Color.accentColor : Color.secondary)
                    }
                    if entry.application {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: entry.url.path))
                            .resizable().frame(width: 32, height: 32)
                    } else {
                        Image(systemName: icon).foregroundStyle(.indigo)
                            .frame(width: 32, height: 32)
                            .background(.indigo.opacity(0.09), in: RoundedRectangle(cornerRadius: 9))
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(entry.name).font(.body.weight(.semibold)).truncationMode(.middle)
                            if let version = entry.version {
                                Text(version).font(.caption.monospacedDigit()).foregroundStyle(.indigo)
                                    .lineLimit(1).padding(.horizontal, 5).padding(.vertical, 2)
                                    .background(.indigo.opacity(0.10), in: RoundedRectangle(cornerRadius: 5))
                            }
                        }
                        Text(entry.url.path).font(.caption).foregroundStyle(.secondary)
                            .truncationMode(.middle)
                    }
                    .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    VStack(alignment: .trailing, spacing: 4) {
                        Text(entry.sizeText).font(.body.weight(.medium)).monospacedDigit()
                        if entry.partial {
                            Text(L10n.tr("部分统计", "Partial")).foregroundStyle(.orange)
                        } else if entry.kind != .installed && !entry.canMove {
                            Text(L10n.tr("只读", "Read only")).foregroundStyle(.secondary)
                        } else {
                            Text(entry.source).foregroundStyle(.secondary).lineLimit(1).frame(maxWidth: 108, alignment: .trailing)
                        }
                    }
                    .font(.caption)
                }
                .padding(.vertical, 10).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(checked ? .isSelected : [])
            .help(entry.url.path)
            Button(action: reveal) { Image(systemName: "folder") }
                .buttonStyle(ToolIconStyle())
                .accessibilityLabel(L10n.tr("在访达中显示", "Show in Finder"))
                .help(L10n.tr("在访达中显示", "Show in Finder"))
            Button { showingDetail.toggle() } label: { Image(systemName: "info.circle") }
                .buttonStyle(ToolIconStyle())
                .help(L10n.tr("版本、路径与管理", "Version, path and actions"))
                .accessibilityLabel(L10n.tr("管理 ", "Manage ") + entry.name)
                .popover(isPresented: $showingDetail, arrowEdge: .trailing) { details }
        }
        .padding(.horizontal, 9)
        .background(checked ? Color.indigo.opacity(0.10) : Color.primary.opacity(hovered ? 0.045 : 0),
                    in: RoundedRectangle(cornerRadius: 10))
        .onHover { hovered = $0 }
        .contextMenu {
            Button(L10n.tr("在访达中显示", "Show in Finder"), action: reveal)
            Button(L10n.tr("复制路径", "Copy path"), action: copyPath)
            if entry.application {
                Button(L10n.tr("在卸载器中查看", "Review in Uninstaller"), action: uninstall)
            }
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(entry.name).font(.headline)
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 8) {
                detail(L10n.tr("来源", "Source"), entry.source)
                if entry.kind != .cache {
                    detail(L10n.tr("版本", "Version"), entry.version ?? L10n.tr("未识别", "Unknown"))
                }
                detail(L10n.tr("磁盘占用", "On disk"), entry.sizeText)
                if let modified = entry.modified {
                    detail(L10n.tr("修改时间", "Modified"), modified.formatted(date: .abbreviated, time: .shortened))
                }
                if let id = entry.bundleID { detail("Bundle ID", id) }
                detail(L10n.tr("路径", "Path"), entry.url.path)
            }
            .textSelection(.enabled)
            if entry.version?.hasPrefix("≈") == true {
                Text(L10n.tr("版本来自安装包文件名，未经校验。", "Version inferred from the file name."))
                    .font(.callout).foregroundStyle(.secondary)
            }
            if entry.kind != .installed && !entry.canMove {
                Text(L10n.tr("该位置可能包含本地数据，或无法完整验证，已设为只读。",
                             "This location may contain local data or could not be verified. It is read-only."))
                    .font(.callout).foregroundStyle(.secondary)
            }
            Divider()
            HStack {
                Button(L10n.tr("复制路径", "Copy path")) { copyPath(); showingDetail = false }
                Button(L10n.tr("访达定位", "Reveal"), action: reveal)
                if entry.application {
                    Button(L10n.tr("转到卸载器", "Uninstaller")) { showingDetail = false; uninstall() }
                }
            }.buttonStyle(ToolActionStyle(.secondary, compact: true))
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(width: 342, alignment: .leading).padding(16)
    }

    private func detail(_ key: String, _ value: String) -> some View {
        GridRow(alignment: .top) {
            Text(key).foregroundStyle(.secondary).fixedSize()
            Text(value).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func reveal() {
        showingDetail = false
        NSWorkspace.shared.activateFileViewerSelecting([entry.url])
    }

    private func copyPath() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(entry.url.path, forType: .string)
    }
}

private struct DeveloperRemovalReview: View {
    let items: [DevEntry]
    let confirm: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let size = FileSizeFormatter.format(items.reduce(0) { $0 + $1.bytes })
        VStack(alignment: .leading, spacing: 14) {
            Label(L10n.tr("将 \(items.count) 项移到废纸篓？", "Move \(items.count) items to Trash?"), systemImage: "trash")
                .font(.title3.bold())
            let warning = items.first?.kind == .installer
                ? L10n.tr("合计 \(size)。只移动以下安装包，已安装的应用会保留。请确认磁盘映像已推出，且不再需要这些文件。",
                          "\(size) total. Installed apps are kept. Eject mounted images and check you no longer need these installers.")
                : L10n.tr("合计 \(size)。请先停止相关构建和包管理命令，清理缓存后可能需要重新下载依赖或编译。",
                          "\(size) in total. Stop related builds and package managers first. Caches may need to be downloaded or rebuilt.")
            Text(warning).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(items) { entry in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(entry.name).fontWeight(.medium)
                                Spacer()
                                Text(entry.sizeText).monospacedDigit()
                            }
                            Text(entry.url.path).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                        }.fixedSize(horizontal: false, vertical: true)
                    }
                }.padding(12)
            }
            .frame(maxHeight: 245).toolSurface()
            HStack {
                Spacer()
                Button(L10n.tr("取消", "Cancel")) { dismiss() }
                    .keyboardShortcut(.cancelAction).buttonStyle(ToolActionStyle(.secondary))
                Button(L10n.tr("移到废纸篓", "Move to Trash"), action: confirm)
                    .buttonStyle(ToolActionStyle(.destructive))
            }
        }
        .frame(width: 440).padding(22)
    }
}
