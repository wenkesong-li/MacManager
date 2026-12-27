import SwiftUI
import AppKit
import MacCleanKit

struct UpdaterView: View {
    private typealias Row = AppUpdateChecker.AppUpdate
    private typealias Status = AppUpdateChecker.Status
    @State private var updates: [Row] = []
    @State private var additionalApps = UserDefaults.standard.stringArray(forKey: "extraUpdateApplications")?.map { URL(filePath: $0) } ?? []
    @State private var search = ""
    @State private var filter: Status?
    @State private var loading = true
    @State private var check: Task<Void, Never>?
    @State private var expanded: UUID?
    @State private var editing: Row?
    @State private var error = ""
    @State private var copied: UUID?
    @State private var upgrades = ManagedUpgradeCenter.shared
    @State private var selfUpdater = SelfUpdateController.shared
    @State private var plans: [UUID: HomebrewUpgrade] = [:]

    private let discovery = AppDiscovery()
    private let checker = AppUpdateChecker()

    private var visible: [Row] {
        let term = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return updates.filter { row in
            (filter == nil || row.status == filter) &&
            (term.isEmpty || [row.app.name, row.app.path.lastPathComponent, row.app.bundleIdentifier,
                              row.source.title].contains { $0.localizedCaseInsensitiveContains(term) })
        }
    }

    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 10) {
                ToolHeader(item: .updater, subtitle: subtitle)
                Button { addApps() } label: {
                    Label(L10n.tr("添加应用", "Add apps"), systemImage: "plus")
                }
                .buttonStyle(ToolActionStyle(.secondary)).disabled(check != nil || loading)
                if check != nil {
                    Button(L10n.tr("停止", "Stop")) { check?.cancel() }
                        .buttonStyle(ToolActionStyle(.secondary))
                } else {
                    Button { startCheck() } label: {
                        Label(L10n.tr("检查全部更新", "Check all updates"), systemImage: "arrow.triangle.2.circlepath")
                    }
                    .buttonStyle(ToolActionStyle(.primary)).disabled(loading)
                }
            }
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(L10n.tr("搜索应用、标识符或来源", "Search name, identifier or source"), text: $search)
                    .textFieldStyle(.plain)
                if !search.isEmpty {
                    Button { search = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).accessibilityLabel(L10n.tr("清空", "Clear"))
                }
                if check != nil { ProgressView().controlSize(.small) }
                Picker("", selection: $filter) {
                    Text(L10n.tr("全部", "All") + " \(updates.count)").tag(nil as Status?)
                    ForEach(Status.allCases, id: \.self) { status in
                        let count = updates.filter { $0.status == status }.count
                        if count > 0 { Text(status.title + " \(count)").tag(Optional(status)) }
                    }
                }.labelsHidden().pickerStyle(.menu).frame(width: 160)
            }
            .padding(12).toolSurface()
            ManagedUpgradeStatus()
            List(visible) { row in
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 14) {
                        Button {
                            expanded = expanded == row.id ? nil : row.id
                        } label: {
                            summary(row)
                        }.buttonStyle(.plain)
                        if row.app.bundleIdentifier == MCConstants.bundleIdentifier,
                           row.app.path.resolvingSymlinksInPath() == Bundle.main.bundleURL.resolvingSymlinksInPath(),
                           selfUpdater.usesInAppUpdates {
                            Button(L10n.tr("检查更新", "Check for Updates", "Проверить обновления")) {
                                selfUpdater.checkForUpdates()
                            }
                            .buttonStyle(ToolActionStyle(row.hasUpdate ? .primary : .secondary, compact: true))
                            .disabled(check != nil || !selfUpdater.canCheckForUpdates || selfUpdater.isPreparingInstallation)
                            .fixedSize()
                        } else if row.hasUpdate, let item = plans[row.id] {
                            ManagedUpgradeButton(item: item, name: row.app.name, version: row.currentVersion, available: row.availableVersion)
                                .disabled(check != nil)
                        } else {
                            Button(copied == row.id ? L10n.tr("已复制", "Copied") : actionLabel(row)) {
                                perform(row)
                            }
                            .buttonStyle(ToolActionStyle(row.hasUpdate ? .primary : .secondary, compact: true))
                            .disabled(check != nil).fixedSize()
                        }
                    }
                    if expanded == row.id { details(row) }
                }
                .padding(.vertical, 6)
                .listRowInsets(EdgeInsets(top: 0, leading: 6, bottom: 0, trailing: 6))
            }
            .listStyle(.inset).scrollContentBackground(.hidden)
            .overlay {
                if loading { ProgressView() }
                else if visible.isEmpty {
                    ContentUnavailableView(L10n.tr("没有匹配的应用", "No matching applications"), systemImage: "app.dashed")
                }
            }
            .padding(6).toolSurface()
            Text(L10n.tr("检查会查询应用更新源、GitHub 和 Homebrew，仅向 Apple 发送商店应用标识符。可验证的 Homebrew 应用支持确认后升级，其余通过原渠道更新。",
                         "Checks use app feeds, GitHub and Homebrew. Only store IDs go to Apple. Verified Homebrew apps can be upgraded here. Others use the original channel."))
                .font(.callout).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
        }
        .padding(24)
        .disabled(upgrades.busy)
        .task { if loading { await reload() } }
        .onChange(of: upgrades.revision) {
            guard check == nil else { return }
            loading = true
            Task { await reload() }
        }
        .onDisappear { check?.cancel() }
        .respondsToModuleShortcuts(onScan: startCheck, canScan: !loading && check == nil && editing == nil && !upgrades.busy)
        .sheet(item: $editing) { row in
            UpdateRepositoryEditor(app: row.app) {
                if let index = updates.firstIndex(where: { $0.id == row.id }) {
                    plans.removeValue(forKey: row.id)
                    updates[index] = Row.initial(row.app)
                    filter = nil
                }
            }
        }
        .alert(L10n.tr("无法打开更新入口", "Unable to open update source"),
               isPresented: Binding(get: { !error.isEmpty }, set: { if !$0 { error = "" } })) {
            Button(L10n.tr("好", "OK"), role: .cancel) { error = "" }
        } message: { Text(error) }
    }

    private var subtitle: String {
        if loading { return L10n.tr("正在读取本机应用…", "Reading installed apps…") }
        if check != nil { return L10n.tr("正在核对已安装应用的版本…", "Comparing installed versions…") }
        if updates.contains(where: { $0.status == .pending }) {
            return L10n.tr("已发现 \(updates.count) 个应用，含系统和用户目录", "\(updates.count) apps in system and user folders")
        }
        let newer = updates.filter(\.hasUpdate).count
        let manual = updates.filter { $0.status == .manual }.count
        let failed = updates.filter { $0.status == .failed }.count
        return L10n.tr("可更新 \(newer) · 手动检查 \(manual) · 失败 \(failed)",
                       "\(newer) updates · \(manual) manual · \(failed) failed")
    }

    private func summary(_ row: Row) -> some View {
        HStack(spacing: 10) {
            Image(systemName: expanded == row.id ? "chevron.down" : "chevron.forward")
                .font(.caption.weight(.medium)).foregroundStyle(.secondary).frame(width: 12)
            Image(nsImage: NSWorkspace.shared.icon(forFile: row.app.path.path)).resizable().frame(width: 36, height: 36)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: row.app.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                HStack(spacing: 6) {
                    Text(verbatim: row.currentVersion)
                    if row.hasUpdate, let version = row.availableVersion {
                        Image(systemName: "arrow.right")
                        Text(verbatim: version).foregroundStyle(.primary).fontWeight(.medium)
                    }
                    if row.source != .custom || row.status != .pending {
                        Text("·")
                        Text(verbatim: row.source.title).truncationMode(.middle)
                    }
                }.font(.callout).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            Text(row.status.title).font(.callout.weight(.medium)).fixedSize()
                .foregroundStyle(row.hasUpdate ? Color.indigo : row.status == .failed ? .orange : .secondary)
        }
        .padding(.vertical, 4).contentShape(Rectangle())
        .help(row.app.path.path)
    }

    private func details(_ row: Row) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: row.app.path.path).textSelection(.enabled)
            if !row.app.bundleIdentifier.isEmpty { Text(verbatim: row.app.bundleIdentifier).textSelection(.enabled) }
            if row.status == .failed {
                Text(L10n.tr("更新源暂时不可用，请重试或在应用内检查。", "Source unavailable. Retry or check in the app."))
            } else if row.status == .manual {
                Text(L10n.tr("缺少可核实的版本信息，请通过原安装渠道核对。", "No comparable version found. Check the original distributor."))
            }
            if case .homebrew(let token) = row.source {
                Text(verbatim: plans[row.id]?.command ?? "brew upgrade --cask " + token)
                    .font(.body.monospaced()).textSelection(.enabled)
                if row.hasUpdate && plans[row.id] == nil {
                    Text(L10n.tr("未核实安装收据或链接，保留手动升级。", "Receipt or link not verified. Update manually."))
                }
            }
            HStack {
                Button(L10n.tr("在访达中显示", "Reveal in Finder")) {
                    NSWorkspace.shared.activateFileViewerSelecting([row.app.path])
                }
                if additionalApps.contains(where: { $0.path == row.app.path.path }) {
                    Button(L10n.tr("移出列表", "Remove from list")) {
                        additionalApps.removeAll { $0.path == row.app.path.path }
                        saveExtraApps()
                    }.disabled(check != nil)
                }
                if row.canConfigure {
                    Button(L10n.tr("设置 GitHub 来源", "Set GitHub source")) { editing = row }.disabled(check != nil)
                }
            }.buttonStyle(ToolActionStyle(.secondary, compact: true))
        }
        .font(.callout).foregroundStyle(.secondary).padding(.leading, 22)
    }

    private func actionLabel(_ row: Row) -> String {
        if row.revealOnly { return L10n.tr("在访达中显示", "Show in Finder") }
        switch row.source {
        case .system: return L10n.tr("系统更新", "System Update")
        case .store: return "App Store"
        case .homebrew: return L10n.tr("复制升级命令", "Copy command")
        case .catalog where row.downloadURL != nil: return L10n.tr("访问官网", "Website")
        case .gitHub where row.downloadURL != nil: return L10n.tr("发布页面", "Releases")
        case .sparkle where row.hasUpdate && row.downloadURL != nil: return L10n.tr("下载更新", "Download")
        default: return L10n.tr("打开应用", "Open app")
        }
    }

    private func perform(_ row: Row) {
        Task {
            if !(await UpdaterActions.perform(row)) { error = row.app.name }
            else if case .homebrew = row.source {
                copied = row.id
                try? await Task.sleep(for: .seconds(2))
                if copied == row.id { copied = nil }
            }
        }
    }

    private func addApps() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK else { return }
        let paths = Set(updates.map { $0.app.path.path })
        let added = panel.urls.map { $0.resolvingSymlinksInPath() }.filter { !paths.contains($0.path) }
        guard !added.isEmpty else {
            search = panel.urls.first?.lastPathComponent ?? ""
            filter = nil
            return
        }
        additionalApps.append(contentsOf: added)
        saveExtraApps()
    }

    private func saveExtraApps() {
        UserDefaults.standard.set(additionalApps.map(\.path), forKey: "extraUpdateApplications")
        search = ""
        loading = true
        Task { await reload() }
    }

    private func reload() async {
        let apps = await discovery.updateInventory(extra: additionalApps)
        plans = [:]
        updates = apps.map(Row.initial)
        filter = nil
        expanded = nil
        loading = false
    }

    private func startCheck() {
        guard check == nil, !loading, !upgrades.busy else { return }
        check = Task {
            defer { check = nil }
            let apps = await discovery.updateInventory(extra: additionalApps)
            guard !Task.isCancelled else { return }
            let result = await checker.checkForUpdates(apps: apps)
            guard !Task.isCancelled else { return }
            plans = await Task.detached(priority: .utility) {
                var verified: [UUID: HomebrewUpgrade] = [:]
                for row in result where row.hasUpdate {
                    if case .homebrew(let token) = row.source {
                        verified[row.id] = HomebrewUpgrade.cask(token, app: row.app)
                    }
                }
                return verified
            }.value
            guard !Task.isCancelled else { return }
            updates = result
            filter = nil
            expanded = nil
        }
    }
}

