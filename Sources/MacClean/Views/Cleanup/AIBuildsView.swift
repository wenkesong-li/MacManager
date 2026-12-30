import SwiftUI
import AppKit
import MacCleanKit

private typealias BuildEntry = AIBuildInventory.Entry
private typealias BuildKind = AIBuildDiscovery.Kind

private extension BuildKind {
    var title: String {
        switch self {
        case .package: L10n.tr("版本包", "Releases")
        case .build: L10n.tr("构建产物", "Builds")
        case .cache: L10n.tr("AI 缓存", "AI caches")
        }
    }

    var symbol: String {
        switch self {
        case .package: "shippingbox"
        case .build: "hammer"
        case .cache: "sparkles"
        }
    }

    var tint: Color {
        switch self {
        case .package: DeveloperPalette.violet
        case .build: .managerAccent
        case .cache: DeveloperPalette.aqua
        }
    }
}

private extension Array where Element == BuildEntry {
    var total: String {
        let bytes = reduce(UInt64(0)) { $0 + $1.bytes }
        return (contains(where: \.partial) ? "≥ " : "") + FileSizeFormatter.format(bytes)
    }
}

/// Group by the actual project directory. Identically named repos or worktrees
/// stay independent, and app-wide caches never inherit a project's selection.
private struct BuildGroup: Identifiable {
    enum Key: Hashable {
        case project(String)
        case globalCache(String)
        case other(String)

        init(_ entry: BuildEntry) {
            let item = entry.candidate
            if let root = item.projectRoot { self = .project(root.path) }
            else if item.kind == .cache { self = .globalCache(item.project) }
            else { self = .other(item.project) }
        }
    }

    let id: Key
    let entries: [BuildEntry]
    let bytes: UInt64
    let eligible: Set<String>
    let removable: UInt64

    var root: URL? { entries.first?.candidate.projectRoot }

    var title: String {
        switch id {
        case .project(let path): (path as NSString).lastPathComponent
        case .globalCache(let name), .other(let name): name
        }
    }

    var detail: String {
        switch id {
        case .project(let path): (path as NSString).abbreviatingWithTildeInPath
        case .globalCache: L10n.tr("全局 AI 缓存", "Global AI caches")
        case .other: L10n.tr("未关联项目", "No linked project")
        }
    }

    static func groups(for rows: [BuildEntry]) -> [BuildGroup] {
        Dictionary(grouping: rows, by: Key.init).map { key, items in
            let available = items.filter(\.canMove)
            return BuildGroup(id: key, entries: items, bytes: items.reduce(0) { $0 + $1.bytes },
                              eligible: Set(available.map(\.id)), removable: available.reduce(0) { $0 + $1.bytes })
        }.sorted { lhs, rhs in
            if lhs.bytes != rhs.bytes { return lhs.bytes > rhs.bytes }
            return (lhs.entries.first?.id ?? "") < (rhs.entries.first?.id ?? "")
        }
    }
}

struct AIBuildsView: View {
    @Environment(AppState.self) private var state
    @State private var report: AIBuildInventory.Report?
    @State private var selected: Set<String> = []
    @State private var expanded: Set<BuildGroup.Key> = []
    @State private var folders = UserDefaults.standard.stringArray(forKey: "aiBuildFolders") ?? []
    @State private var kind: BuildKind?
    @State private var query = ""
    @State private var age = 0
    private enum Scope { case all, projects, global }
    private enum SortOrder { case size, removable, title }
    @State private var scope = Scope.all
    @State private var order = SortOrder.size
    @State private var showScope = false
    @State private var task: Task<Void, Never>?
    @State private var waitingForUpgrade = false
    @State private var scanID = UUID()
    @State private var fullResults = false
    @State private var scanningFull = false
    @State private var status = ""
    @State private var progress: Double?
    @State private var moving = false
    @State private var message: String?
    @State private var review: Review?
    @State private var upgrades = ManagedUpgradeCenter.shared

    private struct Review: Identifiable {
        let id = UUID()
        let items: [BuildEntry]
    }

