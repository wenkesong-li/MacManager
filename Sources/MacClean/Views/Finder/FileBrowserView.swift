import AppKit
import MacCleanKit
import QuickLook
import SwiftUI

struct FileBrowserView: View {
    @Bindable private var workspace = FileWorkspace.shared
    @Bindable private var dock = FinderDock.shared
    @State private var details = false

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Picker(L10n.tr("窗格布局", "Pane layout"), selection: $workspace.layout) {
                    ForEach([1,2,4], id: \.self) { n in
                        Image(systemName: n == 1 ? "rectangle" : n == 2 ? "rectangle.split.2x1" : "square.grid.2x2")
                            .accessibilityLabel(L10n.tr("\(n) 个窗格", "\(n) panes")).tag(n)
                    }
                }.labelsHidden().pickerStyle(.segmented).frame(width: 114)
                ViewThatFits(in: .horizontal) {
                    Text(L10n.tr("双击打开 · 空格预览 · 拖动跨栏复制", "Double-click to open · Space to preview · Drag to copy"))
                        .font(.callout).foregroundStyle(.secondary).fixedSize()
                    EmptyView()
                }
                Spacer(minLength: 4)
                Toggle(L10n.tr("程序坞入口", "Dock icon"), isOn: Binding(
                    get: { dock.enabled }, set: { dock.setEnabled($0) }
                ))
                .toggleStyle(.switch).controlSize(.small).fixedSize()
                .accessibilityLabel(L10n.tr("程序坞入口", "Dock icon"))
                .disabled(dock.busy)
                .help(L10n.tr("Mac Manager 运行时，在程序坞显示独立的访达增强入口。",
                              "Show a separate File Browser icon in the Dock while Mac Manager runs."))
                ShortcutSettingsLink(source: .fileBrowser)
                Button { ManagerStatus.shared.open(.finderActions) } label: {
                    Label(L10n.tr("右键管理", "Actions"), systemImage: "cursorarrow.click.2")
                }.buttonStyle(ToolActionStyle(.secondary, compact: true))
            }
            if let error = dock.error {
                HStack {
                    Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                    Spacer()
                    iconButton("xmark", L10n.tr("关闭", "Dismiss")) { dock.error = nil }
                }.font(.callout)
            }
            HStack(spacing: 7) {
                Menu {
                    ForEach([URL.homeDirectory, .desktopDirectory, .documentsDirectory, .downloadsDirectory, .moviesDirectory,
                             URL(fileURLWithPath: "/Applications"), URL(fileURLWithPath: "/Volumes")], id: \.self) { url in
                        Button(FileManager.default.displayName(atPath: url.path)) { workspace.active.navigate(url) }
                    }
                    Divider()
                    ForEach(workspace.bookmarks, id: \.self) { path in
                        Button(path) { workspace.active.navigate(URL(fileURLWithPath: path)) }
                    }
                } label: { Label(L10n.tr("常用位置", "Locations"), systemImage: "star") }
                Button {
                    let picker = NSOpenPanel()
                    picker.canChooseDirectories = true
                    picker.canChooseFiles = false
                    picker.directoryURL = workspace.active.folder
                    if picker.runModal() == .OK, let folder = picker.url { workspace.active.navigate(folder) }
                } label: { Label(L10n.tr("打开", "Open"), systemImage: "folder") }
                Menu {
                    creationItems(in: workspace.active)
                    Button(L10n.tr("新建标签页", "New tab")) { workspace.active.navigate(workspace.active.folder,tab: true) }
                } label: { Label(L10n.tr("新建", "New"), systemImage: "plus") }
                Spacer(minLength: 0)
                if workspace.busy { ProgressView().controlSize(.small) }
                transferButton(.copy)
                transferButton(.move)
            }
            .menuStyle(.button).buttonStyle(ToolActionStyle(.secondary, compact: true))
            .disabled(workspace.busy)

            HStack(spacing: 9) {
                pane(0)
                if workspace.layout > 1 { pane(1) }
            }
            if workspace.layout == 4 {
                HStack(spacing: 9) { pane(2); pane(3) }
            }
            if !workspace.message.isEmpty {
                HStack {
                    Text(workspace.message).lineLimit(1)
                    if !workspace.failures.isEmpty {
                        Button(L10n.tr("查看错误", "Errors")) { details = true }
                            .popover(isPresented: $details) {
                                ScrollView { Text(workspace.failures.joined(separator: "\n")).textSelection(.enabled).padding(16) }
                                    .frame(width: 360,height: 200)
                            }
                    }
                    Spacer()
                    iconButton("xmark", L10n.tr("关闭", "Dismiss")) { workspace.message = "" }
                }.font(.callout)
            }
        }
        .padding(14)
        .quickLookPreview($workspace.preview)
        .sheet(item: $workspace.request) { request in BrowserConfirmation(action: request) }
    }

    private func pane(_ index: Int) -> some View {
        BrowserPane(pane: workspace.panes[index])
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            .toolSurface()
            .overlay(RoundedRectangle(cornerRadius: 17).strokeBorder(workspace.focused == index ? Color.indigo.opacity(0.75) : .clear, lineWidth: 1.5).allowsHitTesting(false))
            .simultaneousGesture(TapGesture().onEnded { workspace.focused = index })
    }

    private func transferButton(_ type: FileRequest.Action) -> some View {
        Menu {
            destinationMenu(type, from: workspace.active, urls: workspace.active.selected)
        } label: {
            Label(type == .copy ? L10n.tr("复制到", "Copy to") : L10n.tr("移动到", "Move to"),
                  systemImage: type == .copy ? "doc.on.doc" : "arrow.right.square")
        }.disabled(workspace.active.selected.isEmpty)
    }
}

