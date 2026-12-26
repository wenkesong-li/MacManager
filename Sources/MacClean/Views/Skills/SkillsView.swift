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
    @State private var batch = false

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
        VStack(spacing: 18) {
            HStack {
                ToolHeader(item: .skills, subtitle: L10n.tr("管理本机 Skill 和更新来源", "Manage skills and update sources"))
                Button { reload() } label: {
                    Label(L10n.tr("重新扫描", "Rescan"), systemImage: "arrow.clockwise")
                }.buttonStyle(ToolActionStyle(.secondary)).disabled(loading)
                Button { batch = true } label: {
                    Label(L10n.tr("检查全部更新", "Check all updates"), systemImage: "arrow.triangle.2.circlepath")
                }
                .buttonStyle(ToolActionStyle(.primary))
                .disabled(loading)
                .help(L10n.tr("检查全部 Skill，包括当前筛选以外的项目。", "Check all skills, including filtered items."))
            }
            HStack(spacing: 12) {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField(L10n.tr("名称、描述或路径", "Name, description or path"), text: $query)
                        .textFieldStyle(.plain)
                    if !query.isEmpty {
                        Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain).accessibilityLabel(L10n.tr("清空", "Clear"))
                    }
                }.padding(9).toolSurface()
                Picker("", selection: $scope) {
                    Text(L10n.tr("全部", "All") + " \(items.count)").tag(Scope.all)
                    Text(L10n.tr("可管理", "Editable") + " \(items.count - managed)").tag(Scope.local)
                    Text(L10n.tr("只读", "Read only") + " \(managed)").tag(Scope.managed)
                }.labelsHidden().pickerStyle(.segmented).fixedSize()
            }
            Group {
                if loading {
                    ProgressView(L10n.tr("读取本机 Skill…", "Reading local skills…"))
                } else if rows.isEmpty {
                    ContentUnavailableView(L10n.tr("没有找到 Skill", "No skills found"),
                        systemImage: "doc.text.magnifyingglass",
                        description: Text(items.isEmpty
                            ? L10n.tr("检查 Agents、Codex、Claude 等用户目录中的 SKILL.md。", "Check your Agents, Codex and Claude skill directories.")
                            : L10n.tr("请更改关键词或范围。", "Try changing the search or filter.")))
                } else {
                    GeometryReader { geometry in
                        HStack(spacing: 0) {
                            List(rows, selection: $selection) { skill in
                                HStack(spacing: 8) {
                                    Image(systemName: skill.readOnly ? "lock.fill" : "doc.text.fill")
                                        .foregroundStyle(skill.readOnly ? Color.secondary : Color.indigo)
                                        .frame(width: 17)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(skill.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                                        Text(skill.provider).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 6)
                                .contentShape(Rectangle())
                                .help(skill.chinese ?? skill.id).tag(skill.id)
                            }
                            .listStyle(.inset).scrollContentBackground(.hidden)
                            .frame(width: min(288, max(184, geometry.size.width * 0.32)))
                            .padding(6)
                            Divider()
                            if let item = rows.first(where: { $0.id == selection }) ?? rows.first {
                                SkillDetail(skill: item, reload: reload).id(item.id)
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 17)).toolSurface()
        }
        .padding(24)
        .onAppear { if items.isEmpty { reload() } }
        .onChange(of: rows.map(\.id)) { _, ids in
            if !ids.contains(selection ?? "") { selection = ids.first }
        }
        .sheet(isPresented: $batch, onDismiss: reload) { SkillBatchView() }
        .respondsToModuleShortcuts(onScan: reload, canScan: !loading && !batch)
    }

    private func reload() {
        loading = true
        Task {
            items = await Task.detached(priority: .userInitiated) { SkillLibrary.load() }.value
            loading = false
        }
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

    init(skill: InstalledSkill, reload: @escaping () -> Void) {
        self.skill = skill
        self.reload = reload
        _source = State(initialValue: skill.source)
    }

    var body: some View {
        ScrollView {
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
                    Button(useChinese ? L10n.tr("查看原文", "Show original") : "中文说明") {
                        showOriginal.toggle()
                    }.buttonStyle(.link)
                } else if !current.summary.isEmpty {
                    Text(verbatim: current.summary)
                        .font(.body).lineSpacing(4).textSelection(.enabled)
                }
                Text(verbatim: (skill.id as NSString).abbreviatingWithTildeInPath)
                    .font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
                HStack {
                    Button { preview = true } label: { Label("SKILL.md", systemImage: "doc.text") }
                    Button { reveal(skill.directory) } label: {
                        Label(L10n.tr("在访达中显示", "Reveal in Finder"), systemImage: "folder")
                    }
                }
                .buttonStyle(ToolActionStyle(.secondary, compact: true))
                Divider()
                if skill.isSubskill {
                    Label(L10n.tr("子技能随主 Skill 一起检查和更新。", "Checked and updated with its parent skill."), systemImage: "square.stack.3d.up")
                } else if skill.readOnly {
                    Label(L10n.tr("只读。内置 Skill 和插件请通过所属应用更新，链接或仓库请在原目录维护。",
                                  "Read only. Update built-ins and plugins through their host, and links or repositories at the source."),
                          systemImage: "lock.shield").foregroundStyle(.secondary)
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
            Label(message, systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            HStack {
                Button(L10n.tr("查看备份", "Show backup")) { reveal(backup) }
                Button(L10n.tr("刷新详情", "Refresh details"), action: reload)
            }.buttonStyle(ToolActionStyle(.secondary))
        } else {
            HStack {
                let configured = saved ?? (skill.recordedSource ? skill.source : nil)
                Text(configured == source ? L10n.tr("已保存的更新来源", "Saved source") :
                    (source == skill.source && !source.repository.isEmpty ? L10n.tr("建议来源 · 请先核实", "Suggested source · verify first") : L10n.tr("更新来源", "Update source")))
                    .font(.headline)
                Spacer()
                Button(L10n.tr("保存来源", "Save source")) {
                    do {
                        try SkillUpdater.saveSource(source, for: skill.directory)
                        saved = source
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
                TextField(L10n.tr("GitHub 所有者/仓库", "GitHub owner/repository"), text: $source.repository)
                TextField(L10n.tr("仓库内目录，根目录留空", "Folder in repository, blank for root"), text: $source.path)
            }
            .textFieldStyle(.roundedBorder).disabled(checking)
            Text(L10n.tr("仅在检查时读取 GitHub 公开仓库的默认分支。请核对文件差异，确认后才会替换。", "Checks read the public GitHub default branch. Review the changes before replacing files."))
                .font(.callout).foregroundStyle(.secondary)
            ViewThatFits(in: .horizontal) {
                HStack { checkButton; localButton }.fixedSize()
                VStack(alignment: .leading) { checkButton; localButton }
            }
            .disabled(checking)
            if checking {
                HStack {
                    ProgressView().controlSize(.small)
                    Text(L10n.tr("正在比较文件…", "Comparing files…"))
                    Button(L10n.tr("取消", "Cancel")) { inspection?.cancel() }
                        .buttonStyle(ToolActionStyle(.secondary, compact: true))
                }
            } else if !message.isEmpty {
                Label(message, systemImage: failed ? "exclamationmark.triangle" : "checkmark.circle")
                    .foregroundStyle(failed ? Color.orange : Color.primary).textSelection(.enabled)
            }
            if let last = SkillUpdater.lastBackup(for: skill.directory) {
                Button(L10n.tr("对照上次备份并恢复…", "Compare and restore last backup…")) {
                    check(local: last)
                }.buttonStyle(ToolActionStyle(.secondary)).disabled(checking)
            }
            if FileManager.default.fileExists(atPath: SkillUpdater.backups.path) {
                Button { NSWorkspace.shared.open(SkillUpdater.backups) } label: {
                    Label(L10n.tr("打开备份目录", "Open backups"), systemImage: "folder")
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

    private func check(local: URL? = nil) {
        checking = true
        message = ""
        let target = skill
        let origin = local == nil ? source : nil
        inspection = Task {
            defer { checking = false; inspection = nil }
            do {
                let update = try await SkillUpdater.prepare(target, source: origin, local: local)
                try Task.checkCancellation()
                failed = false
                if update.changes.isEmpty {
                    message = L10n.tr("文件与来源一致。", "Files match the source.")
                } else { review = update }
            } catch {
                guard !Task.isCancelled else { return }
                failed = true
                message = error.localizedDescription
            }
        }
    }
}