    private var roots: [URL] { folders.map { URL(fileURLWithPath: $0, isDirectory: true) } }
    private var busy: Bool { task != nil || moving || upgrades.busy }
    private var entries: [BuildEntry] { report?.entries ?? [] }
    private var matches: [BuildEntry] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let cutoff = Date().addingTimeInterval(-Double(age) * 86400)
        return entries.filter { item in
            let c = item.candidate
            if scope == .projects && c.projectRoot == nil { return false }
            if scope == .global && (c.projectRoot != nil || c.kind != .cache) { return false }
            return (kind == nil || kind == c.kind) && (age == 0 || item.modified < cutoff)
                && (term.isEmpty || [item.name, c.source, c.project, c.url.path, c.projectRoot?.path ?? "", c.version ?? ""]
                    .contains { $0.localizedCaseInsensitiveContains(term) })
        }
    }

    private func grouped(_ rows: [BuildEntry]) -> [BuildGroup] {
        let groups = BuildGroup.groups(for: rows)
        switch order {
        case .size: return groups
        case .removable: return groups.sorted { $0.removable > $1.removable }
        case .title: return groups.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        }
    }

    var body: some View {
        let rows = task == nil && !moving ? matches : []
        let available = rows.filter(\.canMove)
        let chosen = available.filter { selected.contains($0.id) }
        VStack(spacing: 12) {
            header
            if report != nil && task == nil && !moving {
                let total = entries.reduce(0.0) { $0 + Double($1.bytes) }
                DeveloperDeck {
                    summary(nil, L10n.tr("总占用", "Total size"), "internaldrive", .managerAccent, total)
                    ForEach([BuildKind.cache, .build, .package], id: \.self) { type in
                        summary(type, type.title, type.symbol, type.tint, total)
                    }
                }
                .disabled(busy)
            }
            if let message {
                HStack {
                    Text(message).font(.callout).lineLimit(4).help(message).textSelection(.enabled)
                    Spacer()
                    Button { self.message = nil } label: { ManagerSymbol("xmark.circle.fill") }
                        .buttonStyle(ToolIconStyle(compact: true))
                        .help(L10n.tr("关闭提示", "Dismiss")).accessibilityLabel(L10n.tr("关闭提示", "Dismiss"))
                }.padding(10).toolSurface()
            }
            VStack(spacing: 0) {
                if waitingForUpgrade {
                    ContentUnavailableView {
                        Label(L10n.tr("等待软件升级完成", "Waiting for software updates"), managerSymbol: "clock")
                    } description: {
                        Text(L10n.tr("升级结束后将自动开始快速扫描。", "A quick scan will start when the update finishes."))
                    } actions: {
                        Button(L10n.tr("取消等待", "Cancel wait")) { stop() }
                            .buttonStyle(ToolActionStyle(.secondary))
                    }
                } else if moving || task != nil {
                    progressView
                } else {
                    let groups = grouped(rows)
                    filters(available.filter(\.oldPackage), groups: groups)
                    if let report, report.incompleteCount > 0 {
                        let count = report.incompleteCount
                        let notice = fullResults
                            ? L10n.format("\(count) 处统计不完整，实际占用可能更高。", "\(count) incomplete items. Actual usage may be higher.")
                            : L10n.format("\(count) 处未完整检查，可使用全量扫描。", "\(count) locations not fully checked. Try a full scan.")
                        Label(notice, managerSymbol: fullResults ? "exclamationmark.triangle" : "info.circle")
                            .font(.caption).foregroundStyle(fullResults ? Color.orange : .secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 14).padding(.bottom, 8)
                    }
                    Divider()
                    if groups.isEmpty {
                        empty
                    } else {
                        results(groups)
                    }
                    Divider()
                    footer(available, chosen)
                }
            }
            .taskStage(moving || task != nil)
            .toolSurface()
        }
        .padding(.horizontal, 22).padding(.vertical, 17)
        .onAppear {
            guard report == nil, task == nil else { return }
            if upgrades.busy { waitingForUpgrade = true }
            else { scan(full: false) }
        }
        .onChange(of: upgrades.busy) { _, busy in
            if !busy && waitingForUpgrade { scan(full: false) }
        }
        .onDisappear { stop() }
        .onChange(of: query) { selected.removeAll() }
        .onChange(of: kind) { selected.removeAll() }
        .onChange(of: age) { selected.removeAll() }
        .onChange(of: scope) { _, value in
            selected.removeAll()
            if value == .global { kind = nil }
        }
        .respondsToModuleShortcuts(onScan: { scan(full: fullResults) }, onClean: { review = Review(items: chosen) },
            canScan: !busy && review == nil && !showScope,
            canClean: !busy && !chosen.isEmpty && review == nil && !showScope)
        .sheet(item: $review) { snapshot in
            BuildReview(items: snapshot.items) { approved in
                review = nil
                move(approved)
            }
        }
        .sheet(isPresented: $showScope) {
            BuildScope(folders: folders) { updated in
                guard updated != folders else { return }
                folders = updated
                UserDefaults.standard.set(updated, forKey: "aiBuildFolders")
                query = ""
                age = 0
                scope = .all
                kind = nil
                report = nil
                scan(full: fullResults)
            }
        }
    }

    private var subtitle: String {
        if task != nil {
            return scanningFull ? L10n.tr("全量扫描中", "Full scan in progress") : L10n.tr("快速扫描中", "Quick scan in progress")
        }
        guard let report else { return L10n.tr("按项目查看 AI 缓存和构建产物", "Explore caches and builds by project") }
        let mode = fullResults ? L10n.tr("全量扫描", "Full scan") : L10n.tr("快速扫描", "Quick scan")
        let projects = Set(report.entries.compactMap { $0.candidate.projectRoot?.path }).count
        let tools = Set(report.entries.compactMap { entry -> String? in
            let c = entry.candidate
            return c.kind == .cache && c.projectRoot == nil ? c.project : nil
        }).count
        let stats = L10n.format("\(projects) 个项目 · \(tools) 个全局工具 · \(report.directoryCount) 个目录",
                            "\(projects) projects · \(tools) global tools · \(report.directoryCount) folders")
        return mode + " · " + stats
    }

    private var header: some View {
        ToolHeadingLayout {
            ToolHeader(item: .aiBuilds, subtitle: subtitle)
            Button { showScope = true } label: {
                ManagerSymbol("folder.badge.gearshape")
            }
            .buttonStyle(ToolIconStyle()).disabled(busy)
            .accessibilityLabel(L10n.tr("扫描范围", "Scan locations"))
            .help(L10n.tr("查看扫描范围或添加项目目录", "View scan locations or add projects"))
            if task != nil {
                Button(L10n.tr("停止扫描", "Stop scan")) {
                    stop()
                    if report != nil { message = L10n.tr("已停止扫描，仍显示上次结果。", "Scan stopped. Showing previous results.") }
                }.buttonStyle(ToolActionStyle(.secondary)).fixedSize()
            } else {
                Button(L10n.tr("快速扫描", "Quick scan")) { scan(full: false) }
                    .buttonStyle(ToolActionStyle(.secondary)).fixedSize().disabled(busy)
            }
            if task == nil || !scanningFull {
                Button {
                    // Let the user switch straight from the initial quick scan.
                    if task != nil { stop() }
                    scan(full: true)
                } label: {
                    Label(L10n.tr("全量扫描", "Full scan"), managerSymbol: "viewfinder")
                }
                .buttonStyle(ToolActionStyle(.primary)).fixedSize()
                .disabled(moving || upgrades.busy)
                .help(L10n.tr("递归检查项目和常用开发目录，查找更多 AI 缓存。", "Search project and development folders recursively for AI caches."))
            }
        }
    }

    private var progressView: some View {
        let note = !moving && scanningFull
            ? L10n.tr("仅统计文件占用，跳过会话、模型和排除目录。", "Measuring sizes only. Sessions, models and excluded folders are skipped.")
            : nil
        return CatalogActivity(status, detail: note, progress: progress)
            .taskStage(progress != nil)
    }

    private func results(_ groups: [BuildGroup]) -> some View {
        List {
            ForEach(groups) { group in
                BuildGroupHeader(group: group, expanded: expanded.contains(group.id), selected: $selected) {
                    if !expanded.insert(group.id).inserted { expanded.remove(group.id) }
                }
                .listRowInsets(EdgeInsets(top: 3, leading: 6, bottom: 3, trailing: 6))
                if expanded.contains(group.id) {
                    ForEach(group.entries) { entry in
                        BuildRow(entry: entry, checked: selected.contains(entry.id)) {
                            if !selected.insert(entry.id).inserted { selected.remove(entry.id) }
                        }
                        .listRowInsets(EdgeInsets(top: 1, leading: 22, bottom: 1, trailing: 6))
                    }
                }
            }
        }
        .listStyle(.inset).scrollContentBackground(.hidden)
    }

    private func summary(_ value: BuildKind?, _ title: String, _ icon: String, _ color: Color, _ total: Double) -> some View {
        let items = value.map { type in entries.filter { $0.candidate.kind == type } } ?? entries
        let measured = value == nil ? items.filter(\.canMove) : items
        let fraction = measured.reduce(0.0) { $0 + Double($1.bytes) } / max(total, 1)
        let ratio = fraction.formatted(.percent.precision(.fractionLength(1)))
        let tip = value == nil
            ? L10n.format("共 \(items.count) 项，可清理 \(measured.total)（\(ratio)）", "\(items.count) total · \(measured.total) removable (\(ratio))")
            : L10n.format("\(items.count) 项，占已统计空间的 \(ratio)，含保留项", "\(items.count) items · \(ratio) of measured storage, including protected items")
        return DeveloperMetric(title: title, icon: icon, tint: color, value: items.total,
                               share: fraction, selected: kind == value, hint: tip) {
            if value != .cache { scope = .all }
            kind = kind == value ? nil : value
        }
    }

    private func filters(_ old: [BuildEntry], groups: [BuildGroup]) -> some View {
        let open = !groups.isEmpty && groups.allSatisfy { expanded.contains($0.id) }
        let toggle = open ? L10n.tr("全部折叠", "Collapse all") : L10n.tr("全部展开", "Expand all")
        return ToolHeadingLayout(spacing: 8, minimumTitleWidth: 228) {
            HStack(spacing: 6) {
                Button {
                    let keys = groups.map(\.id)
                    if open { expanded.subtract(keys) } else { expanded.formUnion(keys) }
                } label: {
                    ManagerSymbol(open ? "chevron.up.chevron.down" : "chevron.down")
                }
                .buttonStyle(ToolIconStyle(compact: true)).disabled(groups.isEmpty)
                .accessibilityLabel(toggle).help(toggle)
                ToolSearchField(L10n.tr("搜索项目、版本或路径", "Project, version or path"), text: $query)
                    .frame(minWidth: 178)
            }
            Menu {
                Picker(L10n.tr("来源", "Location"), selection: $scope) {
                    Text(L10n.tr("全部来源", "All locations")).tag(Scope.all)
                    Text(L10n.tr("项目目录", "Projects")).tag(Scope.projects)
                    Text(L10n.tr("全局 AI 缓存", "Global AI caches")).tag(Scope.global)
                }
                Divider()
                Picker(L10n.tr("排序", "Sort by"), selection: $order) {
                    Text(L10n.tr("总占用", "Total size")).tag(SortOrder.size)
                    Text(L10n.tr("可清理空间", "Removable space")).tag(SortOrder.removable)
                    Text(L10n.tr("名称", "Name")).tag(SortOrder.title)
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "line.3.horizontal.decrease.circle")
                    if scope != .all {
                        Text(scope == .projects ? L10n.tr("项目", "Projects") : L10n.tr("全局", "Global"))
                    }
                }.foregroundStyle(scope == .all && order == .size ? Color.secondary : Color.managerAccent)
                    .frame(minWidth: 24, minHeight: 25).contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel(L10n.tr("来源与排序", "Location and sort"))
            .help(L10n.tr("按项目或全局缓存筛选，按占用、可清理空间或名称排序", "Filter by location and sort by size, removable space or name"))
            Picker(L10n.tr("最后修改", "Last modified"), selection: $age) {
                Text(L10n.tr("全部时间", "Any time")).tag(0)
                ForEach([7, 30, 90], id: \.self) { days in
                    Text(L10n.format("\(days) 天前", "Older than \(days) days")).tag(days)
                }
            }.labelsHidden().frame(minWidth: 108, maxWidth: 250)
            if (kind == nil || kind == .package) && !old.isEmpty {
                Button { review = Review(items: old) } label: {
                    ViewThatFits(in: .horizontal) {
                        Label(L10n.tr("清理旧版", "Old releases") + " (\(old.count))…", managerSymbol: "clock.arrow.circlepath")
                        Label("\(old.count)", managerSymbol: "clock.arrow.circlepath")
                    }
                }
                .buttonStyle(ToolActionStyle(.secondary, compact: true))
                .accessibilityLabel(L10n.tr("清理旧版", "Old releases") + " (\(old.count))")
                .help(L10n.tr("仅复核当前筛选中的旧版本，保留每组最新版本。",
                              "Review filtered previous versions. Keep the newest in each group."))
            }
        }.padding(.horizontal, 12).padding(.vertical, 9).disabled(busy)
            .background(Color.managerAccent.opacity(0.025))
    }

    private var empty: some View {
        ContentUnavailableView {
            Label(report != nil ? L10n.tr("没有匹配的项目", "No matching items") : L10n.tr("扫描已停止", "Scan stopped"),
                  managerSymbol: "folder.badge.questionmark")
        } actions: {
            if !query.isEmpty || age != 0 || kind != nil || scope != .all {
                Button(L10n.tr("清除筛选", "Clear filters")) { query = ""; age = 0; kind = nil; scope = .all }
                    .buttonStyle(ToolActionStyle(.secondary, compact: true))
            } else {
                Button(L10n.tr("添加项目目录", "Add project folder")) { showScope = true }
                    .buttonStyle(ToolActionStyle(.secondary, compact: true))
            }
        }
    }

    private func footer(_ available: [BuildEntry], _ chosen: [BuildEntry]) -> some View {
        let all = !available.isEmpty && available.count == chosen.count
        return ToolHeadingLayout(spacing: 8, minimumTitleWidth: 172) {
            if chosen.isEmpty {
                Text(L10n.tr("可清理 ", "Removable ") + available.total)
                    .foregroundStyle(Color.managerAccent).fontWeight(.semibold).monospacedDigit()
            } else {
                Text(L10n.format("已选 \(chosen.count) 项", "\(chosen.count) selected") + " · " + chosen.total)
                    .fontWeight(.medium).monospacedDigit()
            }
            Button(all ? L10n.tr("取消全选", "Deselect all") : L10n.tr("全选可清理项", "Select eligible")) {
                selected = all ? [] : Set(available.map(\.id))
            }.buttonStyle(ToolActionStyle(.secondary, compact: true)).disabled(available.isEmpty)
            Button(L10n.tr("移到废纸篓…", "Move to Trash…")) { review = Review(items: chosen) }
                .buttonStyle(ToolActionStyle(.destructive, compact: true)).disabled(chosen.isEmpty).fixedSize()
        }
        .disabled(busy).font(.callout).padding(12)
    }

    private func scan(full: Bool, keepingMessage: Bool = false) {
        guard !busy else { return }
        waitingForUpgrade = false
        let token = UUID()
        scanID = token
        scanningFull = full
        progress = nil
        selected.removeAll()
        if !keepingMessage { message = nil }
        status = L10n.tr("正在查找项目和缓存…", "Finding projects and caches…")
        let locations = roots
        task = Task {
            let result = await AIBuildInventory.scan(folders: locations, full: full) { count, total in
                Task { @MainActor in
                    guard scanID == token, task != nil else { return }
                    if total > 0 {
                        let fraction = Double(count) / Double(total)
                        guard fraction >= (progress ?? 0) else { return }
                        progress = fraction
                        status = L10n.tr("正在统计占用", "Measuring size") + " · \(count) / \(total)"
                    } else if progress == nil {
                        status = L10n.format("正在查找项目和缓存 · 已检查 \(count) 个目录", "Finding projects and caches · \(count) folders checked")
                    }
                }
            }
            guard !Task.isCancelled, scanID == token else { return }
            report = result
            fullResults = full
            let keys = Set(result.entries.map(BuildGroup.Key.init))
            expanded.formIntersection(keys)
            if keys.count == 1 { expanded = keys }
            task = nil
        }
    }

    private func stop() {
        waitingForUpgrade = false
        scanID = UUID()
        task?.cancel()
        task = nil
    }

    private func move(_ items: [BuildEntry]) {
        guard !busy, !items.isEmpty else { return }
        message = nil
        moving = true
        progress = nil
        status = L10n.tr("正在复核文件和版本…", "Rechecking files and versions…")
        Task {
            message = await AIBuildInventory.moveToTrash(items, folders: roots, full: fullResults, engine: state.cleaningEngine) { count in
                Task { @MainActor in
                    // This callback reports the one-based item starting
                    // verification. The last item can still be in use or fail.
                    let fraction = Double(max(0, count - 1)) / Double(items.count)
                    guard moving, fraction >= (progress ?? 0) else { return }
                    progress = fraction > 0 ? fraction : nil
                    status = L10n.tr("复核并移到废纸篓", "Checking and moving to Trash") + " · \(count) / \(items.count)"
                }
            }
            moving = false
            state.localTrashRevision &+= 1
            report = nil
            scan(full: fullResults, keepingMessage: true)
        }
    }
}