private struct UpdateRepositoryEditor: View {
    @Environment(\.dismiss) private var dismiss
    let app: AppInfo
    let onSave: () -> Void
    @State private var repository = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text(app.name).font(.title2.bold())
            Text(L10n.tr("填写应用官方的公开 GitHub 仓库。下次检查时优先对比最新正式发布版本，清空后恢复自动识别。",
                         "Enter the app’s official public GitHub repository. The next check will use its latest release. Clear to restore automatic detection."))
            TextField("owner/repository", text: $repository)
            HStack {
                Spacer()
                Button(L10n.tr("取消", "Cancel")) { dismiss() }
                    .buttonStyle(ToolActionStyle(.secondary)).keyboardShortcut(.cancelAction)
                Button(L10n.tr("保存", "Save")) {
                    let key = UpdaterActions.repositoryKey(app)
                    if let name = UpdaterActions.repositoryName(repository) {
                        UserDefaults.standard.set(name, forKey: key)
                    } else {
                        UserDefaults.standard.removeObject(forKey: key)
                    }
                    onSave()
                    dismiss()
                }
                .buttonStyle(ToolActionStyle(.primary)).keyboardShortcut(.defaultAction)
                .disabled(!repository.isEmpty && UpdaterActions.repositoryName(repository) == nil)
            }
        }
        .frame(width: 420).padding(22)
        .onAppear { repository = UpdaterActions.repository(for: app) ?? "" }
    }
}
