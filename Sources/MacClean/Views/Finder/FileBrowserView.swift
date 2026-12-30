import AppKit
import MacCleanKit
import QuickLook
import SwiftUI

struct FileBrowserView: View {
    @Bindable private var workspace = FileWorkspace.shared
    @Bindable private var dock = FinderDock.shared
    @State private var details = false

    @AppStorage("finder.showLocations") private var showLocations = true
    @Environment(\.reduceWorkspaceMotion) private var reduceMotion
    private let locations: [(URL, String)] = [
        (.homeDirectory, "house"), (.desktopDirectory, "desktopcomputer"),
        (.documentsDirectory, "doc.text"), (.downloadsDirectory, "arrow.down.circle"),
        (.moviesDirectory, "film"), (URL(fileURLWithPath: "/Applications"), "square.grid.2x2"),
        (URL(fileURLWithPath: "/Volumes"), "externaldrive")
    ]

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width >= 850
            let rail = wide && showLocations
            VStack(spacing: 10) {
                toolbar(wide: wide)
                if let error = dock.error {
                    HStack {
                        Label(error, managerSymbol: "exclamationmark.triangle").foregroundStyle(.orange)
                        Spacer()
                        iconButton("xmark", L10n.tr("关闭", "Dismiss")) { dock.error = nil }
                    }.font(.callout)
                }
                HStack(spacing: 10) {
                    if rail {
                        locationsPanel.frame(width: min(192, geo.size.width * 0.18))
                            .transition(reduceMotion ? .identity : .move(edge: .leading).combined(with: .opacity))
                    }
                    VStack(spacing: 10) {
                        HStack(spacing: 10) {
                            pane(0)
                            if workspace.layout > 1 { pane(1) }
                        }
                        if workspace.layout == 4 {
                            HStack(spacing: 10) { pane(2); pane(3) }
                        }
                    }
                }
                actionTray
                if !workspace.message.isEmpty { result }
            }
            .padding(12)
        }
        .quickLookPreview($workspace.preview)
        .sheet(item: $workspace.request) { request in BrowserConfirmation(action: request) }
    }

    private func toolbar(wide: Bool) -> some View {
        HStack(spacing: 10) {
            if wide {
                Button {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) { showLocations.toggle() }
                } label: {
                    ManagerSymbol("sidebar.leading").foregroundStyle(showLocations ? Color.managerAccent : .primary)
                }.buttonStyle(ToolIconStyle())
                    .accessibilityAddTraits(showLocations ? .isSelected : [])
                    .accessibilityLabel(L10n.tr("切换位置侧栏", "Toggle locations sidebar"))
                    .help(L10n.tr("切换位置侧栏", "Toggle locations sidebar"))
            }
            if !wide || !showLocations {
                Menu {
                    ForEach(locations, id: \.0) { url, icon in
                        Button { workspace.active.navigate(url) } label: {
                            Label(FileManager.default.displayName(atPath: url.path), systemImage: icon)
                        }
                    }
                    if !workspace.bookmarks.isEmpty {
                        Divider()
                        ForEach(workspace.bookmarks, id: \.self) { path in
                            Button(path) { workspace.active.navigate(URL(fileURLWithPath: path)) }
                        }
                    }
                } label: {
                    ViewThatFits(in: .horizontal) {
                        Label(L10n.tr("位置", "Locations"), managerSymbol: "star").fixedSize()
                        ManagerSymbol("star")
                    }
                }
                .menuStyle(.button).buttonStyle(ToolActionStyle(.secondary, compact: true))
                .accessibilityLabel(L10n.tr("位置", "Locations")).help(L10n.tr("位置", "Locations"))
            }
            layoutPicker
            ExternalDriveButton(compact: !wide, analyze: nil)
                .disabled(workspace.busy)
            Spacer(minLength: 0)
            Button { chooseFolder() } label: {
                ViewThatFits(in: .horizontal) {
                    Label(L10n.tr("打开", "Open"), managerSymbol: "folder").fixedSize()
                    ManagerSymbol("folder")
                }
            }.buttonStyle(ToolActionStyle(.secondary, compact: true))
                .accessibilityLabel(L10n.tr("选择文件夹", "Choose folder"))
                .help(L10n.tr("选择文件夹", "Choose folder"))
            Menu {
                creationItems(in: workspace.active)
                Button(L10n.tr("新建标签页", "New tab")) { workspace.active.navigate(workspace.active.folder, tab: true) }
            } label: {
                ViewThatFits(in: .horizontal) {
                    Label(L10n.tr("新建", "New"), managerSymbol: "plus").fixedSize()
                    ManagerSymbol("plus")
                }
            }
            .menuStyle(.button).buttonStyle(ToolActionStyle(.primary, compact: true))
            .accessibilityLabel(L10n.tr("新建", "New"))
            .help(L10n.tr("新建", "New"))
            .disabled(workspace.busy)
            Divider().frame(height: 19)
            Toggle(isOn: Binding(get: { dock.enabled }, set: { dock.setEnabled($0) })) {
                ViewThatFits(in: .horizontal) {
                    Text(L10n.tr("程序坞入口", "Dock icon")).fixedSize()
                    ManagerSymbol("dock.rectangle")
                }
            }
                .toggleStyle(.switch).controlSize(.small)
                .accessibilityLabel(L10n.tr("程序坞入口", "Dock icon"))
                .disabled(dock.busy)
                .help(L10n.tr("运行时在程序坞中显示访达增强。", "Show the File Browser in the Dock while Mac Manager runs."))
            ShortcutSettingsLink(source: .fileBrowser)
            Button { ManagerStatus.shared.open(.finderActions) } label: {
                ViewThatFits(in: .horizontal) {
                    if wide {
                        Label(SidebarItem.finderActions.title, managerSymbol: "cursorarrow.click.2").fixedSize()
                    }
                    ManagerSymbol("cursorarrow.click.2")
                }
            }.buttonStyle(ToolActionStyle(.secondary, compact: true))
                .accessibilityLabel(SidebarItem.finderActions.title).help(SidebarItem.finderActions.title)
        }.padding(.horizontal, 10).padding(.vertical, 7).toolSurface()
    }

    private var layoutPicker: some View {
        HStack(spacing: 3) {
            ForEach([1, 2, 4], id: \.self) { count in
                let selected = workspace.layout == count
                let title = count == 1 ? L10n.tr("单窗格", "Single pane")
                    : count == 2 ? L10n.tr("双窗格", "Two panes") : L10n.tr("四窗格", "Four panes")
                Button { if !selected { workspace.layout = count } } label: {
                    ManagerSymbol(count == 1 ? "rectangle" : count == 2 ? "rectangle.split.2x1" : "square.grid.2x2")
                        .font(.system(size: 14, weight: .medium))
                        .frame(width: 35, height: 26)
                        .foregroundStyle(selected ? .white : Color.managerMuted)
                        .background {
                            if selected { RoundedRectangle(cornerRadius: 8).fill(ManagerTheme.current.actionGradient) }
                        }.contentShape(Rectangle())
                }
                .buttonStyle(.plain).modifier(ToolFeedback(radius: 8, tint: .managerAccent))
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityLabel(title).help(title)
            }
        }.padding(3).background(.primary.opacity(0.052), in: RoundedRectangle(cornerRadius: 11))
        .accessibilityElement(children: .contain).accessibilityLabel(L10n.tr("窗格布局", "Pane layout"))
    }

    private var locationsPanel: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 3) {
                    Text(L10n.tr("常用位置", "Locations")).font(.callout.weight(.semibold))
                        .foregroundStyle(Color.managerMuted).padding(.leading, 8).padding(.bottom, 4)
                    ForEach(locations, id: \.0) { url, icon in
                        location(url, symbol: icon)
                    }
                    Divider().padding(.vertical, 8)
                    HStack {
                        Text(L10n.tr("个人收藏", "Favorites")).font(.callout.weight(.semibold))
                            .foregroundStyle(Color.managerMuted)
                        Spacer()
                        let saved = workspace.bookmarks.contains(workspace.active.folder.path)
                        iconButton(saved ? "star.fill" : "star.badge.plus",
                                   saved ? L10n.tr("取消收藏", "Unfavorite") : L10n.tr("收藏当前位置", "Favorite this folder")) {
                            workspace.bookmark(workspace.active.folder)
                        }
                    }.padding(.leading, 8)
                    if workspace.bookmarks.isEmpty {
                        Text(L10n.tr("点星标收藏当前文件夹", "Star the active folder to save it here."))
                            .font(.caption).foregroundStyle(Color.managerMuted)
                            .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 8)
                    }
                    ForEach(workspace.bookmarks, id: \.self) { path in
                        let url = URL(fileURLWithPath: path)
                        location(url, symbol: "folder")
                            .contextMenu {
                                Button(L10n.tr("取消收藏", "Unfavorite")) { workspace.bookmark(url) }
                            }
                    }
                }.padding(.horizontal, 9).padding(.vertical, 14)
            }
            Divider()
            Button { NSWorkspace.shared.open(workspace.active.folder) } label: {
                Label(L10n.tr("在访达中打开", "Open in Finder"), managerSymbol: "arrow.up.forward.square")
                    .font(.callout.weight(.medium)).foregroundStyle(Color.managerAccent)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(10).contentShape(Rectangle())
            }.buttonStyle(.plain).modifier(ToolFeedback(radius: 10, tint: .managerAccent)).padding(5)
        }.toolSurface()
    }

    private func location(_ url: URL, symbol: String) -> some View {
        let current = workspace.active.folder.path == url.path
        return Button {
            if !current { workspace.active.navigate(url) }
        } label: {
            HStack(spacing: 8) {
                ManagerSymbol(symbol).frame(width: 18).foregroundStyle(Color.managerAccent)
                Text(FileManager.default.displayName(atPath: url.path)).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
            }.font(.system(size: 13, weight: current ? .semibold : .regular))
                .padding(.horizontal, 8).frame(height: 31)
                .background(Color.managerAccent.opacity(current ? 0.13 : 0), in: RoundedRectangle(cornerRadius: 9))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).modifier(ToolFeedback(radius: 9, tint: .managerAccent))
        .accessibilityAddTraits(current ? .isSelected : []).help(url.path)
    }

    private func chooseFolder() {
        let picker = NSOpenPanel()
        picker.canChooseDirectories = true
        picker.canChooseFiles = false
        picker.directoryURL = workspace.active.folder
        if picker.runModal() == .OK, let folder = picker.url { workspace.active.navigate(folder) }
    }

    private var actionTray: some View {
        let active = workspace.active
        let count = active.selection.count
        return HStack(spacing: 9) {
            if workspace.busy {
                TaskActivity(L10n.tr("处理中…", "Processing…")).frame(maxWidth: 260)
            } else {
                Text("\(active.id + 1)").font(.system(.callout, design: .rounded).weight(.bold))
                    .frame(width: 23, height: 23).foregroundStyle(Color.managerAccent)
                    .background(Color.managerAccent.opacity(0.12), in: Circle())
                VStack(alignment: .leading, spacing: 1) {
                    Text(count > 0 ? L10n.format("选中 \(count) 项", "\(count) selected") : active.folder.path)
                        .font(.callout.weight(.medium)).lineLimit(1).truncationMode(.middle).help(active.folder.path)
                    if active.isReadOnly {
                        Label(L10n.tr("只读", "Read only"), managerSymbol: "lock")
                            .font(.caption).foregroundStyle(Color.managerMuted)
                    } else {
                        Text(count > 0 ? L10n.tr("空格预览 · 回车重命名", "Space to preview · Return to rename")
                                       : L10n.tr("双击打开 · 拖动跨栏复制", "Double-click to open · Drag to copy"))
                            .fixedSize(horizontal: false, vertical: true).font(.caption).foregroundStyle(Color.managerMuted)
                    }
                }
            }
            Spacer(minLength: 0)
            Group {
                iconButton("pencil", L10n.tr("重命名", "Rename")) {
                    if active.selection.count == 1 {
                        workspace.request = FileRequest(action: .rename, urls: active.selected, destination: active.folder)
                    }
                }.disabled(count != 1 || !active.canWrite)
                iconButton("archivebox", SidebarItem.archives.title) {
                    let files = active.selected
                    ManagerStatus.shared.openTool(.archives) { $0.incomingFiles = files }
                }
                transferButton(.copy)
                transferButton(.move)
                Button {
                    workspace.request = FileRequest(action: .trash, urls: active.selected, destination: active.folder)
                } label: { ManagerSymbol("trash") }
                .buttonStyle(ToolIconStyle(destructive: true)).help(L10n.tr("移到废纸篓", "Move to Trash"))
                .accessibilityLabel(L10n.tr("移到废纸篓", "Move to Trash"))
                .disabled(!active.canWrite)
            }
            .menuStyle(.button).buttonStyle(ToolActionStyle(.secondary, compact: true))
            .disabled(workspace.busy || count == 0)
        }.padding(.horizontal, 12).padding(.vertical, 7)
        .toolSurface()
    }

    private var result: some View {
        HStack {
            TaskResultMark(systemName: workspace.failures.isEmpty ? "checkmark" : "exclamationmark.triangle",
                           tint: workspace.failures.isEmpty ? .green : .orange, size: 25)
            Text(workspace.message).lineLimit(2).help(workspace.message).textSelection(.enabled)
            if !workspace.failures.isEmpty {
                Button(L10n.tr("查看错误", "Errors")) { details = true }
                    .buttonStyle(ToolActionStyle(.secondary, compact: true))
                    .popover(isPresented: $details) {
                        ScrollView { Text(workspace.failures.joined(separator: "\n")).textSelection(.enabled).padding(16) }
                            .frame(width: 360, height: 200)
                    }
            }
            Spacer()
            iconButton("xmark", L10n.tr("关闭", "Dismiss")) { workspace.message = "" }
        }.font(.callout)
    }

    private func pane(_ index: Int) -> some View {
        BrowserPane(pane: workspace.panes[index])
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
            .toolSurface()
            .overlay(RoundedRectangle(cornerRadius: 17, style: .continuous).strokeBorder(workspace.focused == index ? Color.managerAccent.opacity(0.75) : .clear, lineWidth: 1.5).allowsHitTesting(false))
            .simultaneousGesture(TapGesture().onEnded { workspace.focused = index })
    }

    private func transferButton(_ type: FileRequest.Action) -> some View {
        Menu {
            destinationMenu(type, from: workspace.active, urls: workspace.active.selected)
        } label: {
            let symbol = type == .copy ? "doc.on.doc" : "arrow.forward.square"
            ViewThatFits(in: .horizontal) {
                Label(type == .copy ? L10n.tr("复制到", "Copy to") : L10n.tr("移动到", "Move to"),
                      managerSymbol: symbol).fixedSize()
                ManagerSymbol(symbol)
            }
        }
        .accessibilityLabel(type == .copy ? L10n.tr("复制到", "Copy to") : L10n.tr("移动到", "Move to"))
        .help(type == .copy ? L10n.tr("复制到", "Copy to") : L10n.tr("移动到", "Move to"))
        .disabled(workspace.active.selection.isEmpty || (type == .move && !workspace.active.canWrite))
    }
}

