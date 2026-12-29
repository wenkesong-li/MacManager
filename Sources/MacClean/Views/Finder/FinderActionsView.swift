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

    private enum Section: Hashable { case commands, templates, applications, services }
    @State private var tab: Section = .commands
    @State private var folderPreview = true
    @State private var showPreview = false

    var body: some View {
        GeometryReader { proxy in
            let wide = proxy.size.width >= 755
            VStack(spacing: 14) {
                titleBar(wide: wide)
                HStack(alignment: .top, spacing: 14) {
                    editor
                    if wide {
                        preview.frame(width: min(310, max(242, proxy.size.width * 0.33)))
                    }
                }
            }.padding(16)
        }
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

    private func titleBar(wide: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "cursorarrow.click.2")
                .font(.system(size: 21, weight: .semibold))
                .foregroundStyle(.white).frame(width: 42, height: 42)
                .background(ManagerTheme.current.actionGradient, in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.27)))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(SidebarItem.finderActions.title)
                    .font(.system(size: 20, weight: .semibold, design: .rounded))
                    .lineLimit(2).minimumScaleFactor(0.85)
                    .accessibilityAddTraits(.isHeader)
                HStack(spacing: 5) {
                    Image(systemName: extensionEnabled ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                        .foregroundStyle(extensionEnabled ? Color.green : .orange)
                    Text(extensionEnabled ? L10n.tr("访达扩展已启用", "Finder extension enabled")
                                          : L10n.tr("访达扩展未启用", "Finder extension disabled"))
                        .foregroundStyle(Color.managerMuted)
                }.font(.callout)
            }
            Spacer(minLength: 0)
            if !wide {
                Button { showPreview.toggle() } label: {
                    Image(systemName: showPreview ? "eye.fill" : "eye")
                }.buttonStyle(ToolIconStyle())
                .accessibilityAddTraits(showPreview ? .isSelected : [])
                .accessibilityLabel(L10n.tr("预览", "Preview"))
                .help(L10n.tr("预览", "Preview"))
                .popover(isPresented: $showPreview) { preview.frame(width: 297, height: 358) }
            }
            ShortcutSettingsLink()
            iconButtonForHeader("rectangle.split.2x1", SidebarItem.fileBrowser.title) {
                ManagerStatus.shared.open(.fileBrowser)
            }
            iconButtonForHeader("arrow.clockwise", L10n.tr("刷新", "Refresh"), refresh)
            Button { FIFinderSyncController.showExtensionManagementInterface() } label: {
                Label(extensionEnabled ? L10n.tr("管理扩展", "Manage") : L10n.tr("启用扩展", "Enable"),
                      systemImage: "arrow.up.forward")
            }.buttonStyle(ToolActionStyle(extensionEnabled ? .secondary : .primary, compact: true))
        }
    }

    private func iconButtonForHeader(_ symbol: String, _ title: String, _ perform: @escaping () -> Void) -> some View {
        Button(action: perform) { Image(systemName: symbol) }
            .buttonStyle(ToolIconStyle()).help(title).accessibilityLabel(title)
    }

    private var editor: some View {
        VStack(spacing: 0) {
            HStack {
                ToolFilter(title: L10n.tr("操作分类", "Action group"), selection: $tab, options: [
                    .init(.commands, L10n.tr("内置", "Built-in"), "switch.2"),
                    .init(.templates, L10n.tr("模板", "Templates"), "doc.text"),
                    .init(.applications, L10n.tr("打开方式", "Open with"), "app"),
                    .init(.services, L10n.tr("服务", "Services"), "puzzlepiece.extension")
                ])
                Spacer(minLength: 0)
            }.padding(11)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if !extensionEnabled {
                        Label(L10n.tr("请在系统设置的「访达扩展」中打开 Mac Manager。启用前可从「服务」使用已安装的操作。",
                                      "Enable Mac Manager in Finder Extensions. Installed actions remain available in Services."),
                              systemImage: "info.circle")
                            .font(.callout).foregroundStyle(Color.managerMuted)
                            .fixedSize(horizontal: false, vertical: true).padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.orange.opacity(0.09))
                    }
                    switch tab {
                    case .commands:
                        commandGroup(L10n.tr("文件与文件夹", "Files and folders"), folderOnly: false)
                        commandGroup(L10n.tr("仅文件夹或空白处", "Folder or background only"), folderOnly: true)
                    case .templates:
                        templateActions
                    case .applications:
                        openWith
                    case .services:
                        localServices
                    }
                }.padding(.bottom, 8)
            }.id(tab)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
        .toolSurface()
    }

    private func commandGroup(_ title: String, folderOnly: Bool) -> some View {
        let commands = FinderAction.allCases.filter { ($0.fileExtension != nil) == folderOnly }
        return VStack(spacing: 0) {
            sectionHeader(title, commands.filter { store.enabled.contains($0) }.count, commands.count)
            ForEach(commands) { action in
                row(action.title, detail: action.detail, symbol: action.icon,
                    enabled: Binding(get: { store.enabled.contains(action) },
                                     set: { store.set(action, enabled: $0) }))
                if action != commands.last { Divider().padding(.leading, 60) }
            }
        }
    }

    private var localServices: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionHeader(L10n.tr("本机服务", "Local services"), others.filter(\.enabled).count, others.count)
            Text(L10n.tr("这里只显示个人资源库中的服务，不会加入 Mac Manager 子菜单。系统操作和快捷指令由 macOS 管理。",
                         "Personal workflows stay in Services, outside the Mac Manager submenu. macOS manages system commands and Shortcuts."))
                .font(.callout).foregroundStyle(Color.managerMuted).fixedSize(horizontal: false, vertical: true).padding(15)
            if others.isEmpty {
                Label(L10n.tr("个人资源库中没有其他服务", "No other services in Library/Services"), systemImage: "puzzlepiece.extension")
                    .foregroundStyle(.secondary).padding(16)
            }
            ForEach(others) { entry in
                row(entry.title, detail: entry.enabled ? L10n.tr("已安装", "Installed") : L10n.tr("已停用，可恢复", "Paused · restorable"),
                    symbol: "puzzlepiece.extension", url: entry.url, enabled: Binding(get: { entry.enabled }, set: { value in
                        if value { store.toggle(entry) } else { pending = entry }
                    }))
                if entry.id != others.last?.id { Divider().padding(.leading, 60) }
            }
        }
    }

    private var preview: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Label(L10n.tr("菜单预览", "Menu preview"), systemImage: "eye")
                    .font(.headline)
                Spacer()
                Text(extensionEnabled ? L10n.tr("已启用", "Enabled") : L10n.tr("待启用", "Inactive"))
                    .font(.caption.weight(.medium)).foregroundStyle(Color.managerMuted)
            }
            ToolFilter(title: L10n.tr("右键位置", "Context"), selection: $folderPreview, options: [
                .init(true, L10n.tr("文件夹", "Folder"), "folder"),
                .init(false, L10n.tr("文件", "File"), "doc")
            ])
            ScrollView {
                VStack(spacing: 0) {
                    HStack(spacing: 8) {
                        Image(systemName: "rectangle.split.2x1")
                        Text("Mac Manager").fontWeight(.semibold)
                        Spacer()
                        Image(systemName: "chevron.down").font(.caption)
                    }
                    .padding(.horizontal, 11).frame(height: 33)
                    .foregroundStyle(.white)
                    .background(ManagerTheme.current.actionGradient, in: RoundedRectangle(cornerRadius: 9))
                    previewItem(L10n.tr("在访达增强中打开", "Open in File Browser"), icon: "rectangle.split.2x1")
                    if folderPreview { previewGroup(folderOnly: true, entries: templates) }
                    previewGroup(folderOnly: false, entries: custom)
                    Divider().padding(4)
                    previewItem(L10n.tr("右键管理…", "Manage Actions…"), icon: "gearshape")
                }.padding(5)
                    .background(Color.managerPanel.opacity(0.85), in: RoundedRectangle(cornerRadius: 13))
                    .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(.primary.opacity(0.08)))
            }
            Text(folderPreview
                 ? L10n.tr("在文件夹或空白处点右键，选择 Mac Manager。", "Right-click a folder or its background and choose Mac Manager.")
                 : L10n.tr("选中文件时不显示新建文件和模板。", "New file commands and templates only appear on folders."))
                .font(.callout).foregroundStyle(Color.managerMuted).fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .background(LinearGradient(colors: [.managerAccent.opacity(0.11), .clear],
                                    startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 17))
        .toolSurface()
    }

    @ViewBuilder private func previewGroup(folderOnly: Bool, entries: [FinderService]) -> some View {
        let commands = FinderAction.allCases.filter { store.enabled.contains($0) && ($0.fileExtension != nil) == folderOnly }
        let extras = entries.filter(\.enabled)
        if !commands.isEmpty || !extras.isEmpty {
            Divider().padding(4)
            ForEach(commands) { action in previewItem(action.title, icon: action.icon) }
            ForEach(extras) { action in previewItem(action.title, icon: folderOnly ? "doc.badge.plus" : "app") }
        }
    }

    private func previewItem(_ text: String, icon: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: icon).foregroundStyle(Color.managerMuted).frame(width: 17)
            Text(text).lineLimit(2).truncationMode(.middle).help(text)
            Spacer(minLength: 0)
        }.padding(.horizontal, 9).frame(minHeight: 27).font(.callout)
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
                if !entries.isEmpty {
                    Button(action: add) { Label(button, systemImage: "plus") }
                        .buttonStyle(ToolActionStyle(.primary, compact: true)).fixedSize()
                }
            }.padding(16)
            if entries.isEmpty {
                Divider().padding(.horizontal, 16)
                Button(action: add) {
                    VStack(spacing: 8) {
                        Image(systemName: tab == .templates ? "doc.badge.plus" : "plus.app")
                            .font(.system(size: 26, weight: .light))
                        Text(button).font(.callout.weight(.semibold))
                    }
                    .foregroundStyle(Color.managerAccent)
                    .frame(maxWidth: .infinity, minHeight: 106)
                    .background(Color.managerAccent.opacity(0.04), in: RoundedRectangle(cornerRadius: 13))
                    .overlay(RoundedRectangle(cornerRadius: 13)
                        .strokeBorder(Color.managerAccent.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
                    .contentShape(Rectangle())
                }.buttonStyle(.plain).modifier(ToolFeedback(radius: 13, tint: .managerAccent)).padding(16)
            }
            ForEach(entries) { entry in
                Divider().padding(.leading, 16)
                HStack(spacing: 0) {
                    row(entry.title,
                        detail: entry.applicationID ?? L10n.tr("UTF-8 文本 · 重名自动编号", "UTF-8 text · Conflicts are numbered"),
                        symbol: entry.templateID == nil ? "app.dashed" : "doc.text",
                        enabled: Binding(get: { entry.enabled }, set: { _ in store.toggle(entry) }))
                    Button { removing = entry } label: { Image(systemName: "trash") }
                        .buttonStyle(ToolIconStyle(destructive: true)).padding(.trailing, 12)
                        .accessibilityLabel(L10n.tr("移除", "Remove"))
                        .accessibilityValue(entry.title)
                        .help(L10n.tr("移除右键操作", "Remove action"))
                }
            }
        }
    }

    private func sectionHeader(_ title: String, _ count: Int, _ total: Int) -> some View {
        HStack {
            Text(title).font(.headline)
            Spacer()
            Text("\(count) / \(total)").font(.callout.monospacedDigit()).foregroundStyle(.secondary)
        }.padding(.horizontal, 16).frame(height: 36)
            .background(Color.managerAccent.opacity(0.065))
    }

    private func row(_ title: String, detail: String, symbol: String, url: URL? = nil, enabled: Binding<Bool>) -> some View {
        HStack(spacing: 10) {
            Button { enabled.wrappedValue.toggle() } label: {
                HStack(spacing: 12) {
                    Image(systemName: symbol).font(.system(size: 16, weight: .medium))
                        .frame(width: 34, height: 34).foregroundStyle(Color.managerAccent)
                        .background(Color.managerAccent.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(title).fontWeight(.medium).lineLimit(2).truncationMode(.middle).help(title)
                        Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }.padding(.vertical, 9).contentShape(Rectangle())
            }.buttonStyle(.plain)
            .modifier(ToolFeedback(radius: 8, tint: .managerAccent))
            .accessibilityHidden(true)
            if let url {
                Button { NSWorkspace.shared.activateFileViewerSelecting([url]) } label: {
                    Image(systemName: "folder")
                }.buttonStyle(ToolIconStyle()).help(L10n.tr("在访达中显示", "Reveal in Finder"))
                    .accessibilityLabel(L10n.tr("在访达中显示", "Reveal in Finder"))
                    .accessibilityValue(title)
            }
            Toggle(title, isOn: enabled).toggleStyle(.switch).controlSize(.small).labelsHidden().tint(Color.managerAccent)
                .accessibilityLabel(title)
                .accessibilityHint(detail)
        }.padding(.horizontal, 16)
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
            HStack(spacing: 10) {
                Image(systemName: "doc.badge.plus")
                    .font(.title2).foregroundStyle(.white).frame(width: 39, height: 39)
                    .background(ManagerTheme.current.actionGradient, in: RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.tr("添加文件模板", "Add a file template")).font(.headline)
                    Text(stem.isEmpty ? L10n.tr("在访达中快速新建文件", "Create a file directly in Finder") : template.title)
                        .font(.callout).lineLimit(1).truncationMode(.middle).foregroundStyle(Color.managerMuted)
                }
            }
            HStack {
                TextField(L10n.tr("文件名，例如 周报", "File name, e.g. Weekly report"), text: $stem)
                    .focused($enteredName)
                Text(".").foregroundStyle(.secondary)
                TextField(L10n.tr("扩展名", "Extension"), text: $suffix).frame(width: 90)
            }.textFieldStyle(.plain).padding(11)
                .background(Color.managerPanel.opacity(0.56), in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.managerAccent.opacity(0.25)))
            HStack {
                Text(L10n.tr("初始内容", "Initial contents")).font(.headline)
                Spacer()
                Button { importText() } label: {
                    Label(L10n.tr("导入文本", "Import text"), systemImage: "doc")
                }.buttonStyle(ToolActionStyle(.secondary, compact: true))
            }
            TextEditor(text: $text)
                .accessibilityLabel(L10n.tr("初始内容", "Initial contents"))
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
                Text("UTF-8   \(text.utf8.count) / \(FinderTextTemplate.byteLimit) B")
                    .font(.caption.monospacedDigit()).foregroundStyle(Color.managerMuted)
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
        .padding(22).frame(width: 474)
        .background(LinearGradient(colors: [Color.managerAccent.opacity(0.10), .clear], startPoint: .topLeading, endPoint: .bottomTrailing))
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