private struct BuildGroupHeader: View {
    let group: BuildGroup
    let expanded: Bool
    @Binding var selected: Set<String>
    let toggle: () -> Void

    private var selectedCount: Int { selected.intersection(group.eligible).count }
    private var allSelected: Bool { !group.eligible.isEmpty && selectedCount == group.eligible.count }

    var body: some View {
        HStack(spacing: 8) {
            Button {
                if allSelected { selected.subtract(group.eligible) }
                else { selected.formUnion(group.eligible) }
            } label: {
                ManagerSymbol(group.eligible.isEmpty ? "lock" : allSelected ? "checkmark.square.fill" :
                        (selectedCount > 0 ? "minus.square.fill" : "square"))
                    .font(.system(size: 15))
                    .foregroundStyle(selectedCount > 0 ? Color.accentColor : .secondary)
            }
            .buttonStyle(ToolIconStyle(compact: true))
            .disabled(group.eligible.isEmpty)
            .accessibilityLabel(group.title + " · " + L10n.tr("选择组内可清理项", "Select eligible items in group"))
            .accessibilityValue("\(selectedCount) / \(group.eligible.count)")
            .help(L10n.tr("仅选择这组中符合筛选条件的可清理项", "Select eligible matches in this group only"))
            Button(action: toggle) {
                HStack(spacing: 9) {
                    ManagerSymbol(expanded ? "chevron.down" : "chevron.forward")
                        .font(.caption.weight(.semibold)).foregroundStyle(.secondary).frame(width: 10)
                    let tint: Color = group.root == nil ? DeveloperPalette.aqua : .managerAccent
                    ManagerSymbol(group.root != nil ? "folder.fill" : "square.stack.3d.up.fill")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(tint)
                        .frame(width: 30, height: 30)
                        .background(tint.opacity(0.09), in: RoundedRectangle(cornerRadius: 8))
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 7) {
                            Text(group.title).font(.headline).truncationMode(.middle).layoutPriority(1)
                            Text("\(group.entries.count)").font(.caption.weight(.medium))
                                .padding(.horizontal, 5).padding(.vertical, 1)
                                .background(.primary.opacity(0.07), in: Capsule()).fixedSize()
                        }
                        Text(group.detail).font(.caption).foregroundStyle(.secondary)
                            .truncationMode(.middle)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    VStack(alignment: .trailing, spacing: 3) {
                        Text(group.entries.total).fontWeight(.semibold)
                        DeveloperUsageLine(amount: group.removable, total: group.bytes)
                            .help(L10n.tr("组内可清理空间占比", "Removable share of this group"))
                        Text(group.removable == 0 ? L10n.tr("已保留", "Kept")
                            : L10n.tr("可清理 ", "Removable ") + FileSizeFormatter.format(group.removable))
                            .font(.caption).foregroundStyle(.secondary)
                    }.monospacedDigit().fixedSize()
                }
                .lineLimit(1).padding(.vertical, 8).padding(.horizontal, 5).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .modifier(ToolFeedback(radius: 8))
            .help(group.root?.path ?? group.detail)
            .accessibilityValue(expanded ? L10n.tr("已展开", "Expanded") : L10n.tr("已折叠", "Collapsed"))
            finderButton
        }
        .padding(.horizontal, 4)
    }