@MainActor @ViewBuilder
private func creationItems(in pane: FilePane) -> some View {
    let workspace = FileWorkspace.shared
    let create: (FileRequest.Action) -> Void = { action in
        guard !workspace.busy, pane.canWrite else { return }
        workspace.focused = pane.id
        workspace.request = FileRequest(action: action, urls: [], destination: pane.folder)
    }
    Button(L10n.tr("新建文件夹", "New folder")) { create(.folder) }.disabled(!pane.canWrite)
    Button(L10n.tr("新建文本文件", "New text file")) { create(.text) }.disabled(!pane.canWrite)
}

@MainActor @ViewBuilder
private func destinationMenu(_ type: FileRequest.Action, from pane: FilePane, urls: [URL]) -> some View {
    let workspace = FileWorkspace.shared
    ForEach(workspace.panes.prefix(workspace.layout).filter { $0.id != pane.id }) { dest in
        let suffix = dest.isReadOnly ? " · " + L10n.tr("只读", "Read only") : ""
        Button("\(dest.id+1)  " + dest.folder.path + suffix) {
            workspace.request = FileRequest(action: type, urls: urls, destination: dest.folder)
        }.disabled(!dest.canWrite)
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
        ManagerSymbol(symbol)
    }.buttonStyle(ToolIconStyle(compact: true)).help(title).accessibilityLabel(title)
}

