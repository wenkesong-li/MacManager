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
    @State private var failed = false
    @State private var clearing = false

    var body: some View {
        let rows = history.matches(query, scope: scope)
        let selected = rows.first { $0.id == selection } ?? rows.first
        VStack(spacing: 14) {
            HStack(spacing: 10) {
                ToolHeader(item: .clips, subtitle: history.enabled
                    ? L10n.tr("正在记录 · 仅保存在内存中", "Recording · In memory only")
                    : L10n.tr("已暂停 · 不读取剪贴板内容", "Paused · Clipboard contents are not read"))
                Button { DesktopTools.shared.toggleClipboard() } label: {
                    Label(DesktopTools.shared.registered.contains(.clips) ? "⌃⌥V" : L10n.tr("快捷面板", "Quick panel"),
                          systemImage: "rectangle.on.rectangle")
                }
                .buttonStyle(ToolActionStyle(.secondary, compact: true))
                .help(L10n.tr("在菜单栏与程序坞中开启全局快捷键 ⌃⌥V。", "Enable ⌃⌥V in Menu Bar & Dock."))
                if !history.entries.isEmpty {
                    Button { clearing = true } label: {
                        Label(L10n.tr("清空", "Clear"), systemImage: "trash")
                    }.buttonStyle(ToolActionStyle(.secondary))
                }
                if history.enabled || !history.entries.isEmpty { ClipRecordButton() }
            }
            if history.entries.isEmpty {
                ClipEmptyView(compact: false)
            } else {
                HStack(spacing: 12) {
                    ClipSearch(query: $query)
                    Picker("", selection: $scope) {
                        Text(L10n.tr("全部", "All") + " \(history.entries.count)").tag(ClipScope.all)
                        Text(L10n.tr("置顶", "Pinned") + " \(history.pinnedCount)").tag(ClipScope.pinned)
                        ForEach(ClipEntry.Kind.allCases, id: \.self) { kind in
                            Text(kind.title).tag(ClipScope.kind(kind))
                        }
                    }.labelsHidden().frame(width: 120).accessibilityLabel(L10n.tr("类型", "Type"))
                }
                .padding(.horizontal, 12).padding(.vertical, 10).toolSurface()
                Group {
                    if let selected {
                        GeometryReader { bounds in
                            HStack(spacing: 0) {
                                List(rows) { entry in
                                    Button { selection = entry.id } label: {
                                        ClipRow(entry: entry, selected: selected.id == entry.id)
                                    }
                                    .buttonStyle(.plain)
                                    .listRowInsets(EdgeInsets())
                                    .contextMenu {
                                        Button(L10n.tr("复制", "Copy")) { copy(entry) }
                                        Button(pinLabel(entry)) { history.togglePin(entry.id) }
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
                        ContentUnavailableView(L10n.tr("没有匹配的记录", "No matching entries"),
                                               systemImage: "doc.text.magnifyingglass")
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 17)).toolSurface()
            }
            if let warning = history.warning { ClipNotice(message: warning) }
            HStack(spacing: 12) {
                Image(systemName: "lock.shield").foregroundStyle(.secondary)
                Text(L10n.tr("退出应用后清空，包括置顶记录", "Quitting clears all entries, including pins"))
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Picker(L10n.tr("最多保留", "Keep up to"), selection: Binding(get: { history.limit }, set: history.setLimit)) {
                    ForEach(ClipHistory.limits, id: \.self) { n in
                        Text(L10n.tr("\(n) 条", "\(n) items")).tag(n).disabled(n < history.pinnedCount)
                    }
                }.fixedSize().help(L10n.tr("最多使用 48 MB，优先保留置顶记录", "Up to 48 MB. Pinned items are kept first."))
            }.padding(.horizontal, 4)
        }
        .padding(24)
        .onAppear { history.start() }
        .onChange(of: selected?.id) { _, _ in failed = false }
        .onChange(of: history.entries.isEmpty) { _, empty in
            if empty { query = ""; scope = .all; selection = nil }
        }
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

    private func pinLabel(_ entry: ClipEntry) -> String {
        entry.pinned ? L10n.tr("取消置顶", "Unpin") : L10n.tr("置顶", "Pin")
    }

    private func detail(_ entry: ClipEntry) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(entry.payload.kind.title).font(.headline)
                Spacer()
                Text(entry.date, format: .dateTime.month().day().hour().minute()).font(.callout).foregroundStyle(.secondary)
            }
            Divider()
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
            if failed { ClipNotice(message: L10n.tr("复制失败，请重试。", "Copy failed. Try again.")) }
            HStack(spacing: 8) {
                Button { history.togglePin(entry.id) } label: {
                    Image(systemName: entry.pinned ? "pin.slash" : "pin")
                }.buttonStyle(ToolIconStyle()).help(pinLabel(entry)).accessibilityLabel(pinLabel(entry))
                Button { history.remove(entry.id) } label: { Image(systemName: "trash") }
                    .buttonStyle(ToolIconStyle(destructive: true))
                    .help(L10n.tr("移除记录", "Remove entry")).accessibilityLabel(L10n.tr("移除记录", "Remove entry"))
                Spacer(minLength: 0)
                let done = entry.id == copied
                Button { copy(entry) } label: {
                    Label(done ? L10n.tr("已复制", "Copied") : L10n.tr("复制", "Copy"),
                          systemImage: done ? "checkmark" : "doc.on.doc")
                }.buttonStyle(ToolActionStyle(.primary))
            }
        }
    }

    private func copy(_ entry: ClipEntry) {
        failed = !history.copy(entry)
        guard !failed else { return }
        selection = entry.id
        copied = entry.id
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            if copied == entry.id { copied = nil }
        }
    }
}

