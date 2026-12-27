import SwiftUI
import AppKit
import MacCleanKit

private typealias BuildEntry = AIBuildInventory.Entry
private typealias BuildKind = AIBuildDiscovery.Kind

private extension BuildKind {
    var title: String {
        switch self {
        case .package: L10n.tr("版本包", "Releases")
        case .build: L10n.tr("构建产物", "Build outputs")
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
        case .package: .indigo
        case .build: .orange
        case .cache: .teal
        }
    }
}

private extension Array where Element == BuildEntry {
    var total: String { FileSizeFormatter.format(reduce(0) { $0 + $1.bytes }) }
}

struct AIBuildsView: View {
    @Environment(AppState.self) private var state
    @State private var entries: [BuildEntry] = []
    @State private var selected: Set<String> = []
    @State private var folders = UserDefaults.standard.stringArray(forKey: "aiBuildFolders") ?? []
    @State private var kind: BuildKind?
    @State private var query = ""
    @State private var age = 0
    @State private var showScope = false
    @State private var scanned = false
    @State private var task: Task<Void, Never>?
    @State private var scanID = UUID()
    @State private var status = ""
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
    private var matches: [BuildEntry] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let cutoff = Date().addingTimeInterval(-Double(age) * 86400)
        return entries.filter { item in
            let c = item.candidate
            return (kind == nil || kind == c.kind) && (age == 0 || item.modified < cutoff)
                && (term.isEmpty || [item.name, c.source, c.project, c.url.path, c.version ?? ""]
                    .contains { $0.localizedCaseInsensitiveContains(term) })
        }
    }

    var body: some View {
        let rows = matches
        let available = rows.filter(\.canMove)
        let chosen = available.filter { selected.contains($0.id) }
        let old = available.filter(\.oldPackage)
        VStack(spacing: 13) {
            header
            DeveloperNavigation(page: .aiBuilds)
            HStack(spacing: 9) {
                summary(nil, L10n.tr("可清理", "Removable"), "internaldrive", .blue)
                ForEach(BuildKind.allCases, id: \.self) { type in
                    summary(type, type.title, type.symbol, type.tint)
                }
            }
            .disabled(busy)
            if let message {
                HStack {
                    Text(message).font(.callout).lineLimit(4).textSelection(.enabled)
                    Spacer()
                    Button { self.message = nil } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).accessibilityLabel(L10n.tr("关闭提示", "Dismiss"))
                }.padding(10).toolSurface()
            }
            VStack(spacing: 0) {
                filters(old)
                Divider()
                if moving || task != nil {
                    VStack(spacing: 10) {
                        ProgressView().controlSize(.regular)
                        Text(status).foregroundStyle(.secondary)
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if rows.isEmpty {
                    empty
                } else {
                    List(rows) { entry in
                        BuildRow(entry: entry, checked: selected.contains(entry.id)) {
                            if !selected.insert(entry.id).inserted { selected.remove(entry.id) }
                        }
                        .listRowInsets(EdgeInsets(top: 1, leading: 6, bottom: 1, trailing: 6))
                    }
                    .listStyle(.inset).scrollContentBackground(.hidden)
                }
                Divider()
                footer(available, chosen)
            }
            .toolSurface()
        }
        .padding(.horizontal, 22).padding(.vertical, 17)
        .onAppear { if !scanned { scan() } }
        .onDisappear { stop() }
        .onChange(of: query) { selected.removeAll() }
        .onChange(of: kind) { selected.removeAll() }
        .onChange(of: age) { selected.removeAll() }
        .respondsToModuleShortcuts(onScan: scan, onClean: { review = Review(items: chosen) },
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
                kind = nil
                entries = []
                scanned = false
                scan()
            }
        }
    }

    private var header: some View {
        HStack {
            ToolHeader(item: .diskHogs, subtitle: L10n.tr("按项目查找旧版本、编译产物和 AI 工具缓存。",
                                                         "Find previous releases, build outputs and AI tool caches."))
            Button { showScope = true } label: {
                Label(L10n.tr("扫描范围", "Locations"), systemImage: "folder.badge.gearshape")
            }.buttonStyle(ToolActionStyle(.secondary)).disabled(busy)
            if task != nil {
                Button(L10n.tr("停止扫描", "Stop scan"), action: stop)
                    .buttonStyle(ToolActionStyle(.secondary))
            } else {
                Button(action: scan) {
                    Label(scanned ? L10n.tr("重新扫描", "Rescan") : L10n.tr("扫描", "Scan"),
                          systemImage: "arrow.clockwise")
                }.buttonStyle(ToolActionStyle(.primary)).disabled(busy)
            }
        }
    }

    private func summary(_ value: BuildKind?, _ title: String, _ icon: String, _ color: Color) -> some View {
        let items = entries.filter { $0.canMove && ($0.candidate.kind == value || value == nil) }
        let current = value == kind
        return Button {
            kind = current ? nil : value
        } label: {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 5) {
                    Image(systemName: icon).foregroundStyle(color)
                    Text(title).font(.system(size: 12, weight: .medium))
                    Spacer(minLength: 0)
                    if scanned { Text("\(items.count)").font(.caption).foregroundStyle(.secondary) }
                }
                Text(scanned ? items.total : "—")
                    .font(.system(size: 16, weight: .bold, design: .rounded)).monospacedDigit()
            }
            .lineLimit(1).minimumScaleFactor(0.75)
            .padding(.horizontal, 11)
            .frame(maxWidth: .infinity, minHeight: 68, alignment: .leading)
            .background(color.opacity(current ? 0.13 : 0.025), in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(color.opacity(current ? 0.65 : 0.13),
                                                                      lineWidth: current ? 1.5 : 1))
            .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(title)
            .accessibilityValue(scanned ? items.total : "—")
            .accessibilityAddTraits(current ? .isSelected : [])
            .help(L10n.tr("仅统计可选项目，列表同时显示保留项。", "Totals include eligible items. The list also shows protected items."))
    }

    private func filters(_ old: [BuildEntry]) -> some View {
        HStack(spacing: 9) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(L10n.tr("搜索项目、版本或路径", "Project, version or path"), text: $query)
                .textFieldStyle(.plain)
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain).accessibilityLabel(L10n.tr("清除搜索", "Clear search"))
            }
            Picker(L10n.tr("最后修改", "Last modified"), selection: $age) {
                Text(L10n.tr("全部时间", "Any time")).tag(0)
                ForEach([7, 30, 90], id: \.self) { days in
                    Text(L10n.tr("\(days) 天前", "Older than \(days) days")).tag(days)
                }
            }.labelsHidden().frame(width: 125)
            if kind == nil || kind == .package {
                Button { review = Review(items: old) } label: {
                    Label(L10n.tr("清理旧版", "Review old versions") + " (\(old.count))…",
                          systemImage: "clock.arrow.circlepath")
                }
                .buttonStyle(ToolActionStyle(.secondary, compact: true))
                .disabled(old.isEmpty)
                .help(L10n.tr("仅复核当前筛选中的旧版本，保留每组最新版本。",
                              "Review filtered previous versions. Keep the newest in each group."))
            }
        }.padding(12).disabled(busy)
    }

    private var empty: some View {
        ContentUnavailableView {
            Label(scanned ? L10n.tr("没有匹配的项目", "No matching items") : L10n.tr("扫描已停止", "Scan stopped"),
                  systemImage: "folder.badge.questionmark")
        } actions: {
            if !query.isEmpty || age != 0 || kind != nil {
                Button(L10n.tr("清除筛选", "Clear filters")) { query = ""; age = 0; kind = nil }
                    .buttonStyle(ToolActionStyle(.secondary, compact: true))
            } else {
                Button(L10n.tr("添加项目目录", "Add project folder")) { showScope = true }
                    .buttonStyle(ToolActionStyle(.secondary, compact: true))
            }
        }
    }

    private func footer(_ available: [BuildEntry], _ chosen: [BuildEntry]) -> some View {
        let all = !available.isEmpty && available.count == chosen.count
        return HStack(spacing: 9) {
            Button(all ? L10n.tr("取消全选", "Deselect all") : L10n.tr("全选可清理项", "Select eligible")) {
                selected = all ? [] : Set(available.map(\.id))
            }.buttonStyle(ToolActionStyle(.secondary, compact: true)).disabled(available.isEmpty)
            if chosen.isEmpty {
                Text(L10n.tr("保留最新版本，清理前复核占用。", "Latest versions kept. In-use files checked before removal."))
                    .foregroundStyle(.secondary)
            } else {
                Text(L10n.tr("已选 \(chosen.count) 项", "\(chosen.count) selected") + " · " + chosen.total)
                    .fontWeight(.medium).monospacedDigit()
            }
            Spacer(minLength: 0)
            Button(L10n.tr("移到废纸篓…", "Move to Trash…")) { review = Review(items: chosen) }
                .buttonStyle(ToolActionStyle(.destructive, compact: true)).disabled(chosen.isEmpty).fixedSize()
        }
        .disabled(busy).font(.callout).padding(12)
    }

    private func scan() {
        guard !busy else { return }
        let token = UUID()
        scanID = token
        selected.removeAll()
        status = L10n.tr("正在查找构建目录和版本包…", "Finding build folders and releases…")
        task = Task {
            let result = await AIBuildInventory.scan(folders: roots) { count, total in
                Task { @MainActor in
                    guard scanID == token, task != nil else { return }
                    status = L10n.tr("正在统计占用", "Measuring size") + " · \(count) / \(total)"
                }
            }
            guard !Task.isCancelled, scanID == token else { return }
            entries = result
            scanned = true
            task = nil
        }
    }

    private func stop() {
        scanID = UUID()
        task?.cancel()
        task = nil
    }

    private func move(_ items: [BuildEntry]) {
        guard !busy, !items.isEmpty else { return }
        message = nil
        moving = true
        status = L10n.tr("正在复核文件和版本…", "Rechecking files and versions…")
        Task {
            message = await AIBuildInventory.moveToTrash(items, folders: roots, engine: state.cleaningEngine) { count in
                Task { @MainActor in
                    guard moving else { return }
                    status = L10n.tr("复核并移到废纸篓", "Checking and moving to Trash") + " · \(count) / \(items.count)"
                }
            }
            moving = false
            state.localTrashRevision &+= 1
            entries = []
            scanned = false
            scan()
        }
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
                    Image(systemName: entry.canMove ? (checked ? "checkmark.square.fill" : "square") : "lock")
                        .font(.system(size: 15)).frame(width: 17)
                        .foregroundStyle(checked ? Color.accentColor : .secondary)
                    Image(systemName: candidate.kind.symbol).foregroundStyle(candidate.kind.tint)
                        .frame(width: 31, height: 31)
                        .background(candidate.kind.tint.opacity(0.11), in: RoundedRectangle(cornerRadius: 9))
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(entry.name).fontWeight(.semibold).truncationMode(.middle)
                            if entry.oldPackage, let keep = candidate.latestVersion {
                                Text(L10n.tr("保留 \(keep)", "Keep \(keep)"))
                                    .font(.caption.weight(.medium)).foregroundStyle(.indigo).fixedSize()
                            } else if candidate.kind != .package {
                                Text(candidate.source).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Text(entry.id).font(.caption).foregroundStyle(.secondary).truncationMode(.middle)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    VStack(alignment: .trailing, spacing: 4) {
                        Text(entry.sizeLabel).fontWeight(.semibold).monospacedDigit()
                        Text(entry.lock ?? entry.modified.formatted(date: .abbreviated, time: .omitted))
                            .font(.caption).foregroundStyle(.secondary)
                    }.fixedSize()
                }.lineLimit(1).padding(.vertical, 9).contentShape(Rectangle())
            }.buttonStyle(.plain).help(entry.lock ?? entry.id)
                .accessibilityAddTraits(checked ? .isSelected : [])
            Button(action: reveal) { Image(systemName: "folder") }
                .buttonStyle(ToolIconStyle()).help(L10n.tr("在访达中显示", "Reveal in Finder"))
                .accessibilityLabel(L10n.tr("在访达中显示", "Reveal in Finder"))
            Button { details.toggle() } label: { Image(systemName: "info.circle") }
                .buttonStyle(ToolIconStyle()).accessibilityLabel(L10n.tr("查看详情", "Details"))
                .popover(isPresented: $details, arrowEdge: .trailing) { detail }
        }
        .padding(.horizontal, 7)
        .background(checked ? Color.indigo.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: 10))
    }

    private var detail: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(entry.name, systemImage: candidate.kind.symbol).font(.headline)
            Text(candidate.project + " · " + candidate.source + " · " + entry.sizeLabel)
            Text(entry.modified.formatted()).foregroundStyle(.secondary)
            Text(entry.id).textSelection(.enabled)
            if let keep = candidate.latestURL {
                Divider()
                Label(L10n.tr("保留版本", "Kept version"), systemImage: "lock")
                Text(keep.path).textSelection(.enabled)
            }
            if let lock = entry.lock { Text(lock).foregroundStyle(.secondary) }
            Button(L10n.tr("在访达中显示", "Reveal in Finder"), action: reveal)
                .buttonStyle(ToolActionStyle(.secondary, compact: true))
        }.frame(width: 345, alignment: .leading).fixedSize(horizontal: false, vertical: true).padding(16)
    }

    private func reveal() {
        details = false
        NSWorkspace.shared.activateFileViewerSelecting([candidate.url])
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
            Label(L10n.tr("确认清理", "Review cleanup"), systemImage: "trash").font(.title2.bold())
            Text(L10n.tr("将移动 \(chosen.count) 项，共 \(chosen.total)。清空废纸篓后才会释放磁盘空间。",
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
                                Image(systemName: removed.contains(item.id) ? "square" : "checkmark.square.fill")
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
                        }.buttonStyle(.plain).accessibilityAddTraits(removed.contains(item.id) ? [] : .isSelected)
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
            Label(L10n.tr("扫描范围", "Scan locations"), systemImage: "folder.badge.gearshape").font(.title2.bold())
            Text(L10n.tr("默认扫描本机项目、Codex 工作目录、临时构建、Xcode 中间文件和 AI 工具缓存。按文件结构识别构建产物，无法判断由谁编译。",
                         "Scans local projects, Codex workspaces, temporary builds, Xcode intermediates and AI app caches. Build outputs are identified by structure, not by author."))
                .fixedSize(horizontal: false, vertical: true)
            Text("~/Documents/project · ~/Documents/Codex · ~/.codex/worktrees")
                .font(.caption.monospaced()).foregroundStyle(.secondary)
            Text(L10n.tr("每个项目目录最多向下查找 6 层。不会整体移除项目、会话或模型目录。",
                         "Searches up to six levels deep. Project, session and model folders are kept."))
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
                    Button { folders.removeAll { $0 == path } } label: { Image(systemName: "minus.circle") }
                        .buttonStyle(.plain).help(L10n.tr("从扫描范围移除", "Remove from scope"))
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
