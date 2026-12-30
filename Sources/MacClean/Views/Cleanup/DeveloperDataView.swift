import SwiftUI
import MacCleanKit

private typealias DevEntry = DeveloperInventory.Entry
private typealias DevKind = DeveloperInventory.Kind

private extension DevEntry {
    var canMove: Bool { kind != .installed && !partial && file != nil && location != nil }
    var application: Bool { kind == .installed && url.pathExtension.lowercased() == "app" }
    var sizeText: String { (partial ? "≥ " : "") + FileSizeFormatter.format(bytes) }
}

/// Shared instrument strip. Storage gauges use the measured subtotal as
/// denominator. Runtime gauges refer to process counts, never directory sizes.
enum DeveloperPalette {
    static let violet = Color(light: Color(red: 0.40, green: 0.26, blue: 0.81),
                              dark: Color(red: 0.73, green: 0.62, blue: 1.0))
    static let aqua = Color(light: Color(red: 0.0, green: 0.45, blue: 0.55),
                            dark: Color(red: 0.28, green: 0.89, blue: 0.96))
}

struct DeveloperDeck<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        DeveloperMetricLayout { content() }
            .padding(4)
            .background(LinearGradient(colors: [Color.managerAccent.opacity(0.045),
                                                DeveloperPalette.violet.opacity(0.025),
                                                DeveloperPalette.aqua.opacity(0.055)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: RoundedRectangle(cornerRadius: 13))
            .toolSurface()
    }
}

/// Keep the three/four metric tabs aligned even when their translated
/// captions have very different lengths. Avoid a lone fourth tab.
private struct DeveloperMetricLayout: Layout {
    private let gap: CGFloat = 3

    private func grid(_ children: Subviews, width: CGFloat?) -> (columns: Int, cell: CGSize, total: CGSize) {
        let count = max(1, children.count)
        let available = width.flatMap { $0.isFinite ? max(0, $0) : nil } ?? CGFloat(count) * 175
        let columns = count == 4 && available < 492 ? 2 : count
        let rows = (count + columns - 1) / columns
        let w = max(0, (available + gap) / CGFloat(columns) - gap)
        let h = children.reduce(CGFloat.zero) { height, child in
            max(height, child.sizeThatFits(.init(width: w, height: nil)).height)
        }
        return (columns, CGSize(width: w, height: h),
                CGSize(width: available, height: (h + gap) * CGFloat(rows) - gap))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        grid(subviews, width: proposal.width).total
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let placement = grid(subviews, width: bounds.width)
        for (index, child) in subviews.enumerated() {
            let x = bounds.minX + CGFloat(index % placement.columns) * (placement.cell.width + gap)
            let y = bounds.minY + CGFloat(index / placement.columns) * (placement.cell.height + gap)
            child.place(at: CGPoint(x: x, y: y), anchor: .topLeading, proposal: .init(placement.cell))
        }
    }
}

struct DeveloperMetric: View {
    let title: String
    let icon: String
    let tint: Color
    let value: String
    let share: Double
    let selected: Bool
    let hint: String
    let action: () -> Void
    @Environment(\.reduceWorkspaceMotion) private var reduced

