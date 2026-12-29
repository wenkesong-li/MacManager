import SwiftUI
import MacCleanKit

struct SkillInstallRequest: Identifiable {
    let id = UUID()
    var entry: CommunitySkill?
}

struct SkillInstallView: View {
    @Environment(\.dismiss) private var dismiss
    let entry: CommunitySkill?
    let installed: (URL) -> Void
    @State private var address = ""
    @State private var path = ""
    @State private var root = ".agents/skills"
    @State private var search = ""
    @State private var choices = [SkillSource]()
    @State private var index = SkillIndex()
    @State private var preview: SkillInstall?
    @State private var trusted = false
    @State private var message = ""
    @State private var loading = false
    @State private var installing = false
    @State private var work: Task<Void, Never>?
    @State private var result: URL?
    @State private var showText = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                ToolGlyph(item: .skills, size: 42)
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.tr("从 GitHub 安装", "Install from GitHub")).font(.title2.bold())
                    Text(L10n.tr("安装到当前用户的全局目录，所有项目均可使用。", "Install for this user across projects."))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            if let result {
                success(result)
            } else if loading {
                Spacer()
                ProgressView(L10n.tr("读取 GitHub 文件…", "Reading GitHub files…")).frame(maxWidth: .infinity)
                Spacer()
            } else if let preview {
                review(preview)
            } else if !choices.isEmpty {
                folders
            } else {
                input
                Spacer()
            }
            if !message.isEmpty {
                Label(message, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange).lineLimit(3).textSelection(.enabled).help(message)
            }
            footer
        }
        .padding(22).frame(width: 660, height: 504)
        .background(GradientBackgroundView(theme: .applications))
        .interactiveDismissDisabled(installing)
        .onAppear {
            if let entry, preview == nil && !loading && result == nil {
                address = entry.source.repository
                path = entry.source.path
                fetch(entry.source)
            }
        }
        .onDisappear { work?.cancel() }
        .sheet(isPresented: $showText) {
            if let preview { SkillText(name: preview.manifest.name, text: preview.manifest.text) }
        }
    }

    private var input: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.tr("公开仓库或 Skill 链接", "Public repository or skill link")).font(.headline)
            TextField("owner/repository", text: $address).onSubmit { discover() }
            Text(L10n.tr("仓库内目录（可选）", "Folder in repository (optional)")).font(.headline)
            TextField("skills/find-skills", text: $path).onSubmit { discover() }
            Text(L10n.tr("可粘贴 GitHub 仓库、目录或 SKILL.md 链接。仓库包含多个 Skill 时可选择要安装的目录。",
                         "Paste a GitHub repository, folder or SKILL.md link. Choose a folder if the repository contains several skills."))
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Button {
                address = "vercel-labs/skills"
                path = ""
            } label: {
                Label(L10n.tr("填入示例仓库", "Use example repository"), systemImage: "text.badge.plus")
            }.buttonStyle(ToolActionStyle(.secondary, compact: true))
        }
        .textFieldStyle(.roundedBorder).controlSize(.large)
        .padding(18).frame(maxWidth: .infinity, alignment: .leading).toolSurface()
    }

    private var folders: some View {
        let rows = choices.filter { search.isEmpty || $0.path.localizedCaseInsensitiveContains(search) }
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(L10n.tr("选择 Skill 目录", "Choose a folder")).font(.headline)
                Text("\(rows.count)").foregroundStyle(.secondary)
                Spacer()
                ToolSearchField(L10n.tr("筛选目录", "Filter folders"), text: $search)
                    .frame(width: 220)
            }
            List(rows, id: \.path) { option in
                Button { fetch(option) } label: {
                    HStack {
                        Image(systemName: "folder").foregroundStyle(.indigo)
                        Text(verbatim: option.path.isEmpty ? "/" : option.path).lineLimit(2).truncationMode(.middle)
                        Spacer()
                        Image(systemName: "chevron.forward").foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 36).contentShape(Rectangle())
                    .help(option.path.isEmpty ? "/" : option.path)
                }.buttonStyle(.plain)
                .modifier(ToolFeedback(radius: 8, tint: .managerAccent))
            }
            .overlay { if rows.isEmpty { ContentUnavailableView.search(text: search) } }
            .listStyle(.inset).scrollContentBackground(.hidden).toolSurface()
        }
    }

    private func review(_ skill: SkillInstall) -> some View {
        let description = entry ?? CommunitySkill.catalog.first { $0.name == skill.manifest.name && $0.id == skill.source.repository + "/" + skill.source.path }
        return VStack(alignment: .leading, spacing: 12) {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text(skill.manifest.name).font(.title3.bold()).textSelection(.enabled)
                    Text(verbatim: description?.localizedSummary ?? skill.manifest.summary)
                        .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                    Text(verbatim: skill.source.title).font(.callout.monospaced()).textSelection(.enabled)
                    let count = skill.files.keys.filter { !$0.hasSuffix("/") }.count
                    Text(L10n.tr("\(count) 个文件 · 仓库快照 ", "\(count) files · Snapshot ") + String(skill.revision.prefix(9)))
                        .font(.callout).foregroundStyle(.secondary)
                    HStack {
                        Button("SKILL.md") { showText = true }
                        Button(L10n.tr("查看所有文件", "Inspect all files")) { NSWorkspace.shared.open(skill.checkout.root) }
                        Button(L10n.tr("打开 GitHub", "Open GitHub")) { NSWorkspace.shared.open(skill.source.webURL) }
                    }.buttonStyle(ToolActionStyle(.secondary, compact: true))
                    Divider()
                    ForEach(skill.files.keys.filter { !$0.hasSuffix("/") }.sorted().prefix(8), id: \.self) { file in
                        let executable = skill.files[file]?.hasPrefix("0:") == false
                        Label {
                            Text(verbatim: file).font(.callout.monospaced()).lineLimit(1)
                                .truncationMode(.middle).help(file)
                            if executable { Text(L10n.tr("可执行", "Executable")).font(.caption) }
                        } icon: {
                            Image(systemName: executable ? "terminal" : "doc")
                        }.foregroundStyle(executable ? Color.orange : .secondary)
                    }
                    if count > 8 {
                        Text(L10n.tr("另有 \(count - 8) 个文件，可在访达中查看。", "\(count - 8) more files available in Finder."))
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(16)
            }.toolSurface()
            HStack(spacing: 10) {
                Picker(L10n.tr("安装到", "Install to"), selection: $root) {
                    ForEach(SkillLibrary.writableRoots, id: \.0) { path, provider in
                        Text(provider + "  ·  ~/" + path).tag(path)
                    }
                }.frame(maxWidth: 395)
                Text(verbatim: "/" + skill.manifest.name)
                    .lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                    .help(skill.destination(root).path)
            }
            if exists(skill) {
                Label(L10n.tr("该目录已存在，请切换安装位置或在本机列表更新。", "Already exists. Choose another location or update from Installed."), systemImage: "info.circle")
                    .foregroundStyle(.orange)
            } else {
                Toggle(L10n.tr("我已核对来源，信任其中的指令和脚本。", "I reviewed the source and trust the instructions and scripts."), isOn: $trusted)
                    .toggleStyle(ToolRowToggleStyle())
            }
        }
        .disabled(installing)
        .onChange(of: root) { _, _ in trusted = false; message = "" }
    }

    private func success(_ url: URL) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 42)).foregroundStyle(.green)
            Text(L10n.tr("安装完成", "Installed")).font(.title2.bold())
            Text(verbatim: (url.path as NSString).abbreviatingWithTildeInPath).textSelection(.enabled)
            Text(L10n.tr("已保存更新来源。重新打开对应工具的会话即可加载。", "Update source saved. Start a new session in your tool to load the skill."))
                .foregroundStyle(.secondary)
            Button(L10n.tr("在访达中显示", "Reveal in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                .buttonStyle(ToolActionStyle(.secondary))
        }.frame(maxWidth: .infinity, maxHeight: .infinity).toolSurface()
    }

    private var footer: some View {
        HStack {
            if result == nil && !loading && !installing && entry == nil && (preview != nil || !choices.isEmpty) {
                Button(L10n.tr("上一步", "Back")) {
                    if preview != nil { preview = nil; trusted = false }
                    else { choices = []; search = "" }
                    message = ""
                }.buttonStyle(ToolActionStyle(.secondary))
            }
            Spacer()
            if installing { ProgressView().controlSize(.small) }
            Button(result == nil ? L10n.tr("取消", "Cancel") : L10n.tr("完成", "Done")) {
                work?.cancel()
                dismiss()
            }.buttonStyle(ToolActionStyle(.secondary)).keyboardShortcut(.cancelAction).disabled(installing)
            if result == nil && !loading {
                if let preview {
                    Button(L10n.tr("全局安装", "Install globally")) { install(preview) }
                        .buttonStyle(ToolActionStyle(.primary)).disabled(installing || !trusted || exists(preview))
                } else if choices.isEmpty {
                    Button(L10n.tr("读取仓库", "Load repository")) { discover() }
                        .buttonStyle(ToolActionStyle(.primary)).disabled(address.isEmpty)
                }
            }
        }
    }

    private func exists(_ skill: SkillInstall) -> Bool {
        FileManager.default.fileExists(atPath: skill.destination(root).path)
    }

    private func discover() {
        guard !loading else { return }
        index = SkillIndex()
        do { fetch(try SkillSource.parse(address, path: path), browse: true) }
        catch { message = error.localizedDescription }
    }

    private func fetch(_ source: SkillSource, browse: Bool = false) {
        loading = true
        message = ""
        trusted = false
        work = Task {
            defer { loading = false }
            do {
                var selected = source
                if browse {
                    let options = try await SkillInstall.discover(source, index: index)
                    if options.count > 1 && (source.path.isEmpty || !options.contains(where: { $0.path == source.path })) {
                        choices = options
                        return
                    }
                    selected = options.first { $0.path == source.path } ?? options[0]
                }
                preview = try await SkillInstall.preview(selected, index: index, expected: entry?.name)
            } catch {
                if !Task.isCancelled { message = error.localizedDescription }
            }
        }
    }

    private func install(_ skill: SkillInstall) {
        guard trusted && !installing && !exists(skill) else { return }
        installing = true
        let location = root
        message = ""
        work = Task {
            defer { installing = false }
            do {
                let url = try await Task.detached(priority: .userInitiated) { try skill.install(in: location) }.value
                result = url
                installed(url)
            } catch { message = error.localizedDescription }
        }
    }
}