    @ViewBuilder
    private var finderButton: some View {
        let title = L10n.tr("在访达中打开项目", "Open project in Finder")
        if let root = group.root {
            Button { openBuildFolder(root) } label: { ManagerSymbol("folder") }
                .buttonStyle(ToolIconStyle()).help(title + " · " + root.path)
                .accessibilityLabel(title + " · " + group.title)
        } else if group.entries.count == 1, let item = group.entries.first {
            Button(action: item.showInFinder) { ManagerSymbol("folder") }
                .buttonStyle(ToolIconStyle()).help(item.finderTitle + " · " + item.id)
                .accessibilityLabel(item.finderTitle + " · " + group.title)
        } else {
            // App caches can span several directories. Don't launch a separate
            // Finder window for every profile or reveal the user's entire home.
            let choose = L10n.tr("选择要在访达中显示的位置", "Choose a location in Finder")
            Menu {
                ForEach(group.entries) { item in
                    Button((item.id as NSString).abbreviatingWithTildeInPath, action: item.showInFinder)
                }
            } label: {
                Image(systemName: "folder.badge.gearshape").frame(width: 28, height: 28)
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .help(choose).accessibilityLabel(choose + " · " + group.title)
        }
    }
}

private extension BuildEntry {
    var finderTitle: String {
        file.isDirectory ? L10n.tr("在访达中打开", "Open in Finder") : L10n.tr("在访达中显示", "Reveal in Finder")
    }

