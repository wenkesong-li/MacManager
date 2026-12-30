import SwiftUI
import AppKit
import MacCleanKit

struct SkillsView: View {
    private enum Scope: CaseIterable { case all, local, managed }
    @State private var items: [InstalledSkill] = []
    @State private var query = ""
    @State private var scope = Scope.all
    @State private var selection: String?
    @State private var loading = true
    @State private var scanID = UUID()
    @State private var displayedScan: UUID?
    @State private var scanError: String?
    @State private var batch = false
    @State private var community = false
    @State private var category = ""
    @State private var request: SkillInstallRequest?
    @State private var installedURL: URL?

    private var visible: [InstalledSkill] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return items.filter { skill in
            switch scope {
            case .local where skill.readOnly, .managed where !skill.readOnly: return false
            default: break
            }
            return term.isEmpty || [skill.name, skill.provider, skill.id, skill.manifest.summary,
                                    skill.chinese ?? "", skill.source.repository].contains { $0.localizedCaseInsensitiveContains(term) }
        }
    }

    var body: some View {
        let rows = visible
        let managed = items.filter(\.readOnly).count
        VStack(spacing: 13) {
            ToolHeadingLayout {
                ToolHeader(item: .skills, subtitle: community
                    ? L10n.tr("精选开源 Skill，安装前可预览文件", "Curated public skills with file previews")
                    : L10n.tr("管理本机 Skill 和更新来源", "Manage skills and update sources"))
                Button { reload() } label: {
                    if loading { TaskSpinner() }
                    else { ManagerSymbol("arrow.clockwise") }
                }.buttonStyle(ToolIconStyle()).disabled(loading)
                    .help(L10n.tr("重新扫描", "Rescan")).accessibilityLabel(L10n.tr("重新扫描", "Rescan"))
                Button { request = SkillInstallRequest() } label: {
                    Label(L10n.tr("GitHub 安装", "Install from GitHub"), managerSymbol: "plus")
                }.buttonStyle(ToolActionStyle(.secondary))
                Button { batch = true } label: {
                    Label(L10n.tr("检查全部更新", "Check all updates"), managerSymbol: "arrow.triangle.2.circlepath")
                }
                .buttonStyle(ToolActionStyle(.primary))
                .disabled(loading)
                .help(L10n.tr("检查全部 Skill，包括当前筛选以外的项目。", "Check all skills, including filtered items."))
            }
            FilterToolbar(searchWidth: 322) {
                ToolFilter(title: L10n.tr("Skill 来源", "Skill source"), selection: $community, options: [
                    .init(false, L10n.tr("本机", "Installed"), "desktopcomputer", count: items.count),
                    .init(true, L10n.tr("社区推荐", "Community"), "person.2")
                ])
                .onChange(of: community) { _, _ in query = "" }
                HStack(spacing: 10) {
                    ToolSearchField(L10n.tr("名称、描述或路径", "Name, description or path"), text: $query)
                    if community {
                        Picker(L10n.tr("全部分类", "Categories"), selection: $category) {
                            Text(L10n.tr("全部分类", "Categories") + " \(CommunitySkill.catalog.count)").tag("")
                            ForEach(["开发", "效率", "设计", "研究"], id: \.self) { key in
                                Text(CommunitySkill.catalog.first { $0.category == key }?.localizedCategory ?? key).tag(key)
                            }
                        }.labelsHidden().frame(minWidth: 98, maxWidth: 200)
                    } else {
                        Picker(L10n.tr("Skill 来源", "Skill source"), selection: $scope) {
                            Text(L10n.tr("全部", "All") + " \(items.count)").tag(Scope.all)
                            Text(L10n.tr("可管理", "Editable") + " \(items.count - managed)").tag(Scope.local)
                            Text(L10n.tr("只读", "Read only") + " \(managed)").tag(Scope.managed)
                        }.labelsHidden().frame(minWidth: 98, maxWidth: 200)
                    }
                }
            }
            Group {
                if loading && items.isEmpty {
                    CatalogActivity(L10n.tr("读取本机 Skill…", "Reading local skills…"))
                } else if community {
                    CommunitySkillsView(items: items, query: query, category: category) { item in
                        showInstalled(item.id)
                    } install: { entry in
                        request = SkillInstallRequest(entry: entry)
                    }
                } else if rows.isEmpty && !items.isEmpty {
                    CatalogNoMatches { scope = .all; query = "" }
                } else if rows.isEmpty {
                    ToolEmptyState(L10n.tr("没有找到 Skill", "No skills found"),
                        symbol: "doc.text.magnifyingglass",
                        description: Text(L10n.tr("检查 Agents、Codex、Claude 等用户目录中的 SKILL.md。", "Check your Agents, Codex and Claude skill directories.")))
                } else {
                    installedSkills(rows)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .taskStage(loading)
            .clipShape(RoundedRectangle(cornerRadius: 17)).toolSurface()
        }
        .padding(.horizontal, 22).padding(.vertical, 17)
        .task(id: scanID) {
            let requested = scanID
            guard requested != displayedScan else { return }
            loading = true
            do {
                let scanned = try await SkillLibrary.load()
                guard !Task.isCancelled, requested == scanID else { return }
                items = scanned
                displayedScan = requested
                loading = false
            } catch {
                guard !Task.isCancelled, requested == scanID else { return }
                scanError = error.localizedDescription
                loading = false
            }
        }
        .alert(L10n.tr("扫描未完成", "Scan incomplete"), isPresented: Binding(
            get: { scanError != nil }, set: { if !$0 { scanError = nil } }
        )) { Button(L10n.tr("重试", "Retry"), action: reload); Button(L10n.tr("取消", "Cancel"), role: .cancel) {} }
        message: { Text(scanError ?? "") }
        .onChange(of: rows.map(\.id)) { _, ids in
            if !ids.contains(selection ?? "") { selection = ids.first }
        }
        .sheet(isPresented: $batch, onDismiss: reload) { SkillBatchView() }
        .sheet(item: $request, onDismiss: {
            if let installedURL {
                showInstalled(installedURL.path)
                self.installedURL = nil
                reload()
            }
        }) { request in
            SkillInstallView(entry: request.entry) { installedURL = $0 }
        }
        .respondsToModuleShortcuts(onScan: reload, canScan: !loading && !batch && request == nil)
    }

    private func installedSkills(_ rows: [InstalledSkill]) -> some View {
        GeometryReader { geometry in
            let compact = geometry.size.width < 560
            // Keep a single detail editor alive while the list moves from
            // the side to a dropdown, including drafts and review sheets.
            let split = compact ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
            split {
                if compact {
                    HStack(spacing: 10) {
                        Picker(SidebarItem.skills.title, selection: $selection) {
                            ForEach(rows) { skill in
                                Text(verbatim: skill.name + " · " + skill.provider).tag(Optional(skill.id))
                            }
                        }
                        .pickerStyle(.menu).labelsHidden()
                        Text("\(rows.count)").monospacedDigit().foregroundStyle(Color.managerMuted)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 9)
                } else {
                    installedList(rows)
                        .frame(width: min(288, max(184, geometry.size.width * 0.32)))
                        .padding(6)
                }
                Divider()
                if let item = rows.first(where: { $0.id == selection }) ?? rows.first {
                    SkillDetail(skill: item, reload: reload).id(item.id + (displayedScan?.uuidString ?? ""))
                }
            }
        }
    }

    private func installedList(_ rows: [InstalledSkill]) -> some View {
        let preferChinese = [.zhHans, .zhHant].contains(AppLanguage.current.resolved)
        return ScrollViewReader { proxy in
            List(rows, selection: $selection) { skill in
                HStack(spacing: 8) {
                    ManagerSymbol(skill.readOnly ? "lock.fill" : "doc.text.fill")
                        .foregroundStyle(skill.readOnly ? Color.managerMuted : Color.managerAccent)
                        .frame(width: 17)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(skill.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                        Text(skill.provider).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 6)
                .contentShape(Rectangle())
                .help(preferChinese ? (skill.chinese ?? skill.id) : skill.id).tag(skill.id)
            }
            .listStyle(.inset).scrollContentBackground(.hidden)
            .onAppear { if let selection { proxy.scrollTo(selection) } }
        }
    }

    private func showInstalled(_ id: String) {
        query = ""
        scope = .all
        selection = id
        community = false
    }

    private func reload() {
        scanError = nil
        scanID = UUID()
    }
}

private struct SkillDetail: View {
    let skill: InstalledSkill
    let reload: () -> Void
    @State private var source: SkillSource
    @State private var review: SkillReview?
    @State private var preview = false
    @State private var showOriginal = false
    @State private var saved: SkillSource?
    @State private var checking = false
    @State private var message = ""
    @State private var failed = false
    @State private var backup: URL?
    @State private var installed: SkillManifest?
    private var current: SkillManifest { installed ?? skill.manifest }
    @State private var inspection: Task<Void, Never>?

    private var chineseTitle: String {
        let language = AppLanguage.current.resolved
        if language == .zhHans { return "中文说明" }
        if language == .zhHant { return "中文說明" }
        return Locale(identifier: language.localeIdentifier).localizedString(forLanguageCode: "zh") ?? "中文"
    }

    init(skill: InstalledSkill, reload: @escaping () -> Void) {
        self.skill = skill
        self.reload = reload
        _source = State(initialValue: skill.source)
    }

    var body: some View {
        DirectionalScrollView {
            VStack(alignment: .leading, spacing: 15) {
                HStack(alignment: .firstTextBaseline) {
                    Text(skill.name).font(.title2.bold()).textSelection(.enabled)
                    if !current.version.isEmpty {
                        Text(current.version).font(.callout).foregroundStyle(.secondary)
                    }
                }
                Text(skill.provider).fontWeight(.medium).foregroundStyle(.secondary)
                if let chinese = skill.chinese, chinese != current.summary {
                    let useChinese = [.zhHans, .zhHant].contains(AppLanguage.current.resolved) != showOriginal
                    Text(verbatim: useChinese ? chinese : current.summary)
                        .font(.body).lineSpacing(4).textSelection(.enabled)
                    Button(useChinese ? L10n.tr("查看原文", "Show original") : chineseTitle) {
                        showOriginal.toggle()
                    }.buttonStyle(.link)
                } else if !current.summary.isEmpty {
                    Text(verbatim: current.summary)
                        .font(.body).lineSpacing(4).textSelection(.enabled)
                }
                Text(verbatim: (skill.id as NSString).abbreviatingWithTildeInPath)
                    .font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
                ToolButtonFlow {
                    Button { preview = true } label: { Label("SKILL.md", managerSymbol: "doc.text") }
                    Button { reveal(skill.directory) } label: {
                        Label(L10n.tr("在访达中显示", "Reveal in Finder"), managerSymbol: "folder")
                    }
                }
                .buttonStyle(ToolActionStyle(.secondary, compact: true))
                Divider()
                if skill.isSubskill {
                    Label(L10n.tr("子技能随主 Skill 一起检查和更新。", "Checked and updated with its parent skill."), managerSymbol: "square.stack.3d.up")
                } else if skill.readOnly {
                    Label(L10n.tr("只读。内置 Skill 和插件请通过所属应用更新，链接或仓库请在原目录维护。",
                                  "Read only. Update built-ins and plugins through their host, and links or repositories at the source."),
                          managerSymbol: "lock.shield").foregroundStyle(.secondary)
                } else {
                    sourceEditor
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(22)
        }
        .frame(maxWidth: .infinity)
        .onDisappear { inspection?.cancel() }
        .sheet(isPresented: $preview) {
            SkillText(name: skill.name, text: current.text)
        }
        .sheet(item: $review) { change in
            SkillReviewSheet(review: change, applied: { url in
                installed = change.manifest
                backup = url
                failed = false
                message = L10n.tr("已更新并备份。重新打开使用此 Skill 的会话使更新生效。",
                                  "Updated and backed up. Reopen sessions using this skill.")
            })
        }
    }

    @ViewBuilder private var sourceEditor: some View {
        if let backup {
            Label(message, managerSymbol: "checkmark.circle.fill").foregroundStyle(.green)
            ToolButtonFlow {
                Button(L10n.tr("查看备份", "Show backup")) { reveal(backup) }
                Button(L10n.tr("刷新详情", "Refresh details"), action: reload)
            }.buttonStyle(ToolActionStyle(.secondary))
        } else {
            ToolHeadingLayout(spacing: 8, minimumTitleWidth: 138) {
                let configured = saved ?? (skill.recordedSource ? skill.source : nil)
                Text(configured == source ? L10n.tr("已保存的更新来源", "Saved source") :
                    (source == skill.source && !source.repository.isEmpty ? L10n.tr("建议来源 · 请先核实", "Suggested source · verify first") : L10n.tr("更新来源", "Update source")))
                    .font(.headline)
                Button(L10n.tr("保存来源", "Save source")) {
                    do {
                        let normalized = try updateSource()
                        try SkillUpdater.saveSource(normalized, for: skill.directory)
                        source = normalized
                        saved = normalized
                        failed = false
                        message = L10n.tr("已保存，将用于全量检查。", "Saved for future checks.")
                    } catch {
                        failed = true
                        message = error.localizedDescription
                    }
                }
                .buttonStyle(ToolActionStyle(.secondary, compact: true))
                .disabled(source.repository.isEmpty || configured == source || checking)
            }
            VStack(alignment: .leading, spacing: 8) {
                TextField(L10n.tr("GitHub 链接或所有者/仓库", "GitHub URL or owner/repository"), text: $source.repository)
                TextField(L10n.tr("仓库内目录，根目录留空", "Folder in repository, blank for root"), text: $source.path)
                if source.ref != nil {
                    TextField(L10n.tr("分支或标签", "Branch or tag"), text: Binding(
                        get: { source.ref ?? "" }, set: { source.ref = $0.isEmpty ? nil : $0 }))
                }
            }
            .textFieldStyle(.roundedBorder).disabled(checking)
            if source.repository.isEmpty {
                Text(L10n.tr("本机维护。没有已核实的上游，可粘贴原仓库链接或选择本地文件夹。", "Locally maintained. Paste a verified repository URL or choose a folder."))
                    .font(.callout).foregroundStyle(.secondary)
            } else {
                Text(L10n.tr("仅在检查时读取公开仓库，未指定分支时使用默认分支。确认后才会替换文件。", "Checks use the public repository's default branch unless specified. Review before replacing files."))
                    .font(.callout).foregroundStyle(.secondary)
            }
            ToolButtonFlow { checkButton; localButton }
            .disabled(checking)
            if checking {
                HStack {
                    TaskSpinner()
                    Text(L10n.tr("正在比较文件…", "Comparing files…"))
                    Button(L10n.tr("取消", "Cancel")) { inspection?.cancel() }
                        .buttonStyle(ToolActionStyle(.secondary, compact: true))
                }
            } else if !message.isEmpty {
                Label(message, managerSymbol: failed ? "exclamationmark.triangle" : "checkmark.circle")
                    .foregroundStyle(failed ? Color.orange : Color.primary).textSelection(.enabled)
            }
            if let last = SkillUpdater.lastBackup(for: skill.directory) {
                Button(L10n.tr("对照上次备份并恢复…", "Compare and restore last backup…")) {
                    check(local: last)
                }.buttonStyle(ToolActionStyle(.secondary)).disabled(checking)
            }
            if FileManager.default.fileExists(atPath: SkillUpdater.backups.path) {
                Button { NSWorkspace.shared.open(SkillUpdater.backups) } label: {
                    Label(L10n.tr("打开备份目录", "Open backups"), managerSymbol: "folder")
                }.buttonStyle(ToolActionStyle(.secondary, compact: true))
            }
        }
    }

    private var checkButton: some View {
        Button(L10n.tr("检查更新", "Check for updates")) { check() }
            .buttonStyle(ToolActionStyle(.primary)).disabled(source.repository.isEmpty)
    }

    private var localButton: some View {
        Button(L10n.tr("从文件夹更新…", "Update from folder…")) {
            let panel = NSOpenPanel()
            panel.canChooseDirectories = true
            panel.canChooseFiles = false
            panel.message = L10n.tr("选择包含同名 SKILL.md 的文件夹，也可以选择备份恢复。", "Choose a folder or backup with a matching SKILL.md name.")
            if panel.runModal() == .OK, let url = panel.url { check(local: url) }
        }.buttonStyle(ToolActionStyle(.secondary))
    }

    private func reveal(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    private func updateSource() throws -> SkillSource {
        if source.repository.contains("://") {
            let link = try SkillSource.parse(source.repository)
            if !link.path.isEmpty { return link }
            return try SkillSource.parse(source.repository, path: source.path)
        }
        return source
    }

    private func check(local: URL? = nil) {
        checking = true
        message = ""
        let target = skill
        inspection = Task {
            defer { checking = false; inspection = nil }
            do {
                let origin = try local == nil ? updateSource() : nil
                if let origin { source = origin }
                let update: SkillReview?
                if let local {
                    update = try await SkillUpdater.prepareLocal(target, local: local)
                } else {
                    update = try await SkillUpdater.prepareIfChanged(target, source: origin)
                }
                try Task.checkCancellation()
                failed = false
                if let update, !update.changes.isEmpty { review = update }
                else { message = L10n.tr("文件与来源一致。", "Files match the source.") }
            } catch {
                guard !Task.isCancelled else { return }
                failed = true
                message = error.localizedDescription
            }
        }
    }
}