@MainActor @ViewBuilder
private func creationItems(in pane: FilePane) -> some View {
    let workspace = FileWorkspace.shared
    let create: (FileRequest.Action) -> Void = { action in
        guard !workspace.busy else { return }
        workspace.focused = pane.id
        workspace.request = FileRequest(action: action, urls: [], destination: pane.folder)
    }
    Button(L10n.tr("新建文件夹", "New folder")) { create(.folder) }
    Button(L10n.tr("新建文本文件", "New text file")) { create(.text) }
}

@MainActor @ViewBuilder
private func destinationMenu(_ type: FileRequest.Action, from pane: FilePane, urls: [URL]) -> some View {
    let workspace = FileWorkspace.shared
    ForEach(workspace.panes.prefix(workspace.layout).filter { $0.id != pane.id }) { dest in
        Button("\(dest.id+1)  " + dest.folder.path) {
            workspace.request = FileRequest(action: type, urls: urls, destination: dest.folder)
        }
    }
    Button(L10n.tr("其他文件夹…", "Choose a folder…")) {
        let picker = NSOpenPanel()
        picker.canChooseDirectories = true
        picker.canChooseFiles = false
        if picker.runModal() == .OK, let folder = picker.url {
            workspace.request = FileRequest(action: type, urls: urls, destination: folder)
        }
    }
}

@MainActor
private func iconButton(_ symbol: String, _ title: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
        Image(systemName: symbol)
    }.buttonStyle(ToolIconStyle(compact: true)).help(title).accessibilityLabel(title)
}

private struct BrowserPane: View {
    @Environment(AppState.self) private var state
    @Bindable var pane: FilePane
    private let workspace = FileWorkspace.shared
    @State private var dropping = false