    @MainActor func showInFinder() {
        if file.isDirectory { openBuildFolder(candidate.url) }
        else { NSWorkspace.shared.activateFileViewerSelecting([candidate.url]) }
    }
}

@MainActor
private func openBuildFolder(_ url: URL) {
    if !NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: url.path) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}

private struct BuildRow: View {
    let entry: BuildEntry
    let checked: Bool
    let toggle: () -> Void
    @State private var details = false
    private var candidate: AIBuildDiscovery.Candidate { entry.candidate }

    var body: some View {
        HStack(spacing: 10) {
            Button {
                if entry.canMove { toggle() } else { details.toggle() }
            } label: {
                HStack(spacing: 10) {
                    ManagerSymbol(entry.canMove ? (checked ? "checkmark.square.fill" : "square") : "lock")
                        .font(.system(size: 15)).frame(width: 17)
                        .foregroundStyle(checked ? Color.accentColor : .secondary)
                    ManagerSymbol(candidate.kind.symbol).foregroundStyle(candidate.kind.tint)
                        .frame(width: 31, height: 31)
                        .background(candidate.kind.tint.opacity(0.11), in: RoundedRectangle(cornerRadius: 9))
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(candidate.url.lastPathComponent).fontWeight(.semibold).truncationMode(.middle)
                            if entry.oldPackage, let keep = candidate.latestVersion {
                                Text(L10n.format("保留 \(keep)", "Keep \(keep)"))
                                    .font(.caption.weight(.medium)).foregroundStyle(.indigo).fixedSize()
                            } else if candidate.kind != .package {
                                Text(candidate.source).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Text(entry.id).font(.caption).foregroundStyle(.secondary).truncationMode(.middle)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    VStack(alignment: .trailing, spacing: 4) {
                        Text(entry.sizeLabel).fontWeight(.semibold).monospacedDigit()
                        Text(entry.lock ?? entry.modified.displayString(date: .abbreviated, time: .omitted))
                            .font(.caption).foregroundStyle(.secondary)
                    }.fixedSize()
                }.lineLimit(1).padding(.vertical, 9).contentShape(Rectangle())
            }.buttonStyle(.plain).help(entry.lock ?? entry.id)
                .modifier(ToolFeedback(radius: 8, tint: .managerAccent))
                .accessibilityAddTraits(checked ? .isSelected : [])
            Button(action: reveal) { ManagerSymbol("folder") }
                .buttonStyle(ToolIconStyle()).help(entry.finderTitle)
                .accessibilityLabel(entry.finderTitle + " · " + candidate.url.lastPathComponent)
            Button { details.toggle() } label: { ManagerSymbol("info.circle") }
                .buttonStyle(ToolIconStyle()).help(L10n.tr("查看详情", "Details"))
                .accessibilityLabel(entry.name + " · " + L10n.tr("查看详情", "Details"))
                .popover(isPresented: $details, arrowEdge: .trailing) { detail }
        }
        .padding(.horizontal, 7)
        .background(checked ? Color.managerAccent.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: 10))
    }