private struct BrowserPane: View {
    @Bindable var pane: FilePane
    private let workspace = FileWorkspace.shared
    @State private var dropping = false

    var body: some View {
        let files = pane.matches
        VStack(spacing: 0) {
            controls(hasFiles: !files.isEmpty)
            if pane.tabs.count > 1 { tabs }
            Divider()
            List(files, selection: $pane.selection) { item in
                HStack(spacing: 8) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: item.id.path))
                        .resizable().frame(width: 22, height: 22)
                    Text(item.name).font(.system(size: 13, weight: item.folder ? .medium : .regular)).lineLimit(1).truncationMode(.middle).help(item.name)
                    Spacer(minLength: 1)
                    if item.link { ManagerSymbol("arrow.turn.up.right").font(.caption) }
                    if pane.order == .newest, let date = item.modified {
                        Text(date, style: .date).foregroundStyle(.secondary).font(.caption)
                    } else if !item.folder {
                        Text(item.byteLabel).foregroundStyle(.secondary).font(.caption.monospacedDigit())
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 27).contentShape(Rectangle())
                .tag(item.id)
                .draggable(item.id)
            }
            .listStyle(.plain).scrollContentBackground(.hidden)
            .background(Color.managerPanel.opacity(0.22))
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
                guard !workspace.busy, pane.canWrite, let first = pane.selected.first else { return .ignored }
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
                if pane.loading && files.isEmpty {
                    TaskActivity(L10n.tr("正在读取目录…", "Reading folder…"))
                        .frame(maxWidth: 260).padding(.horizontal, 14).allowsHitTesting(false)
                } else if files.isEmpty {
                    if !pane.error.isEmpty {
                        HStack(spacing: 8) {
                            Text(pane.error).lineLimit(2).font(.callout).help(pane.error)
                            Button(L10n.tr("重试", "Retry")) { pane.reload() }
                                .buttonStyle(ToolActionStyle(.secondary, compact: true)).fixedSize()
                        }.padding(.horizontal, 12)
                    } else if !pane.query.isEmpty {
                        Button { pane.query = "" } label: {
                            Label(L10n.tr("无匹配项，清空筛选", "No matches · Clear filter"), managerSymbol: "xmark.circle")
                        }.buttonStyle(ToolActionStyle(.secondary, compact: true))
                    } else {
                        Label(L10n.tr("空文件夹", "Empty folder"), managerSymbol: "folder")
                            .font(.callout).foregroundStyle(Color.managerMuted).allowsHitTesting(false)
                    }
                }
            }
            Divider()
            footer(files.count)
        }
        .overlay { if dropping && pane.canWrite { RoundedRectangle(cornerRadius: 17, style: .continuous).strokeBorder(Color.managerAccent, lineWidth: 3).allowsHitTesting(false) } }
        .dropDestination(for: URL.self) { urls, _ in
            guard !workspace.busy, pane.canWrite, !urls.isEmpty, urls.allSatisfy(\.isFileURL) else { return false }
            workspace.request = FileRequest(action: .copy, urls: urls, destination: pane.folder)
            return true
        } isTargeted: { dropping = $0 && pane.canWrite && !workspace.busy }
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
                                    .frame(minWidth: 52, maxWidth: 122, minHeight: 27)
                                    .contentShape(Rectangle())
                            }
                            .modifier(ToolFeedback(radius: 6, tint: .managerAccent))
                            .help(tab.location.path).accessibilityLabel(tab.location.path)
                            .accessibilityAddTraits(i == pane.index ? .isSelected : [])
                            iconButton("xmark", L10n.tr("关闭标签", "Close tab")) { pane.closeTab(i) }
                                .accessibilityValue(tab.location.lastPathComponent)
                        }
                        .buttonStyle(.plain).font(.caption).padding(.leading, 6)
                        .background(Color.managerAccent.opacity(i == pane.index ? 0.18 : 0.03), in: RoundedRectangle(cornerRadius: 6))
                        .id(tab.id)
                    }
                }.padding(.horizontal, 9).padding(.bottom, 5)
            }
            .onChange(of: pane.tabs[pane.index].id, initial: true) { _, activeID in
                proxy.scrollTo(activeID)
            }
        }
    }

    private func controls(hasFiles: Bool) -> some View {
        let isActive = pane.id == workspace.focused
        return HStack(spacing: 1) {
            Text("\(pane.id + 1)").font(.system(.callout, design: .rounded).weight(.bold))
                .frame(width: 22, height: 22)
                .foregroundStyle(isActive ? .white : Color.managerMuted)
                .background(isActive ? Color.managerFill : .secondary.opacity(0.10), in: Circle())
                .padding(.trailing, 4)
            iconButton("chevron.backward", L10n.tr("后退", "Back")) { pane.travel(back: true) }
                .disabled(pane.tabs[pane.index].back.isEmpty)
            iconButton("chevron.forward", L10n.tr("前进", "Forward")) { pane.travel(back: false) }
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
            }.menuStyle(.borderlessButton).frame(minWidth: 42, maxWidth: .infinity).help(pane.folder.path)
                .accessibilityLabel(pane.folder.path)
            if pane.isReadOnly {
                ManagerSymbol("lock").font(.caption).foregroundStyle(Color.managerMuted)
                    .accessibilityLabel(L10n.tr("只读", "Read only")).help(L10n.tr("只读", "Read only"))
            }
            if pane.loading && hasFiles {
                TaskSpinner(size: 13).padding(.trailing, 4)
                    .accessibilityLabel(L10n.tr("正在读取目录…", "Reading folder…"))
            }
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
                Button(L10n.tr("打开图片…", "Open images…")) { ImageViewer.shared.choose() }
                Button(L10n.tr("在终端中打开", "Open in Terminal")) { openTerminal(pane.folder) }
                Button(L10n.tr("刷新", "Refresh")) { pane.reload() }.disabled(pane.loading)
            } label: { Image(systemName: "ellipsis.circle") }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width: 26, height: 26)
                .modifier(ToolFeedback(radius: 7, tint: .managerAccent))
                .accessibilityLabel(L10n.tr("窗格选项", "Pane options"))
                .help(L10n.tr("窗格选项", "Pane options"))
        }.padding(.horizontal, 9).frame(height: 40)
            .background(LinearGradient(colors: [Color.managerAccent.opacity(isActive ? 0.13 : 0.03), .clear], startPoint: .leading, endPoint: .trailing))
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
            ToolSearchField(L10n.tr("筛选", "Filter"), text: $pane.query)
            iconButton("arrow.clockwise", L10n.tr("刷新", "Refresh")) { pane.reload() }
                .disabled(pane.loading)
            let counter = pane.selection.isEmpty ? L10n.format("\(count) 项", "\(count) items")
                : L10n.format("选中 \(pane.selection.count) 项", "\(pane.selection.count) selected")
            ViewThatFits(in: .horizontal) {
                Text(counter).fixedSize()
                Text((pane.selection.isEmpty ? count : pane.selection.count).formatted()).fixedSize()
            }
            .font(.caption.monospacedDigit()).foregroundStyle(Color.managerMuted)
            .accessibilityLabel(counter).help(counter)
            iconButton("eye", L10n.tr("快速预览", "Quick Look")) { workspace.preview = pane.selected.first }
                .disabled(pane.selection.isEmpty)
        }.padding(.horizontal, 8).frame(height: 42)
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
            let images = urls.filter { !$0.hasDirectoryPath && ImageViewer.supports($0) }
            if !images.isEmpty {
                Button {
                    ImageViewer.shared.open(images)
                } label: {
                    Label(L10n.format("图片预览（\(images.count) 张）", "Image Viewer (\(images.count))"),
                          managerSymbol: SidebarItem.imageViewer.icon)
                }
            }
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
                .disabled(workspace.busy || !pane.canWrite)
            if urls.count == 1 {
                Button(L10n.tr("重命名", "Rename")) { workspace.request = FileRequest(action: .rename, urls: urls, destination: pane.folder) }
                    .disabled(workspace.busy || !pane.canWrite)
            }
            Button(L10n.tr("压缩或解压", "Compress or extract")) {
                ManagerStatus.shared.openTool(.archives) { $0.incomingFiles = urls }
            }.disabled(workspace.busy)
            Divider()
            Button(L10n.tr("移到废纸篓", "Move to Trash"), role: .destructive) {
                workspace.request = FileRequest(action: .trash, urls: urls, destination: pane.folder)
            }.disabled(workspace.busy || !pane.canWrite)
        }
    }
}