    var body: some View {
        Button(action: action) {
            metricLabel
                .padding(.horizontal, 9).padding(.vertical, 6)
                .frame(maxWidth: .infinity, minHeight: 58, maxHeight: .infinity, alignment: .leading)
                .background { if selected { selectionHighlight } }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .modifier(ToolFeedback(radius: 10, tint: tint))
        .help("\(title) · \(value)\n\(hint)")
        .accessibilityLabel(title).accessibilityValue(value + " · " + hint)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var metricLabel: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                gauge(32)
                VStack(alignment: .leading, spacing: 3) {
                    caption
                    reading
                }
            }.fixedSize()
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) { gauge(18); caption.lineLimit(2) }
                reading.lineLimit(2)
            }
        }
        .minimumScaleFactor(0.88).multilineTextAlignment(.leading)
    }

    private var selectionHighlight: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        let colors: [Color] = [self.tint.opacity(0.16), self.tint.opacity(0.045)]
        let background = LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
        return shape.fill(background)
            .overlay(shape.strokeBorder(self.tint.opacity(0.26)))
            .overlay(alignment: .bottom) { Capsule().fill(self.tint).frame(width: 26, height: 3) }
    }

    private var caption: some View {
        Text(title).font(.system(size: 12, weight: .medium))
            .foregroundStyle(selected ? tint : Color.managerMuted)
    }

    private var reading: some View {
        Text(value).font(.system(size: 16, weight: .semibold, design: .rounded)).monospacedDigit()
    }

    private func gauge(_ diameter: CGFloat) -> some View {
        ZStack {
            Circle().stroke(tint.opacity(0.15), lineWidth: diameter * 0.095)
            Circle().trim(from: 0, to: min(1, max(0, share)))
                .stroke(AngularGradient(colors: [tint, tint.opacity(0.65), tint], center: .center),
                        style: StrokeStyle(lineWidth: diameter * 0.095, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(reduced ? nil : .easeOut(duration: 0.32), value: share)
            ManagerSymbol(icon).font(.system(size: diameter * 0.4, weight: .semibold)).foregroundStyle(tint)
        }.frame(width: diameter, height: diameter).accessibilityHidden(true)
    }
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
    @State private var interrupted = false
    @State private var scanned = false
    @State private var runtimes: [DeveloperRuntime] = []
    @State private var folders = UserDefaults.standard.stringArray(forKey: "developerRuntimeFolders") ?? []
    @State private var containers = false
    @State private var versions: RuntimeVersionRequest?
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
        let items = task == nil ? matches : []
        let chosen = items.filter { $0.canMove && selected.contains($0.id) }
        VStack(spacing: 13) {
            ToolHeadingLayout {
                ToolHeader(item: .diskHogs, subtitle: inventorySubtitle)
                if kind != nil || !containers {
                    RuntimeVersionButton(request: $versions, scope: "developer.data")
                        .disabled(moving || runtimeBusy || upgrades.busy || review != nil)
                    if task != nil {
                        Button(L10n.tr("停止扫描", "Stop scan")) {
                            stop()
                            interrupted = true
                        }
                        .buttonStyle(ToolActionStyle(.secondary, compact: true))
                    } else {
                        Button { scan() } label: {
                            Label(scanned ? L10n.tr("重新扫描", "Rescan") : L10n.tr("扫描", "Scan"),
                                  managerSymbol: "arrow.clockwise")
                        }
                        .buttonStyle(ToolActionStyle(.primary)).fixedSize().disabled(moving || upgrades.busy)
                    }
                }
            }
            let measuredBytes = entries.reduce(0.0) { $0 + Double($1.bytes) }
            DeveloperDeck {
                tab(.installed, L10n.tr("已安装", "Installed"), "terminal", .managerAccent, measuredBytes)
                tab(.installer, L10n.tr("安装包", "Installers"), "shippingbox", DeveloperPalette.violet, measuredBytes)
                tab(.cache, L10n.tr("开发缓存", "Caches"), "externaldrive", DeveloperPalette.aqua, measuredBytes)
                let running = runtimes.filter(\.running).count
                DeveloperMetric(title: L10n.tr("运行环境", "Runtimes"), icon: "cpu", tint: .managerAccent,
                    value: scanned ? "\(running) / \(runtimes.count)" : "—",
                    share: Double(running) / Double(max(1, runtimes.count)), selected: kind == nil,
                    hint: L10n.tr("运行中 / 检测到的环境", "Running / detected runtimes")) { kind = nil }
            }
            .disabled(moving || runtimeBusy)
            ManagedUpgradeStatus()
            if kind == nil {
                RuntimePanel(runtimes: runtimes, entries: entries, scanning: task != nil,
                             folders: $folders, containers: $containers, working: $runtimeBusy, versions: $versions)
            } else {
                if let feedback {
                    HStack {
                        Text(feedback).font(.callout).lineLimit(5).textSelection(.enabled)
                        Spacer()
                        Button { self.feedback = nil } label: { ManagerSymbol("xmark.circle.fill") }
                            .buttonStyle(ToolIconStyle(compact: true))
                            .help(L10n.tr("关闭提示", "Dismiss")).accessibilityLabel(L10n.tr("关闭提示", "Dismiss"))
                    }.padding(10).toolSurface()
                }
                inventory(items, chosen: chosen)
                    .taskStage(task != nil)
            }
        }
        .padding(.horizontal, 22).padding(.vertical, 17)
        .onAppear {
            ToolchainCenter.shared.loadIfNeeded()
            if !scanned && task == nil { scan() }
        }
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
            canScan: (kind != nil || !containers) && task == nil && !moving && !upgrades.busy && review == nil && versions == nil,
            canClean: !chosen.isEmpty && task == nil && !moving && !upgrades.busy && review == nil && versions == nil)
        .sheet(item: $versions) { request in ToolchainPicker(tool: request.tool) }
        .sheet(item: $review) { snapshot in
            DeveloperRemovalReview(items: snapshot.items) {
                review = nil
                move(snapshot.items)
            }
        }
    }

    private func tab(_ value: DevKind, _ title: String, _ icon: String, _ color: Color, _ total: Double) -> some View {
        let rows = entries.filter { $0.kind == value }
        let bytes = rows.reduce(0) { $0 + $1.bytes }
        let label = (rows.contains(where: \.partial) ? "≥ " : "") + FileSizeFormatter.format(bytes)
        let share = Double(bytes) / max(1, total)
        let ratio = share.formatted(.percent.precision(.fractionLength(1)))
        let tip = L10n.format("\(rows.count) 项，占已统计空间的 \(ratio)", "\(rows.count) items · \(ratio) of measured storage")
        return DeveloperMetric(title: title, icon: icon, tint: color, value: scanned ? label : "—",
                               share: share, selected: value == kind, hint: scanned ? tip : title) {
            kind = value
        }
    }

    private func inventory(_ items: [DevEntry], chosen: [DevEntry]) -> some View {
        VStack(spacing: 0) {
            ToolHeadingLayout(spacing: 8, minimumTitleWidth: 214) {
                HStack {
                    ToolSearchField(L10n.tr("搜索名称、版本或路径", "Search name, version or path"), text: $query)
                        .frame(minWidth: 165)
                    Text("\(items.count)").foregroundStyle(Color.managerMuted).monospacedDigit().fixedSize()
                }
                Picker(L10n.tr("排序", "Sort"), selection: $sort) {
                    ForEach(Order.allCases) { Text($0.title).tag($0) }
                }.labelsHidden().frame(minWidth: 112, maxWidth: 245)
            }.padding(.horizontal, 13).padding(.vertical, 10)
            .background(Color.managerAccent.opacity(0.025))
            Divider()
            if task != nil {
                CatalogActivity(L10n.format("正在扫描，已统计 \(measured) 项", "Scanning · \(measured) measured"))
            } else if items.isEmpty {
                ContentUnavailableView {
                    Label(emptyTitle, managerSymbol: query.isEmpty ? "externaldrive" : "magnifyingglass")
                } actions: {
                    if !query.isEmpty {
                        Button(L10n.tr("清除搜索", "Clear search")) { query = "" }
                            .buttonStyle(ToolActionStyle(.secondary, compact: true))
                    }
                }
            } else {
                let peak = items.lazy.map(\.bytes).max() ?? 0
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(items) { entry in
                            DeveloperDataRow(entry: entry, peak: peak, checked: selected.contains(entry.id),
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

    private var inventorySubtitle: String {
        guard interrupted else { return DiskHogsText.subtitle }
        return scanned
            ? L10n.tr("已停止扫描，仍显示上次结果。", "Scan stopped. Showing previous results.")
            : L10n.tr("扫描已停止", "Scan stopped")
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
                TaskActivity(L10n.tr("正在移到废纸篓…", "Moving to Trash…"))
                    .frame(maxWidth: .infinity, alignment: .leading)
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
                    Text(L10n.format("已选 \(chosen.count) 项 · \(size)", "\(chosen.count) selected · \(size)"))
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
        interrupted = false
        selected.removeAll()
        task = Task {
            let result = await DeveloperInventory.scanWithRuntimes(folders: folders.map { URL(filePath: $0) }) { count in
                Task { @MainActor in
                    if generation == token, task != nil { measured = max(measured, count) }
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
            state.localTrashRevision &+= 1
            scan()
        }
    }
}

struct DeveloperUsageLine: View {
    let amount: UInt64
    let total: UInt64

    var body: some View {
        GeometryReader { bounds in
            Capsule().fill(Color.managerMuted.opacity(0.12))
            Capsule().fill(LinearGradient(colors: [.managerAccent, DeveloperPalette.aqua],
                                          startPoint: .leading, endPoint: .trailing))
                .frame(width: bounds.size.width * min(1, CGFloat(amount) / CGFloat(max(total, 1))))
        }.frame(width: 82, height: 3).accessibilityHidden(true)
    }
}

private struct DeveloperDataRow: View {
    let entry: DevEntry
    let peak: UInt64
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
                        ManagerSymbol(!entry.canMove ? "lock" : checked ? "checkmark.square.fill" : "square")
                            .font(.system(size: 15)).frame(width: 17)
                            .foregroundStyle(checked ? Color.accentColor : Color.secondary)
                    }
                    if entry.application {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: entry.url.path))
                            .resizable().frame(width: 32, height: 32)
                    } else {
                        ManagerSymbol(icon).foregroundStyle(Color.managerAccent)
                            .frame(width: 32, height: 32)
                            .background(Color.managerAccent.opacity(0.09), in: RoundedRectangle(cornerRadius: 9))
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(entry.name).font(.body.weight(.semibold)).truncationMode(.middle).layoutPriority(1)
                            if let version = entry.version {
                                Text(version).font(.caption.monospacedDigit()).foregroundStyle(Color.managerAccent)
                                    .lineLimit(1).padding(.horizontal, 5).padding(.vertical, 2)
                                    .background(Color.managerAccent.opacity(0.10), in: RoundedRectangle(cornerRadius: 5))
                            }
                        }
                        Text(entry.url.path).font(.caption).foregroundStyle(.secondary)
                            .truncationMode(.middle)
                    }
                    .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    VStack(alignment: .trailing, spacing: 4) {
                        Text(entry.sizeText).font(.body.weight(.semibold)).monospacedDigit()
                        DeveloperUsageLine(amount: entry.bytes, total: peak)
                            .help(L10n.tr("与列表中最大项比较", "Relative to the largest visible item"))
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
            Button(action: reveal) { ManagerSymbol("folder") }
                .buttonStyle(ToolIconStyle())
                .accessibilityLabel(L10n.tr("在访达中显示", "Show in Finder"))
                .help(L10n.tr("在访达中显示", "Show in Finder"))
            Button { showingDetail.toggle() } label: { ManagerSymbol("info.circle") }
                .buttonStyle(ToolIconStyle())
                .help(L10n.tr("版本、路径与管理", "Version, path and actions"))
                .accessibilityLabel(L10n.tr("管理 ", "Manage ") + entry.name)
                .popover(isPresented: $showingDetail, arrowEdge: .trailing) { details }
        }
        .padding(.horizontal, 9)
        .background(checked ? Color.managerAccent.opacity(0.10) : Color.primary.opacity(hovered ? 0.045 : 0),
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
                    detail(L10n.tr("修改时间", "Modified"), modified.displayString(date: .abbreviated, time: .shortened))
                }
                if let id = entry.bundleID { detail(L10n.tr("应用标识符", "Bundle ID"), id) }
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
            Label(L10n.format("将 \(items.count) 项移到废纸篓？", "Move \(items.count) items to Trash?"), managerSymbol: "trash")
                .font(.title3.bold())
            let warning = items.first?.kind == .installer
                ? L10n.format("合计 \(size)。只移动以下安装包，已安装的应用会保留。请确认磁盘映像已推出，且不再需要这些文件。",
                          "\(size) total. Installed apps are kept. Eject mounted images and check you no longer need these installers.")
                : L10n.format("合计 \(size)。请先停止相关构建和包管理命令，清理缓存后可能需要重新下载依赖或编译。",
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