    private var detail: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(entry.name, managerSymbol: candidate.kind.symbol).font(.headline)
            Text(candidate.project + " · " + candidate.source + " · " + entry.sizeLabel)
            Text(entry.modified.formatted()).foregroundStyle(.secondary)
            Text(entry.id).textSelection(.enabled)
            if let keep = candidate.latestURL {
                Divider()
                Label(L10n.tr("保留版本", "Kept version"), managerSymbol: "lock")
                Text(keep.path).textSelection(.enabled)
            }
            if let lock = entry.lock { Text(lock).foregroundStyle(.secondary) }
            Button(entry.finderTitle, action: reveal)
                .buttonStyle(ToolActionStyle(.secondary, compact: true))
        }.frame(width: 345, alignment: .leading).fixedSize(horizontal: false, vertical: true).padding(16)
    }

    private func reveal() {
        details = false
        entry.showInFinder()
    }
}

private struct BuildReview: View {
    let items: [BuildEntry]
    let confirm: ([BuildEntry]) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var removed: Set<String> = []

    var body: some View {
        let chosen = items.filter { !removed.contains($0.id) }
        VStack(alignment: .leading, spacing: 13) {
            Label(L10n.tr("确认清理", "Review cleanup"), managerSymbol: "trash").font(.title2.bold())
            Text(L10n.format("将移动 \(chosen.count) 项，共 \(chosen.total)。清空废纸篓后才会释放磁盘空间。",
                         "Move \(chosen.count) items (\(chosen.total)). Space is reclaimed after emptying the Trash."))
            Text(L10n.tr("请先停止构建、推出磁盘映像。正在使用或已变化的项目会跳过。缓存和编译产物下次可能需要重新生成。",
                         "Stop builds and eject disk images first. Changed or busy items are skipped. Caches and build outputs may need to be regenerated."))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(items) { item in
                        Button {
                            if !removed.insert(item.id).inserted { removed.remove(item.id) }
                        } label: {
                            HStack(alignment: .top, spacing: 9) {
                                ManagerSymbol(removed.contains(item.id) ? "square" : "checkmark.square.fill")
                                    .foregroundStyle(removed.contains(item.id) ? Color.secondary : Color.accentColor)
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(alignment: .top) {
                                        Text(item.name).fontWeight(.medium)
                                        Spacer(minLength: 4)
                                        Text(item.sizeLabel).monospacedDigit().fixedSize()
                                    }
                                    Text(item.id).foregroundStyle(.secondary).font(.caption)
                                    if let keep = item.candidate.latestURL {
                                        Text(L10n.tr("保留 ", "Keep ") + keep.lastPathComponent)
                                            .font(.caption.weight(.medium)).foregroundStyle(.indigo)
                                    }
                                }
                            }
                            .fixedSize(horizontal: false, vertical: true).padding(.vertical, 10)
                            .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                            .modifier(ToolFeedback(radius: 8, tint: .managerAccent))
                            .accessibilityAddTraits(removed.contains(item.id) ? [] : .isSelected)
                        Divider()
                    }
                }.padding(.horizontal, 12)
            }.frame(height: 235).toolSurface()
            HStack {
                Spacer()
                Button(L10n.tr("取消", "Cancel")) { dismiss() }
                    .keyboardShortcut(.cancelAction).buttonStyle(ToolActionStyle(.secondary))
                Button(L10n.tr("移到废纸篓", "Move to Trash")) { confirm(chosen) }
                    .buttonStyle(ToolActionStyle(.destructive)).disabled(chosen.isEmpty)
            }
        }.frame(width: 494).padding(21)
    }
}

