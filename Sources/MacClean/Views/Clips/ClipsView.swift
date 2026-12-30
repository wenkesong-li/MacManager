import SwiftUI
import MacCleanKit

private enum ClipScope: Hashable {
    case all, pinned, kind(ClipEntry.Kind)
}

private extension ClipHistory {
    func matches(_ query: String, scope: ClipScope = .all) -> [ClipEntry] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return entries.filter { entry in
            switch scope {
            case .pinned where !entry.pinned: return false
            case .kind(let kind) where entry.payload.kind != kind: return false
            default: return entry.contains(term)
            }
        }.sorted { $0.pinned && !$1.pinned }
    }
}

struct ClipsView: View {
    private let history = ClipHistory.shared
    @State private var query = ""
    @State private var scope = ClipScope.all
    @State private var selection: UUID?
    @State private var copied: UUID?
    @State private var copyError: String?
    @State private var clearing = false
    @State private var managingApps = false
    @State private var pasteSettings = false
    @State private var editing: ClipLabelDraft?
    @State private var feedbackTask: Task<Void, Never>?

    var body: some View {
        let rows = history.matches(query, scope: scope)
        let selected = rows.first { $0.id == selection } ?? rows.first
        VStack(spacing: 14) {
            ToolHeadingLayout(spacing: 9) {
                ToolHeader(item: .clips, subtitle: history.enabled
                    ? L10n.tr("正在记录 · 仅保存在内存中", "Recording · In memory only")
                    : L10n.tr("已暂停 · 不读取剪贴板内容", "Paused · Clipboard contents are not read"))
                ShortcutSettingsLink()
                Button { DesktopTools.shared.toggleClipboard() } label: {
                    Label(ShortcutCenter.shared.active(.clips)?.display ?? L10n.tr("快捷面板", "Quick panel"),
                          managerSymbol: "rectangle.on.rectangle")
                }
                .buttonStyle(ToolActionStyle(.secondary, compact: true))
                .accessibilityLabel(L10n.tr("打开剪贴板快捷面板", "Open clipboard panel"))
                .help(ShortcutCenter.shared.hint(.clips, label: L10n.tr("打开剪贴板快捷面板", "Open clipboard panel")))
                if !history.entries.isEmpty {
                    Button { clearing = true } label: {
                        Label(L10n.tr("清空", "Clear"), managerSymbol: "trash")
                    }.buttonStyle(ToolActionStyle(.secondary))
                }
                if history.enabled || !history.entries.isEmpty { ClipRecordButton() }
            }
            if history.entries.isEmpty {
                FitOrScroll { ClipEmptyView(compact: false) }
            } else {
                FilterToolbar(filterFirst: false, searchWidth: 205) {
                    HStack(spacing: 10) {
                        ToolSearchField(L10n.tr("搜索内容、路径、应用或标签", "Search content, path, app or label"), text: $query)
                            .frame(minWidth: 156)
                        if !query.isEmpty {
                            Text("\(rows.count)").font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                                .accessibilityLabel(L10n.format("找到 \(rows.count) 条", "\(rows.count) matches"))
                        }
                    }
                    filters
                }
                .padding(.horizontal, 12).padding(.vertical, 9).toolSurface()
                Group {
                    if let selected {
                        GeometryReader { bounds in
                            HStack(spacing: 0) {
                                List(rows) { entry in
                                    Button { selection = entry.id } label: {
                                        ClipRow(entry: entry, selected: selected.id == entry.id)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityAddTraits(selected.id == entry.id ? .isSelected : [])
                                    .modifier(ToolFeedback(radius: 9, tint: .managerAccent))
                                    .listRowInsets(EdgeInsets())
                                    .contextMenu {
                                        Button(L10n.tr("复制", "Copy")) { copy(entry) }
                                        if entry.formatting != nil || entry.payload.kind == .files {
                                            Button(plainCopyLabel(entry)) { copy(entry, plain: true) }
                                        }
                                        Button(pinLabel(entry)) { history.togglePin(entry.id) }
                                        Button(L10n.tr("编辑标签", "Edit label")) { editing = ClipLabelDraft(entry) }
                                        if let app = entry.origin, !history.isIgnored(app.id) {
                                            Button(L10n.format("忽略来自 \(app.name) 的新复制", "Ignore new copies from \(app.name)")) {
                                                history.setIgnored(true, id: app.id)
                                            }
                                        }
                                        Divider()
                                        Button(L10n.tr("移除记录", "Remove"), role: .destructive) { history.remove(entry.id) }
                                    }
                                }
                                .listStyle(.inset).scrollContentBackground(.hidden)
                                .frame(width: min(340, max(206, bounds.size.width * 0.4)))
                                Divider()
                                detail(selected)
                                    .padding(14)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                            }
                        }
                    } else {
                        ContentUnavailableView {
                            Label(L10n.tr("没有匹配的记录", "No matching entries"), managerSymbol: "doc.text.magnifyingglass")
                        } description: {
                            Text(scope == .pinned && query.isEmpty
                                 ? L10n.tr("在记录详情中点图钉，即可将它固定在顶部。", "Use the pin in the preview to keep an entry at the top.")
                                 : L10n.tr("尝试其他关键词或切换记录类型。", "Try another search or content type."))
                        } actions: {
                            Button(L10n.tr("查看全部记录", "Show all entries")) { query = ""; scope = .all }
                                .buttonStyle(ToolActionStyle(.secondary, compact: true))
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 17)).toolSurface()
            }
            if let warning = history.warning { ClipNotice(message: warning) }
            ToolButtonFlow(spacing: 8) {
                Button { pasteSettings = true } label: {
                    Label(L10n.tr("粘贴设置", "Paste settings"), managerSymbol: "clipboard")
                }.buttonStyle(ToolActionStyle(.secondary, compact: true))
                Button { managingApps = true } label: {
                    Label(L10n.tr("忽略应用", "Ignore apps") + (history.ignoredApps.isEmpty ? "" : " · \(history.ignoredApps.count)"),
                          managerSymbol: "lock.shield")
                }
                .buttonStyle(ToolActionStyle(.secondary, compact: true))
                .help(L10n.tr("选择不记录哪些应用的复制内容", "Choose which apps to exclude from recording"))
                if history.enabled { ClipSkipButton() }
                Picker(L10n.tr("最多保留", "Keep up to"), selection: Binding(get: { history.limit }, set: history.setLimit)) {
                    ForEach(ClipHistory.limits, id: \.self) { n in
                        Text(L10n.format("\(n) 条", "\(n) items")).tag(n).disabled(n < history.pinnedCount)
                    }
                }.fixedSize().help(L10n.tr("最多使用 48 MB，优先保留置顶记录，退出时清空。", "Up to 48 MB. Pins are kept first. Cleared on quit."))
            }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 4)
        }
        .padding(.horizontal, 22).padding(.vertical, 17)
        .onAppear { history.start() }
        .onChange(of: selected?.id) { _, _ in copyError = nil }
        .onChange(of: history.entries.isEmpty) { _, empty in
            if empty {
                query = ""; scope = .all; selection = nil
                feedbackTask?.cancel()
                feedbackTask = nil
                copied = nil
            }
        }
        .sheet(isPresented: $pasteSettings) { ClipPasteSettings() }
        .sheet(isPresented: $managingApps) { ClipIgnoredApps() }
        .sheet(item: $editing) { draft in ClipLabelEditor(draft: draft) }
        .alert(L10n.tr("清空剪贴板历史？", "Clear clipboard history?"), isPresented: $clearing) {
            Button(L10n.tr("取消", "Cancel"), role: .cancel) {}
            if history.pinnedCount > 0 && history.pinnedCount < history.entries.count {
                Button(L10n.tr("保留置顶", "Keep pinned")) { history.clear(keepingPinned: true) }
            }
            Button(L10n.tr("全部清空", "Clear all"), role: .destructive) { history.clear(keepingPinned: false) }
        } message: {
            Text(L10n.tr("仅移除本应用内的历史记录。当前系统剪贴板和原文件不会改变。",
                         "This only removes app history. The current system clipboard and original files are unchanged."))
        }
    }

    private var filters: some View {
        ToolFilter(title: L10n.tr("类型", "Type"), selection: $scope, options: [
            .init(.all, L10n.tr("全部", "All"), "square.grid.2x2", count: history.entries.count),
            .init(.pinned, L10n.tr("置顶", "Pinned"), "pin", count: history.pinnedCount)
        ] + ClipEntry.Kind.allCases.map { kind in
            .init(.kind(kind), kind.title, kind.icon)
        })
    }

    private func pinLabel(_ entry: ClipEntry) -> String {
        entry.pinned ? L10n.tr("取消置顶", "Unpin") : L10n.tr("置顶", "Pin")
    }

    private func detail(_ entry: ClipEntry) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(entry.payload.kind.title).font(.headline).fixedSize(horizontal: false, vertical: true)
                if entry.formatting != nil { Text("RTF").font(.caption).foregroundStyle(.indigo) }
                Spacer()
                Text(entry.date, format: .dateTime.month().day().hour().minute()).font(.callout).foregroundStyle(.secondary)
            }
            if let app = entry.origin {
                Label(app.description, managerSymbol: "app.dashed")
                    .font(.callout).foregroundStyle(.secondary).lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .help(app.id)
            }
            Divider()
            ClipPreview(entry: entry)
            if let copyError { ClipNotice(message: copyError) }
            ToolButtonFlow(spacing: 7) {
                Button { history.togglePin(entry.id) } label: {
                    ManagerSymbol(entry.pinned ? "pin.slash" : "pin")
                }.buttonStyle(ToolIconStyle()).help(pinLabel(entry)).accessibilityLabel(pinLabel(entry))
                Button { editing = ClipLabelDraft(entry) } label: {
                    ManagerSymbol(entry.label.isEmpty ? "tag" : "tag.fill")
                }
                .buttonStyle(ToolIconStyle())
                .help(L10n.tr("编辑标签", "Edit label")).accessibilityLabel(L10n.tr("编辑标签", "Edit label"))
                Button { history.remove(entry.id) } label: { ManagerSymbol("trash") }
                    .buttonStyle(ToolIconStyle(destructive: true))
                    .help(L10n.tr("移除记录", "Remove entry")).accessibilityLabel(L10n.tr("移除记录", "Remove entry"))
                if entry.formatting != nil || entry.payload.kind == .files {
                    Button { copy(entry, plain: true) } label: {
                        ManagerSymbol(entry.payload.kind == .files ? "link" : "textformat")
                    }.buttonStyle(ToolIconStyle()).help(plainCopyLabel(entry)).accessibilityLabel(plainCopyLabel(entry))
                }
                let done = entry.id == copied
                Button { copy(entry) } label: {
                    Label(done ? L10n.tr("已复制", "Copied") : L10n.tr("复制", "Copy"),
                          managerSymbol: done ? "checkmark" : "doc.on.doc")
                }.buttonStyle(ToolActionStyle(.primary))
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func plainCopyLabel(_ entry: ClipEntry) -> String {
        entry.payload.kind == .files ? L10n.tr("复制完整路径", "Copy paths") : L10n.tr("复制纯文本", "Copy as plain text")
    }

    private func copy(_ entry: ClipEntry, plain: Bool = false) {
        guard history.copy(entry, plain: plain) else {
            copied = nil
            copyError = history.copyFailure ?? L10n.tr("复制失败，请重试。", "Copy failed. Try again.")
            return
        }
        copyError = nil
        selection = entry.id
        copied = entry.id
        feedbackTask?.cancel()
        let id = entry.id
        feedbackTask = Task {
            do { try await Task.sleep(for: .seconds(1.5)) } catch { return }
            if copied == id { copied = nil }
            feedbackTask = nil
        }
    }
}

private struct ClipRow: View {
    let entry: ClipEntry
    let selected: Bool
    var shortcut: Int?