private struct BrowserConfirmation: View {
    let action: FileRequest
    @State private var name = ""
    @State private var checkedAccess = false
    @State private var readOnlyLocation: URL?
    @FocusState private var naming: Bool
    @Environment(\.dismiss) private var dismiss

    private var validName: Bool {
        guard action.initialName != nil else { return true }
        let component = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return !component.isEmpty && component != "." && component != ".."
            && !component.contains("/") && !component.contains(":") && !component.contains("\0")
    }

    private var symbol: String {
        switch action.action {
        case .copy: "doc.on.doc"
        case .move: "arrow.forward.square"
        case .folder: "folder.badge.plus"
        case .text: "doc.badge.plus"
        case .rename: "pencil"
        case .trash: "trash"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack(spacing: 10) {
                ManagerSymbol(symbol)
                    .accessibilityHidden(true)
                    .font(.title3).frame(width: 34, height: 34)
                    .foregroundStyle(action.action == .trash ? Color.red : .managerAccent)
                    .background((action.action == .trash ? Color.red : .managerAccent).opacity(0.12),
                                in: RoundedRectangle(cornerRadius: 10))
                Text(action.title).font(.headline)
            }
            if action.initialName != nil {
                TextField(L10n.tr("文件名", "File name"), text: $name)
                    .textFieldStyle(.roundedBorder).focused($naming)
                if !validName {
                    Label(L10n.tr("文件名无效。", "Invalid file name."), managerSymbol: "exclamationmark.triangle")
                        .font(.callout).foregroundStyle(.orange)
                }
            }
            if !action.urls.isEmpty {
                Text(action.urls.prefix(5).map(\.lastPathComponent).joined(separator: "\n"))
                    .lineLimit(5).font(.callout).truncationMode(.middle)
                if action.urls.count > 5 {
                    Text(L10n.format("共 \(action.urls.count) 项", "\(action.urls.count) items in total"))
                        .font(.callout.monospacedDigit()).foregroundStyle(Color.managerMuted)
                }
            }
            if action.action != .trash {
                Label(action.destination.path, managerSymbol: "folder")
                    .font(.callout.weight(.medium)).foregroundStyle(Color.managerAccent)
                    .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.managerAccent.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                    .lineLimit(3).truncationMode(.middle).help(action.destination.path).textSelection(.enabled)
                if action.initialName == nil, readOnlyLocation == nil {
                    Text(L10n.tr("同名时自动编号，不覆盖现有文件。", "Conflicts are numbered to keep both copies."))
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            if let readOnlyLocation {
                Label(L10n.tr("只读", "Read only") + " · " + readOnlyLocation.path, managerSymbol: "lock")
                    .font(.callout).foregroundStyle(.orange).lineLimit(2).truncationMode(.middle)
                    .help(readOnlyLocation.path)
            }
            HStack {
                Spacer()
                Button(L10n.tr("取消", "Cancel")) { dismiss() }
                    .keyboardShortcut(.cancelAction).buttonStyle(ToolActionStyle(.secondary))
                Button(action.title) { FileWorkspace.shared.perform(action, name: name) }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(ToolActionStyle(action.action == .trash ? .destructive : .primary))
                    .disabled(!checkedAccess || readOnlyLocation != nil || !validName ||
                              (action.action == .rename && name.trimmingCharacters(in: .whitespacesAndNewlines) == action.initialName))
            }
        }
        .frame(width: 414).padding(22)
        .task(id: action.id) {
            checkedAccess = false
            readOnlyLocation = await action.readOnlyLocation()
            checkedAccess = true
        }
        .onAppear {
            if let initial = action.initialName {
                name = initial
                naming = true
            }
        }
    }
}