private struct BuildScope: View {
    @State var folders: [String]
    let apply: ([String]) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(L10n.tr("扫描范围", "Scan locations"), managerSymbol: "folder.badge.gearshape").font(.title2.bold())
            Text(L10n.tr("快速扫描检查默认项目、Codex 工作区、临时构建、Xcode 中间文件和常见 AI 应用缓存。",
                         "Quick scan checks default project folders, Codex workspaces, temporary builds, Xcode intermediates and common AI app caches."))
                .fixedSize(horizontal: false, vertical: true)
            Text("~/Documents/project · ~/Documents/Codex · ~/.codex/worktrees")
                .font(.caption.monospaced()).foregroundStyle(.secondary)
            Text(L10n.tr("全量扫描还会深入检查 ~/Projects、~/Developer、~/Code 等常用开发目录和更多 AI 工具工作区、命令行缓存。可在下方添加其他位置。",
                         "Full scan also searches nested projects under ~/Projects, ~/Developer, ~/Code and other common development folders, additional AI workspaces and CLI caches. Add other locations below."))
                .fixedSize(horizontal: false, vertical: true)
            Text(L10n.tr("按已知目录规则识别缓存，跳过会话、模型和排除目录。全局缓存按工具分组。构建产物按项目列出，无法判断是否由 AI 编译。",
                         "Uses known cache locations and skips sessions, models and excluded folders. Global caches are grouped by tool. Project build outputs cannot be attributed to AI."))
                .font(.callout).foregroundStyle(.secondary)
            HStack {
                Text(L10n.tr("其他项目目录", "Additional project folders")).fontWeight(.semibold)
                Spacer()
                Button(L10n.tr("添加目录", "Add folder"), action: add)
                    .buttonStyle(ToolActionStyle(.secondary, compact: true))
            }
            List(folders, id: \.self) { path in
                HStack {
                    Text(path).lineLimit(1).truncationMode(.middle).help(path)
                    Spacer()
                    Button { folders.removeAll { $0 == path } } label: { ManagerSymbol("minus.circle") }
                        .buttonStyle(ToolIconStyle(compact: true)).help(L10n.tr("从扫描范围移除", "Remove from scope"))
                        .accessibilityLabel(L10n.tr("从扫描范围移除", "Remove from scope") + " · " + path)
                }
            }.listStyle(.inset).scrollContentBackground(.hidden)
                .overlay { if folders.isEmpty { Text(L10n.tr("仅使用默认范围", "Using default locations")).foregroundStyle(.secondary) } }
                .frame(height: 115).toolSurface()
            if let error { Text(error).foregroundStyle(.orange).font(.callout) }
            HStack {
                Spacer()
                Button(L10n.tr("取消", "Cancel")) { dismiss() }
                    .keyboardShortcut(.cancelAction).buttonStyle(ToolActionStyle(.secondary))
                Button(L10n.tr("完成", "Done")) { apply(folders); dismiss() }
                    .buttonStyle(ToolActionStyle(.primary))
            }
        }.frame(width: 475).padding(22)
    }

    private func add() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        error = nil
        for input in panel.urls {
            let url = input.resolvingSymlinksInPath()
            guard let values = try? url.resourceValues(forKeys: [.volumeIsLocalKey, .isDirectoryKey]),
                  values.volumeIsLocal == true, values.isDirectory == true,
                  AIBuildDiscovery.acceptsRoot(url), url.pathComponents.count >= 3,
                  !url.pathComponents.contains(".Trash"), DeveloperCleanup.Location(url) != nil,
                  (try? SafetyGuard().validatePath(url)) != nil else {
                error = L10n.tr("请选择自己拥有、未被排除的本地项目目录。", "Select a local project folder you own, outside exclusions.")
                continue
            }
            if !folders.contains(url.path) { folders.append(url.path) }
        }
    }
}