    var body: some View {
        HStack(spacing: 10) {
            Group {
                if case .image(_, _, let thumb) = entry.payload {
                    Image(decorative: thumb, scale: 1).resizable().scaledToFill()
                } else {
                    ManagerSymbol(entry.payload.kind.icon).font(.system(size: 15, weight: .medium))
                        .foregroundStyle(entry.payload.kind == .files ? Color.teal : Color.indigo)
                }
            }
            .frame(width: 34, height: 34)
            .background(.primary.opacity(0.055))
            .clipShape(RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    if !entry.label.isEmpty {
                        ManagerSymbol("tag.fill").font(.caption).foregroundStyle(.indigo)
                    }
                    Text(verbatim: entry.label.isEmpty ? entry.title : entry.label).lineLimit(1).fontWeight(.medium)
                }
                HStack(spacing: 5) {
                    if let origin = entry.origin {
                        ViewThatFits(in: .horizontal) {
                            Text(verbatim: origin.description).fixedSize()
                            Text(verbatim: (origin.estimated ? "≈ " : "") + origin.name).lineLimit(1)
                        }
                        .help(origin.description)
                        Text("·")
                    }
                    Text(entry.date, format: .dateTime.hour().minute()).fixedSize()
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if entry.pinned { ManagerSymbol("pin.fill").font(.caption).foregroundStyle(Color.accentColor) }
            if let shortcut {
                Text("⌘\(shortcut)").font(.system(.callout, design: .rounded).weight(.medium))
                    .padding(.horizontal, 6).padding(.vertical, 3)
                    .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 5))
            }
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(selected ? Color.managerAccent.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 10))
        .overlay(alignment: .leading) {
            if selected {
                Capsule().fill(Color.managerAccent).frame(width: 3, height: 22)
                    .accessibilityHidden(true).allowsHitTesting(false)
            }
        }
        .contentShape(Rectangle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct ClipRecordButton: View {
    private let history = ClipHistory.shared

    var body: some View {
        Button { history.setEnabled(!history.enabled) } label: {
            Label(history.enabled ? L10n.tr("暂停记录", "Pause") : L10n.tr("开启记录", "Start recording"),
                  managerSymbol: history.enabled ? "pause.fill" : "play.fill")
        }
        .buttonStyle(ToolActionStyle(history.enabled ? .secondary : .primary))
        .help(L10n.tr("仅记录开启后新复制的内容，暂停时保留本次历史。",
                      "Only new copies are recorded. Pausing keeps this session's entries."))
    }
}

private struct ClipEmptyView: View {
    let compact: Bool
    private let history = ClipHistory.shared

    var body: some View {
        VStack(spacing: compact ? 10 : 14) {
            ManagerSymbol(history.enabled ? "doc.on.clipboard.fill" : "clipboard")
                .font(.system(size: compact ? 27 : 38, weight: .medium))
                .foregroundStyle(Color.managerAccent)
                .frame(width: compact ? 54 : 74, height: compact ? 54 : 74)
                .background(Color.managerAccent.opacity(0.10), in: RoundedRectangle(cornerRadius: 16))
            Text(history.enabled ? L10n.tr("等待下一次复制", "Waiting for your next copy")
                 : L10n.tr("保存最近复制的内容", "Keep your recent copies"))
                .font(.title3.bold())
            VStack(spacing: 5) {
                Text(L10n.tr("只记录开启后复制的文本、图片和文件路径。", "Only new text, images and file paths are recorded."))
                Text(L10n.tr("会跳过标记为私密的内容，复制敏感信息前请暂停。",
                             "Private clipboard items are skipped. Pause before copying sensitive data."))
                if compact {
                    Text(L10n.tr("退出应用后历史清空。", "History is cleared on quit."))
                }
            }
            .font(.callout).foregroundStyle(.secondary)
            .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            if !history.enabled { ClipRecordButton() }
        }
        .padding(14).frame(maxWidth: .infinity, maxHeight: .infinity).toolSurface()
    }
}

private struct ClipSearch: View {
    @Binding var query: String
    @FocusState private var searching: Bool

    var body: some View {
        HStack(spacing: 8) {
            ManagerSymbol("magnifyingglass")
                .foregroundStyle(searching ? Color.managerAccent : .managerMuted)
                .accessibilityHidden(true)
            TextField(L10n.tr("搜索内容、路径、应用或标签", "Search content, path, app or label"), text: $query)
                .textFieldStyle(.plain)
                .focused($searching)
                .onAppear { searching = true }
            if !query.isEmpty {
                Button { query = ""; searching = true } label: { ManagerSymbol("xmark.circle.fill") }
                    .buttonStyle(ToolIconStyle(compact: true)).accessibilityLabel(L10n.tr("清空搜索", "Clear search"))
                    .help(L10n.tr("清空搜索", "Clear search"))
            }
        }.frame(maxWidth: .infinity, minHeight: 22)
    }
}

private struct ClipNotice: View {
    let message: String

    var body: some View {
        Label(message, managerSymbol: "info.circle").font(.callout)
            .foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct ClipPreview: View {
    let entry: ClipEntry

    var body: some View {
        Group {
            switch entry.payload {
            case .text(let value):
                ScrollView {
                    Text(verbatim: String(value.prefix(16_384)))
                        .textSelection(.enabled).lineSpacing(3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if value.utf8.count > 16_384 && value.count > 16_384 {
                        Text(L10n.tr("长文本仅预览开头，复制时保留全文。", "Preview truncated. Copy includes the full text."))
                            .foregroundStyle(.secondary)
                    }
                }
            case .image(_, _, let thumbnail):
                Image(decorative: thumbnail, scale: 1).resizable().scaledToFit()
                    .accessibilityLabel(entry.title)
            case .files(let paths):
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(Array(paths.enumerated()), id: \.offset) { _, path in
                            VStack(alignment: .leading, spacing: 3) {
                                Text(verbatim: path.lastPathComponent).fontWeight(.medium)
                                Text(verbatim: (path.path as NSString).abbreviatingWithTildeInPath)
                                    .font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            }
        }
        .id(entry.id)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct ClipsQuickView: View {
    @ObservedObject private var language = InterfaceLanguage.shared
    let originalApp: NSRunningApplication?
    let onCopied: () -> Void
    private let history = ClipHistory.shared
    @State private var query = ""
    @State private var selection: UUID?
    @State private var previewing = false
    @State private var pinnedOnly = false
    @State private var message: String?

    private var paste: ClipPaste { ClipPaste(app: originalApp) }
    private var matches: [ClipEntry] { history.matches(query, scope: pinnedOnly ? .pinned : .all) }

    var body: some View {
        let rows = matches
        // Keep preview and paste tied to the same record while new copies arrive.
        let selected = rows.first { $0.id == selection } ?? (previewing ? nil : rows.first)
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                ManagerSymbol("doc.on.clipboard.fill").font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white).frame(width: 32, height: 32)
                    .background(ManagerTheme.current.actionGradient, in: RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.tr("剪贴板历史", "Clipboard history")).font(.headline).accessibilityAddTraits(.isHeader)
                    Text(L10n.tr("本次会话", "This session") + "  ·  " + String(history.entries.count))
                        .font(.caption.monospacedDigit()).foregroundStyle(Color.managerMuted)
                }.fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                ViewThatFits(in: .horizontal) {
                    quickControls.fixedSize()
                    quickControls.labelStyle(.iconOnly)
                }
            }
            if history.entries.isEmpty {
                ClipEmptyView(compact: true)
            } else {
                HStack(spacing: 6) {
                    ClipSearch(query: $query)
                        .onSubmit { if let selected { choose(selected, operation: .useDefault) } }
                        .onChange(of: query) { _, _ in resetSelection() }
                    Button { pinnedOnly.toggle(); resetSelection() } label: {
                        ManagerSymbol(pinnedOnly ? "pin.fill" : "pin")
                            .foregroundStyle(pinnedOnly ? Color.accentColor : .secondary)
                    }
                    .buttonStyle(ToolIconStyle())
                    .help(L10n.tr("仅看置顶", "Pinned only"))
                    .accessibilityLabel(L10n.tr("仅看置顶", "Pinned only"))
                    .accessibilityAddTraits(pinnedOnly ? .isSelected : [])
                    Button { togglePreview(selected) } label: {
                        ManagerSymbol(previewing ? "list.bullet" : "eye")
                    }
                    .buttonStyle(ToolIconStyle()).disabled(selected == nil && !previewing)
                    .help(L10n.tr("切换预览", "Toggle preview") + " ⌘Y")
                    .accessibilityAddTraits(previewing ? .isSelected : [])
                    .accessibilityLabel(L10n.tr("切换预览", "Toggle preview"))
                }.padding(7).toolSurface()
                if previewing, let selected {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text(selected.label.isEmpty ? selected.title : selected.label)
                                .font(.headline).lineLimit(1)
                            Spacer(minLength: 0)
                            Text("\((rows.firstIndex { $0.id == selected.id } ?? 0) + 1) / \(rows.count)")
                                .font(.caption).foregroundStyle(.secondary).fixedSize()
                        }
                        Divider()
                        ClipPreview(entry: selected)
                    }.padding(12).toolSurface()
                } else {
                    list(rows, selected: selected)
                }
                if let message { ClipNotice(message: message) }
                if let selected { actions(selected) }
                HStack(spacing: 6) {
                    Toggle(L10n.tr("选中即粘贴", "Paste on select"), isOn: Binding(
                        get: { history.pasteOnSelect }, set: history.setPasteOnSelect))
                        .toggleStyle(.switch).controlSize(.small)
                    Spacer(minLength: 0)
                    Text(history.pasteOnSelect ? paste.title : L10n.tr("↑↓ 选择   ↩ 复制   ⌥↩ 粘贴   ⌘Y 预览", "↑↓ Select   ↩ Copy   ⌥↩ Paste   ⌘Y Preview"))
                        .font(.caption).foregroundStyle(Color.managerMuted).multilineTextAlignment(.trailing)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if let warning = history.warning { ClipNotice(message: warning) }
        }
        .padding(14)
        .background(ClipPanelKeys(perform: handle))
        .environment(\.locale, Locale(identifier: language.resolved.localeIdentifier))
        .environment(\.layoutDirection, language.resolved.isRightToLeft ? .rightToLeft : .leftToRight)
        .onChange(of: selected?.id) { _, id in
            if id == nil && previewing { resetSelection() }
        }
        .onChange(of: history.pinnedCount) { _, count in if count == 0 { pinnedOnly = false } }
        .onChange(of: history.entries.isEmpty) { _, empty in
            if empty { selection = nil; message = nil; previewing = false; query = "" }
        }
    }

    private var quickControls: some View {
        HStack(spacing: 7) {
            if history.enabled { ClipSkipButton() }
            if history.enabled || !history.entries.isEmpty { ClipRecordButton() }
        }
    }

    private func resetSelection() {
        selection = nil
        previewing = false
        message = nil
    }

    private func togglePreview(_ entry: ClipEntry?) {
        if previewing { previewing = false }
        else if let entry {
            selection = entry.id
            previewing = true
        }
    }

    private func list(_ rows: [ClipEntry], selected: ClipEntry?) -> some View {
        ScrollViewReader { proxy in
            List(Array(rows.enumerated()), id: \.element.id) { index, entry in
                Button { choose(entry, operation: .forClick()) } label: {
                    ClipRow(entry: entry, selected: selected?.id == entry.id,
                            shortcut: index < 9 ? index + 1 : nil)
                }
                .id(entry.id)
                .listRowInsets(EdgeInsets()).buttonStyle(.plain)
                .modifier(ToolFeedback(radius: 9, tint: .managerAccent))
                .contextMenu {
                    Button(L10n.tr("预览", "Preview")) { togglePreview(entry) }
                    Button(L10n.tr("复制", "Copy")) { choose(entry, operation: .copy) }
                    Button(L10n.tr("粘贴", "Paste")) { choose(entry, operation: .paste) }
                    if let label = entry.plainAction {
                        Button(label) { choose(entry, operation: .plain) }
                    }
                    Divider()
                    Button(pinLabel(entry)) { pin(entry) }
                    Button(L10n.tr("移除记录", "Remove"), role: .destructive) { history.remove(entry.id) }
                }
            }
            .listStyle(.inset).scrollContentBackground(.hidden).toolSurface()
            .onChange(of: selected?.id, initial: true) { _, id in
                if let id { proxy.scrollTo(id) }
            }
            .overlay {
                if rows.isEmpty {
                    VStack(spacing: 8) {
                        Label(L10n.tr("无匹配记录", "No matches"), managerSymbol: "magnifyingglass")
                            .foregroundStyle(Color.managerMuted)
                        Button(L10n.tr("查看全部记录", "Show all entries")) {
                            query = ""
                            pinnedOnly = false
                            resetSelection()
                        }
                        .buttonStyle(ToolActionStyle(.secondary, compact: true))
                    }
                }
            }
        }
    }

    private func pinLabel(_ entry: ClipEntry) -> String {
        entry.pinned ? L10n.tr("取消置顶", "Unpin") : L10n.tr("置顶", "Pin")
    }

    private func actions(_ entry: ClipEntry) -> some View {
        HStack(spacing: 7) {
            Button { pin(entry) } label: {
                ManagerSymbol(entry.pinned ? "pin.slash" : "pin")
            }.buttonStyle(ToolIconStyle()).help(pinLabel(entry) + " ⌥P").accessibilityLabel(pinLabel(entry))
            Button { history.remove(entry.id) } label: { ManagerSymbol("trash") }
                .buttonStyle(ToolIconStyle(destructive: true))
                .help(L10n.tr("移除记录", "Remove entry") + " ⌥⌫").accessibilityLabel(L10n.tr("移除记录", "Remove entry"))
            Spacer(minLength: 0)
            if let label = entry.plainAction {
                Button { choose(entry, operation: .plain) } label: {
                    ViewThatFits(in: .horizontal) {
                        Text(label).fixedSize()
                        ManagerSymbol(entry.payload.kind == .files ? "link" : "textformat")
                    }
                }
                .buttonStyle(ToolActionStyle(.secondary, compact: true))
                .help(label + " ⌥⇧↩").accessibilityLabel(label)
            }
            Button(L10n.tr("复制", "Copy")) { choose(entry, operation: .copy) }
                .buttonStyle(ToolActionStyle(history.pasteOnSelect ? .secondary : .primary, compact: true))
                .help(L10n.tr("复制", "Copy") + " ⌘↩")
            Button(L10n.tr("粘贴", "Paste")) { choose(entry, operation: .paste) }
                .buttonStyle(ToolActionStyle(history.pasteOnSelect ? .primary : .secondary, compact: true))
                .help(paste.title + " ⌥↩")
        }
    }

    private func pin(_ entry: ClipEntry) {
        selection = entry.id
        history.togglePin(entry.id)
    }

    private func handle(_ command: ClipPanelKeys.Command) {
        if case .escape = command {
            if previewing { previewing = false } else { onCopied() }
            return
        }
        let rows = matches
        guard !rows.isEmpty else { return }
        let chosen = rows.firstIndex { $0.id == selection }
        guard !previewing || chosen != nil else { resetSelection(); return }
        let index = chosen ?? 0
        message = nil
        switch command {
        case .move(let delta): selection = rows[min(rows.count - 1, max(0, index + delta))].id
        case .choose(let offset, let op):
            let target = offset ?? index
            if rows.indices.contains(target) { choose(rows[target], operation: op) }
        case .preview: togglePreview(rows[index])
        case .pin: pin(rows[index])
        case .remove: history.remove(rows[index].id)
        case .escape: break
        }
    }

    private func choose(_ entry: ClipEntry, operation: ClipOperation) {
        let action = operation == .useDefault ? (history.pasteOnSelect ? ClipOperation.paste : .copy) : operation
        if action == .plain && entry.plainAction == nil {
            message = L10n.tr("图片不支持纯文本粘贴。", "Cannot paste an image as plain text.")
            return
        }
        guard history.copy(entry, plain: action == .plain) else {
            message = history.copyFailure ?? L10n.tr("复制失败，请重试。", "Copy failed. Try again.")
            return
        }
        if action != .copy {
            if let reason = paste.fallbackReason() {
                selection = entry.id
                message = L10n.format("\(reason)。已复制，按 Esc 关闭后用 ⌘V 粘贴。",
                                  "\(reason). Copied. Press Esc to close, then ⌘V to paste.")
                previewing = false
                return
            }
            paste.sendIfReady(history: history)
        }
        onCopied()
    }
}