    var body: some View {
        let files = pane.matches
        VStack(spacing: 0) {
            controls
            if pane.tabs.count > 1 { tabs }
            Divider()
            List(files, selection: $pane.selection) { item in
                HStack(spacing: 6) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: item.id.path))
                        .resizable().frame(width: 19, height: 19)
                    Text(item.name).lineLimit(1).truncationMode(.middle).help(item.name)
                    Spacer(minLength: 1)
                    if item.link { Image(systemName: "arrow.turn.up.right").font(.caption) }
                    if pane.order == .newest, let date = item.modified {
                        Text(date, style: .date).foregroundStyle(.secondary).font(.caption)
                    } else if !item.folder {
                        Text(item.byteLabel).foregroundStyle(.secondary).font(.caption.monospacedDigit())
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 25).contentShape(Rectangle())
                .tag(item.id)
                .draggable(item.id)
            }
            .listStyle(.plain).scrollContentBackground(.hidden)
            .contextMenu(forSelectionType: URL.self) { selected in
                if selected.isEmpty {
                    folderContext
                } else {
                    // Keep multi-item commands in the visible sort order.
                    let urls = selected.count == 1 ? Array(selected) : files.compactMap {
                        selected.contains($0.id) ? $0.id : nil
                    }
                    context(urls)
                }
            } primaryAction: { urls in if let first = urls.first { pane.open(first) } }
            .onChange(of: pane.selection) { _, selected in if !selected.isEmpty { workspace.focused = pane.id } }
            .onKeyPress(.return) {
                guard !workspace.busy, let first = pane.selected.first else { return .ignored }
                if pane.selected.count == 1 {
                    workspace.request = FileRequest(action: .rename, urls: [first], destination: pane.folder)
                }
                return .handled
            }
            .onKeyPress(.space) {
                guard let first = pane.selected.first else { return .ignored }
                workspace.preview = first
                return .handled
            }
            .overlay {
                if pane.loading && files.isEmpty { ProgressView().controlSize(.small).allowsHitTesting(false) }
                else if files.isEmpty {
                    Text(pane.error.isEmpty ? (pane.query.isEmpty ? L10n.tr("空文件夹", "Empty folder") : L10n.tr("未找到文件", "No matches")) : pane.error)
                        .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(8).allowsHitTesting(false)
                }
            }
            Divider()
            footer(files.count)
        }
        .overlay { if dropping { RoundedRectangle(cornerRadius: 17).strokeBorder(.indigo, lineWidth: 3).allowsHitTesting(false) } }
        .dropDestination(for: URL.self) { urls, _ in
            guard !workspace.busy, !urls.isEmpty, urls.allSatisfy(\.isFileURL) else { return false }
            workspace.request = FileRequest(action: .copy, urls: urls, destination: pane.folder)
            return true
        } isTargeted: { dropping = $0 }
    }

    private var tabs: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 3) {
                    ForEach(Array(pane.tabs.enumerated()), id: \.element.id) { i, tab in
                        HStack(spacing: 4) {
                            Button {
                                if i != pane.index { pane.selectTab(i) }
                            } label: {
                                Text(verbatim: tab.location.lastPathComponent)
                                    .lineLimit(1).truncationMode(.middle)
                                    .frame(maxWidth: 110, minHeight: 24)
                                    .contentShape(Rectangle())
                            }
                            .help(tab.location.path)
                            .accessibilityAddTraits(i == pane.index ? .isSelected : [])
                            iconButton("xmark", L10n.tr("关闭标签", "Close tab")) { pane.closeTab(i) }
                        }
                        .buttonStyle(.plain).font(.caption).padding(.leading, 6)
                        .background(Color.indigo.opacity(i == pane.index ? 0.18 : 0.03), in: RoundedRectangle(cornerRadius: 6))
                        .id(tab.id)
                    }
                }.padding(.horizontal, 9).padding(.bottom, 5)
            }
            .onChange(of: pane.tabs[pane.index].id, initial: true) { _, activeID in
                proxy.scrollTo(activeID)
            }
        }
    }

    private var controls: some View {
        HStack(spacing: 2) {
            Text("\(pane.id+1)").font(.caption.bold()).foregroundStyle(.indigo)
                .frame(width: 17,height: 20).background(.indigo.opacity(0.12),in:RoundedRectangle(cornerRadius: 5))
            iconButton("chevron.left", L10n.tr("后退", "Back")) { pane.travel(back: true) }
                .disabled(pane.tabs[pane.index].back.isEmpty)
            iconButton("chevron.right", L10n.tr("前进", "Forward")) { pane.travel(back: false) }
                .disabled(pane.tabs[pane.index].next.isEmpty)
            iconButton("arrow.up", L10n.tr("上一级", "Parent")) { pane.navigate(pane.folder.deletingLastPathComponent()) }
                .disabled(pane.folder.path == "/")
            Menu {
                ForEach(ancestors(), id: \.self) { url in
                    Button(url.path) { pane.navigate(url) }
                }
                Divider()
                folderLinks
            } label: {
                Text(pane.folder.path == "/" ? "/" : pane.folder.lastPathComponent).lineLimit(1).truncationMode(.middle)
                    .fontWeight(.medium)
            }.menuStyle(.borderlessButton).frame(maxWidth: .infinity).help(pane.folder.path)
            iconButton("plus", L10n.tr("新建标签页", "New tab")) { pane.navigate(pane.folder, tab: true) }
            Menu {
                Picker(L10n.tr("排序", "Sort"), selection: $pane.order) {
                    ForEach(FilePane.Order.allCases, id: \.self) { order in Text(order.title).tag(order) }
                }.pickerStyle(.inline)
                Divider()
                Toggle(L10n.tr("显示隐藏文件", "Show hidden files"), isOn: $pane.hidden)
                Button(workspace.bookmarks.contains(pane.folder.path) ? L10n.tr("取消收藏", "Unfavorite") : L10n.tr("收藏文件夹", "Favorite folder")) {
                    workspace.bookmark(pane.folder)
                }
                Button(L10n.tr("在终端中打开", "Open in Terminal")) { openTerminal(pane.folder) }
                Button(L10n.tr("刷新", "Refresh")) { pane.reload() }
            } label: { Image(systemName: "ellipsis.circle") }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width: 24)
                .accessibilityLabel(L10n.tr("窗格选项", "Pane options"))
        }.padding(.horizontal, 9).frame(height: 38)
    }

    private func ancestors() -> [URL] {
        var urls = [pane.folder]
        while let dir = urls.last, dir.path != "/", urls.count < 64 {
            let parent = dir.deletingLastPathComponent()
            if parent.path == dir.path { break }
            urls.append(parent)
        }
        return urls
    }

    private func footer(_ count: Int) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(L10n.tr("筛选", "Filter"), text: $pane.query).textFieldStyle(.plain)
            if !pane.query.isEmpty { iconButton("xmark.circle.fill", L10n.tr("清除筛选", "Clear filter")) { pane.query = "" } }
            Text(pane.selection.isEmpty ? L10n.tr("\(count) 项", "\(count) items") : L10n.tr("选中 \(pane.selection.count) 项", "\(pane.selection.count) selected"))
                .font(.caption).foregroundStyle(.secondary).fixedSize()
            iconButton("eye", L10n.tr("快速预览", "Quick Look")) { workspace.preview = pane.selected.first }
                .disabled(pane.selection.isEmpty)
        }.padding(.horizontal,10).frame(height: 34)
    }

    private func copyLines(_ lines: [String]) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)
    }

    private func openTerminal(_ folder: URL) {
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal") else { return }
        NSWorkspace.shared.open([folder],withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
    }

    @ViewBuilder private var folderLinks: some View {
        Button(L10n.tr("复制当前路径", "Copy folder path")) { copyLines([pane.folder.path]) }
        Button(L10n.tr("在访达中打开", "Open in Finder")) { NSWorkspace.shared.open(pane.folder) }
    }

    @ViewBuilder private var folderContext: some View {
        creationItems(in: pane).disabled(workspace.busy)
        Divider()
        folderLinks
        Button(L10n.tr("在终端中打开", "Open in Terminal")) { openTerminal(pane.folder) }
        Divider()
        Toggle(L10n.tr("显示隐藏文件", "Show hidden files"), isOn: $pane.hidden)
        Button(L10n.tr("刷新", "Refresh")) { pane.reload() }
    }

    @ViewBuilder private func context(_ urls: [URL]) -> some View {
        if let first = urls.first {
            Button(L10n.tr("打开", "Open")) { pane.open(first) }
            Button(L10n.tr("快速预览", "Quick Look")) { workspace.preview = first }
            if pane.items.first(where: { $0.id == first })?.folder == true {
                Button(L10n.tr("在新标签页打开", "Open in new tab")) { pane.navigate(first, tab: true) }
                Button(L10n.tr("在终端中打开", "Open in Terminal")) { openTerminal(first) }
            }
            Button(L10n.tr("在访达中显示", "Reveal in Finder")) { NSWorkspace.shared.activateFileViewerSelecting(urls) }
            Divider()
            Button(L10n.tr("复制文件名", "Copy file names")) { copyLines(urls.map(\.lastPathComponent)) }
            Button(L10n.tr("复制路径", "Copy paths")) { copyLines(urls.map(\.path)) }
            Menu(L10n.tr("复制到", "Copy to")) { destinationMenu(.copy, from: pane, urls: urls) }
                .disabled(workspace.busy)
            Menu(L10n.tr("移动到", "Move to")) { destinationMenu(.move, from: pane, urls: urls) }
                .disabled(workspace.busy)
            if urls.count == 1 {
                Button(L10n.tr("重命名", "Rename")) { workspace.request = FileRequest(action: .rename, urls: urls, destination: pane.folder) }
                    .disabled(workspace.busy)
            }
            Button(L10n.tr("压缩或解压", "Compress or extract")) {
                state.incomingFiles = urls
                ManagerStatus.shared.open(.archives)
            }.disabled(workspace.busy)
            Divider()
            Button(L10n.tr("移到废纸篓", "Move to Trash"), role: .destructive) {
                workspace.request = FileRequest(action: .trash, urls: urls, destination: pane.folder)
            }.disabled(workspace.busy)
        }
    }
}

private struct BrowserConfirmation: View {
    let action: FileRequest
    @State private var name = ""
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text(action.title).font(.headline)
            if action.initialName != nil {
                TextField(L10n.tr("文件名", "File name"), text: $name).textFieldStyle(.roundedBorder)
            }
            if !action.urls.isEmpty {
                Text(action.urls.prefix(5).map(\.lastPathComponent).joined(separator: "\n"))
                    .lineLimit(5).font(.callout).truncationMode(.middle)
            }
            if action.action != .trash {
                Label(action.destination.path, systemImage: "folder").textSelection(.enabled)
                if action.initialName == nil {
                    Text(L10n.tr("同名时自动编号，不覆盖现有文件。", "Conflicts are numbered to keep both copies."))
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            HStack {
                Spacer()
                Button(L10n.tr("取消", "Cancel")) { dismiss() }
                    .keyboardShortcut(.cancelAction).buttonStyle(ToolActionStyle(.secondary))
                Button(action.title) { FileWorkspace.shared.perform(action, name: name) }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(ToolActionStyle(action.action == .trash ? .destructive : .primary))
                    .disabled(action.initialName != nil && name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .frame(width: 414).padding(22).onAppear { name = action.initialName ?? "" }
    }
}