private struct ClipRow: View {
    let entry: ClipEntry
    let selected: Bool

    var body: some View {
        HStack(spacing: 10) {
            Group {
                if case .image(_, _, let thumb) = entry.payload {
                    Image(decorative: thumb, scale: 1).resizable().scaledToFill()
                } else {
                    Image(systemName: entry.payload.kind.icon).font(.system(size: 15, weight: .medium))
                        .foregroundStyle(entry.payload.kind == .files ? Color.teal : Color.indigo)
                }
            }
            .frame(width: 34, height: 34)
            .background(.primary.opacity(0.055))
            .clipShape(RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: entry.title).lineLimit(1).fontWeight(.medium)
                Text(entry.date, format: .dateTime.month().day().hour().minute())
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if entry.pinned { Image(systemName: "pin.fill").font(.caption).foregroundStyle(Color.accentColor) }
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(selected ? Color.accentColor.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 10))
        .contentShape(Rectangle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct ClipRecordButton: View {
    private let history = ClipHistory.shared

    var body: some View {
        Button { history.setEnabled(!history.enabled) } label: {
            Label(history.enabled ? L10n.tr("暂停记录", "Pause") : L10n.tr("开启记录", "Start recording"),
                  systemImage: history.enabled ? "pause.fill" : "play.fill")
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
            Image(systemName: history.enabled ? "doc.on.clipboard.fill" : "clipboard")
                .font(.system(size: compact ? 27 : 38, weight: .medium))
                .foregroundStyle(.indigo.gradient)
                .frame(width: compact ? 54 : 74, height: compact ? 54 : 74)
                .background(.indigo.opacity(0.09), in: RoundedRectangle(cornerRadius: 19))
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
    var focusOnAppear = false
    @FocusState private var searching: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(L10n.tr("搜索文本、文件名或路径", "Search text, file name or path"), text: $query)
                .textFieldStyle(.plain)
                .focused($searching)
                .onAppear { if focusOnAppear { searching = true } }
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain).accessibilityLabel(L10n.tr("清空搜索", "Clear search"))
            }
        }.frame(maxWidth: .infinity, minHeight: 22)
    }
}

private struct ClipNotice: View {
    let message: String

    var body: some View {
        Label(message, systemImage: "info.circle").font(.callout)
            .foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ClipsQuickView: View {
    let onCopied: () -> Void
    private let history = ClipHistory.shared
    @State private var query = ""
    @State private var failed = false

    var body: some View {
        let rows = history.matches(query)
        VStack(spacing: 12) {
            HStack {
                Label(L10n.tr("剪贴板历史", "Clipboard history"), systemImage: "doc.on.clipboard")
                    .font(.headline)
                Spacer()
                if history.enabled || !history.entries.isEmpty { ClipRecordButton() }
            }
            if history.entries.isEmpty {
                ClipEmptyView(compact: true)
            } else {
                ClipSearch(query: $query, focusOnAppear: true).padding(8).toolSurface()
                    .onSubmit { if let first = rows.first { copy(first) } }
                List(rows) { entry in
                    Button { copy(entry) } label: {
                        ClipRow(entry: entry, selected: rows.first?.id == entry.id)
                    }
                    .listRowInsets(EdgeInsets()).buttonStyle(.plain)
                }
                .listStyle(.inset).scrollContentBackground(.hidden).toolSurface()
                .overlay {
                    if rows.isEmpty { Text(L10n.tr("无匹配记录", "No matches")).foregroundStyle(.secondary) }
                }
                Text(L10n.tr("点击记录或按回车复制首项，再按 ⌘V 粘贴。", "Click an item or press Return for the first, then ⌘V to paste."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let warning = history.warning { ClipNotice(message: warning) }
            if failed { ClipNotice(message: L10n.tr("复制失败，请重试。", "Copy failed. Try again.")) }
        }
        .padding(14)
        .onAppear { query = ""; failed = false }
        .onDisappear { query = ""; failed = false }
    }

    private func copy(_ entry: ClipEntry) {
        failed = !history.copy(entry)
        if !failed { query = ""; onCopied() }
    }
}
