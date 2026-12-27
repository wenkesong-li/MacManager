import SwiftUI
import FinderSync
import MacCleanKit

struct FinderActionsView: View {
    @State private var store = FinderActionStore()
    @State private var extensionEnabled = FIFinderSyncController.isExtensionEnabled
    @State private var creatingTemplate = false
    @State private var pending: FinderService?
    @State private var removing: FinderService?
    private var custom: [FinderService] { store.existing.filter { $0.applicationID != nil } }
    private var templates: [FinderService] { store.existing.filter { $0.templateID != nil } }
    private var others: [FinderService] { store.existing.filter { $0.applicationID == nil && $0.templateID == nil } }
    @Environment(\.moduleIsSelected) private var visible

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                ToolHeader(item: .finderActions, subtitle: L10n.tr("选择要在访达右键菜单中使用的操作", "Manage actions in the Finder context menu"))
                ShortcutSettingsLink()
                Button { ManagerStatus.shared.open(.fileBrowser) } label: {
                    Label(L10n.tr("访达增强", "File browser"), systemImage: "rectangle.split.2x1")
                }.buttonStyle(ToolActionStyle(.secondary, compact: true))
                Button { refresh() } label: {
                    Label(L10n.tr("刷新", "Refresh"), systemImage: "arrow.clockwise")
                }.buttonStyle(ToolActionStyle(.secondary))
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 13) {
                        Image(systemName: extensionEnabled ? "checkmark.circle.fill" : "puzzlepiece.extension")
                            .font(.title).foregroundStyle(extensionEnabled ? Color.green : .orange)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(extensionEnabled
                                 ? L10n.tr("访达右键菜单已启用", "Finder menu enabled")
                                 : L10n.tr("需要启用访达扩展", "Enable the Finder extension"))
                                .font(.headline)
                            Text(extensionEnabled
                                 ? L10n.tr("在文件夹空白处或选中文件后右键，打开「Mac Manager」。下方开关控制菜单内容。",
                                           "Right-click a file or folder background and choose Mac Manager. Choose your actions below.")
                                 : L10n.tr("在系统设置的「访达扩展」中打开 Mac Manager。未启用时，只能选中文件或文件夹后从「服务」使用已安装的操作。",
                                           "Enable Mac Manager in Finder Extensions. Until then, installed actions are in Services after selecting files or folders."))
                                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer()
                        Button { FIFinderSyncController.showExtensionManagementInterface() } label: {
                            Label(extensionEnabled ? L10n.tr("管理扩展", "Manage") : L10n.tr("启用扩展", "Enable"),
                                  systemImage: "arrow.up.forward")
                        }.buttonStyle(ToolActionStyle(extensionEnabled ? .secondary : .primary, compact: true))
                    }.padding(16).toolSurface()
                    templateActions
                    openWith
                    sectionHeader(L10n.tr("内置操作", "Built-in actions"), store.enabled.count, FinderAction.allCases.count)
                    VStack(spacing: 0) {
                        ForEach(FinderAction.allCases) { action in
                            row(action.title, detail: action.detail, symbol: action.icon,
                                enabled: Binding(get: { store.enabled.contains(action) },
                                                 set: { store.set(action, enabled: $0) }))
                            if action != FinderAction.allCases.last { Divider().padding(.leading, 60) }
                        }
                    }.toolSurface()
                    sectionHeader(L10n.tr("本机服务", "Local services"), others.filter(\.enabled).count, others.count)
                    if others.isEmpty {
                        Text(L10n.tr("在个人「资源库 / Services」中未找到其他服务。", "No other services in your personal Library/Services folder."))
                            .foregroundStyle(.secondary).padding(.horizontal, 6)
                    } else {
                        VStack(spacing: 0) {
                            ForEach(others) { entry in
                                row(entry.title, detail: entry.enabled ? L10n.tr("已安装", "Installed") : L10n.tr("已停用，可恢复", "Paused · restorable"),
                                    symbol: "puzzlepiece.extension", url: entry.url, enabled: Binding(get: { entry.enabled }, set: { value in
                                        if value { store.toggle(entry) } else { pending = entry }
                                    }))
                                if entry.id != others.last?.id { Divider().padding(.leading, 60) }
                            }
                        }.toolSurface()
                    }
                    Text(L10n.tr("只列出个人目录中的工作流程和服务包。系统菜单、扩展与快捷指令由 macOS 另行管理。",
                                "Only user workflows and service bundles are listed. macOS manages system commands, extensions and Shortcuts separately."))
                        .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 6)
                }.padding(.horizontal, 1)
            }
        }.padding(24)
        .onChange(of: visible, initial: true) { _, selected in if selected { refresh() } }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if visible { refresh() }
        }
        .sheet(isPresented: $creatingTemplate) {
            FinderTemplateSheet { try store.addTemplate($0) }
        }
        .alert(L10n.tr("停用此服务？", "Pause this service?"), isPresented: Binding(
            get: { pending != nil }, set: { if !$0 { pending = nil } }), presenting: pending
        ) { entry in
            Button(L10n.tr("取消", "Cancel"), role: .cancel) {}
            Button(L10n.tr("停用", "Pause")) { store.toggle(entry) }
        } message: { entry in
            Text(L10n.tr("「\(entry.title)」会暂存到 Mac Manager 的应用支持目录，其他应用也将无法使用此服务。随时可在这里重新开启。",
                         "\(entry.title) will move to Mac Manager’s Application Support folder and become unavailable to other apps. Re-enable it here at any time."))
        }
        .alert(L10n.tr("无法变更右键操作", "Could not change Finder actions"), isPresented: Binding(
            get: { !store.error.isEmpty }, set: { if !$0 { store.error = "" } })
        ) {
            Button(L10n.tr("好", "OK"), role: .cancel) {}
        } message: { Text(store.error) }
        .alert(L10n.tr("移除右键操作？", "Remove Finder action?"), isPresented: Binding(
            get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing) { entry in
            Button(L10n.tr("取消", "Cancel"), role: .cancel) {}
            Button(L10n.tr("移除", "Remove"), role: .destructive) { store.removeCustomAction(entry) }
        } message: { entry in
            Text(L10n.tr("把「\(entry.title)」的快捷操作移到废纸篓，已创建的文件和应用保持不变。",
                         "Move the “\(entry.title)” action to Trash. Existing files and apps will stay in place."))
        }
    }

    private func refresh() {
        extensionEnabled = FIFinderSyncController.isExtensionEnabled
        store.refresh()
    }

    private var templateActions: some View {
        customActions(templates, title: L10n.tr("新建文件模板", "File templates"),
            detail: L10n.tr("用常用内容新建周报、配置文件或代码，在访达中右键点选目标文件夹。",
                            "Right-click a folder to create reports, configuration files or code with your own content."),
            button: L10n.tr("添加模板", "Add template")) { creatingTemplate = true }
    }

    private var openWith: some View {
        customActions(custom, title: L10n.tr("自定义打开方式", "Open With"),
            detail: L10n.tr("将常用编辑器加入右键菜单，用它打开选中的文件或项目目录。",
                            "Open selected files or project folders in a favorite app."),
            button: L10n.tr("添加应用", "Add app")) { store.addApplication() }
    }

    private func customActions(_ entries: [FinderService], title: String, detail: String,
                               button: String, add: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.headline)
                    Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Button(action: add) { Label(button, systemImage: "plus") }
                    .buttonStyle(ToolActionStyle(.primary, compact: true))
            }.padding(16)
            ForEach(entries) { entry in
                Divider().padding(.leading, 16)
                HStack(spacing: 0) {
                    row(entry.title,
                        detail: entry.applicationID ?? L10n.tr("UTF-8 文本 · 重名自动编号", "UTF-8 text · Conflicts are numbered"),
                        symbol: entry.templateID == nil ? "app.dashed" : "doc.text",
                        enabled: Binding(get: { entry.enabled }, set: { _ in store.toggle(entry) }))
                    Button { removing = entry } label: { Image(systemName: "trash") }
                        .buttonStyle(ToolIconStyle()).padding(.trailing, 12)
                        .help(L10n.tr("移除右键操作", "Remove action"))
                }
            }
        }.toolSurface()
    }


    private func sectionHeader(_ title: String, _ count: Int, _ total: Int) -> some View {
        HStack {
            Text(title).font(.headline)
            Spacer()
            Text("\(count) / \(total)").font(.callout.monospacedDigit()).foregroundStyle(.secondary)
        }.padding(.horizontal, 6)
    }

    private func row(_ title: String, detail: String, symbol: String, url: URL? = nil, enabled: Binding<Bool>) -> some View {
        HStack(spacing: 10) {
            Button { enabled.wrappedValue.toggle() } label: {
                HStack(spacing: 12) {
                    Image(systemName: symbol).font(.system(size: 16, weight: .medium))
                        .frame(width: 34, height: 34).foregroundStyle(Color.indigo)
                        .background(.indigo.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(title).fontWeight(.medium).lineLimit(1)
                        Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            if let url {
                Button { NSWorkspace.shared.activateFileViewerSelecting([url]) } label: {
                    Image(systemName: "folder")
                }.buttonStyle(ToolIconStyle()).help(L10n.tr("在访达中显示", "Reveal in Finder"))
            }
            Toggle(title, isOn: enabled).toggleStyle(.switch).labelsHidden()
        }.padding(.horizontal, 16).padding(.vertical, 11)
    }
}

private struct FinderTemplateSheet: View {
    let save: (FinderTextTemplate) throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var stem = ""
    @State private var suffix = "md"
    @State private var text = ""
    @State private var issue = ""
    @FocusState private var enteredName: Bool

    var body: some View {
        let template = FinderTextTemplate(stem: stem, suffix: suffix, body: text)
        VStack(alignment: .leading, spacing: 14) {
            Label(L10n.tr("添加文件模板", "Add a file template"), systemImage: "doc.badge.plus")
                .font(.title2.bold())
            HStack {
                TextField(L10n.tr("文件名，例如 周报", "File name, e.g. Weekly report"), text: $stem)
                    .focused($enteredName)
                Text(".").foregroundStyle(.secondary)
                TextField(L10n.tr("扩展名", "Extension"), text: $suffix).frame(width: 90)
            }.textFieldStyle(.roundedBorder)
            HStack {
                Text(L10n.tr("初始内容", "Initial contents")).font(.headline)
                Spacer()
                Button { importText() } label: {
                    Label(L10n.tr("导入文本", "Import text"), systemImage: "doc")
                }.buttonStyle(ToolActionStyle(.secondary, compact: true))
            }
            TextEditor(text: $text)
                .font(.system(.body, design: .monospaced))
                .scrollContentBackground(.hidden)
                .padding(8)
                .frame(height: 150)
                .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
            if !issue.isEmpty {
                Text(issue).font(.callout).foregroundStyle(.orange)
            } else if let invalid = template.validation, !stem.isEmpty || text.utf8.count > FinderTextTemplate.byteLimit {
                Text(invalid).font(.callout).foregroundStyle(.orange)
            } else {
                Text(L10n.tr("内容可留空。模板会存放在本机快捷操作中，请勿填写密码或密钥。",
                             "Leave blank for an empty file. Templates are stored in local workflows. Do not include passwords or keys."))
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Text(stem.isEmpty ? "" : template.title).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                Spacer()
                Button(L10n.tr("取消", "Cancel")) { dismiss() }
                    .buttonStyle(ToolActionStyle(.secondary)).keyboardShortcut(.cancelAction)
                Button(L10n.tr("添加到右键菜单", "Add to Finder")) {
                    do {
                        try save(template)
                        dismiss()
                    } catch {
                        let failure = error as NSError
                        if failure.domain == NSCocoaErrorDomain && failure.code == NSFileWriteFileExistsError {
                            issue = L10n.tr("已存在同名模板，请更改文件名或扩展名。", "A template with this name already exists. Change the name or extension.")
                            enteredName = true
                        } else { issue = error.localizedDescription }
                    }
                }
                .buttonStyle(ToolActionStyle(.primary)).keyboardShortcut(.defaultAction)
                .disabled(template.validation != nil)
            }
        }
        .padding(22).frame(width: 460)
        .onAppear { enteredName = true }
        .onChange(of: stem) { _, _ in issue = "" }
        .onChange(of: suffix) { _, _ in issue = "" }
        .onChange(of: text) { _, _ in issue = "" }
    }

    private func importText() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.resolvesAliases = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            guard values.isRegularFile == true, values.isSymbolicLink != true else { throw CocoaError(.fileReadUnknown) }
            let file = try FileHandle(forReadingFrom: url)
            defer { try? file.close() }
            let data = try file.read(upToCount: FinderTextTemplate.byteLimit + 1) ?? Data()
            guard data.count <= FinderTextTemplate.byteLimit, !data.contains(0), let body = String(data: data, encoding: .utf8)
            else { throw CocoaError(.fileReadCorruptFile) }
            issue = ""
            text = body
            stem = url.deletingPathExtension().lastPathComponent
            suffix = url.pathExtension
        } catch {
            issue = L10n.tr("请选择 64 KB 以内的 UTF-8 文本文件。", "Select a UTF-8 text file up to 64 KB.")
        }
    }
}
