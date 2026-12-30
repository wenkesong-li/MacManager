import AppKit
import MacCleanKit
import QuickLook
import SwiftUI

/// The map combines its long tail into one cell. The list and its search
/// always work on all immediate children, including zero-byte items.
struct SpaceLensResults: View {
    enum Mode { case chart, list, changes }

    private struct Filter: Equatable {
        var query = ""
        var category: FileTypeCategory?
        var byName = false

        nonisolated func apply(to nodes: [TreemapNode]) async throws -> [TreemapNode] {
            let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
            var result = [TreemapNode]()
            for node in nodes {
                try Task.checkCancellation()
                if let category, node.fileTypeCategory != category { continue }
                if !term.isEmpty, !node.name.localizedStandardContains(term) { continue }
                result.append(node)
            }
            if byName { result.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending } }
            return result
        }
    }

    let report: SpaceLensReport
    @Environment(\.colorScheme) private var scheme
    @Binding var mode: Mode
    let inspectFolder: (URL) -> Void
    let rescan: () -> Void

    @State private var filter = Filter()
    @State private var applied = Filter()
    @State private var matches: [TreemapNode] = []
    @State private var revealTail = false
    @State private var preview: URL?

    private var visible: [TreemapNode] { filter == Filter() ? report.current.nodes : matches }
    private var root: URL { report.current.identity.root }
    private var finderTitle: String { L10n.tr("在访达中显示", "Reveal in Finder") }
    private var previewTitle: String { L10n.tr("预览文件", "Preview file") }
    private var partialMessage: String {
        L10n.tr("本次扫描不完整，暂不比较占用变化。", "Partial scan. Space changes are unavailable.")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                ToolFilter(title: SidebarItem.spaceLens.title, selection: $mode, options: [
                    .init(.chart, L10n.tr("矩形图", "Treemap", "Карта"), "rectangle.split.3x3"),
                    .init(.list, L10n.tr("列表", "List", "Список"), "list.bullet", count: report.current.nodes.count),
                    .init(.changes, L10n.tr("占用变化", "Space changes"), "chart.line.uptrend.xyaxis",
                          count: report.previousDate == nil ? nil : report.changes.count)
                ])
                Spacer(minLength: 4)
                Button { NSWorkspace.shared.activateFileViewerSelecting([root]) } label: { ManagerSymbol("folder") }
                    .buttonStyle(ToolIconStyle()).accessibilityLabel(finderTitle).help(finderTitle)
            }
            if report.current.partial && mode != .changes {
                Label(partialMessage, managerSymbol: "exclamationmark.triangle").font(.callout)
                    .fixedSize(horizontal: false, vertical: true).foregroundStyle(Color.managerMuted)
            }
            switch mode {
            case .chart: chart
            case .list: list
            case .changes: changes
            }
        }
        .padding(.horizontal, 20).padding(.bottom, 18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .quickLookPreview($preview)
    }

    @ViewBuilder private var chart: some View {
        if report.current.bytes == 0 {
            ToolEmptyState(L10n.tr("没有可显示的文件", "No files to display"), symbol: "folder")
        } else {
            GeometryReader { geo in
                let bounds = CGRect(origin: .zero, size: geo.size)
                let layout = SquarifiedTreemap.layout(nodes: report.chart, in: bounds)
                ZStack(alignment: .topLeading) {
                    ForEach(layout) { item in treemapCell(item) }
                }.frame(width: bounds.width, height: bounds.height)
            }
            .clipped()
            HStack(spacing: 8) {
                // The aggregate can be smaller than a click target or
                // contain only zero-byte files. Always offer a list link.
                if let tail = report.chart.last, tail.url == root {
                    Button { inspect(tail) } label: {
                        HStack(spacing: 5) {
                            ManagerSymbol("list.bullet")
                            Text(verbatim: tail.name)
                            Text(tail.formattedSize).monospacedDigit()
                            ManagerSymbol("chevron.forward").font(.caption)
                        }
                    }
                    .buttonStyle(ToolActionStyle(.secondary, compact: true))
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { categories }.fixedSize()
                    Menu { categories } label: {
                        Label(L10n.tr("文件类型", "File type"), systemImage: "line.3.horizontal.decrease.circle")
                    }
                    .menuStyle(.button).buttonStyle(ToolActionStyle(.secondary, compact: true))
                }
                Spacer(minLength: 0)
            }
        }
    }

    private var categories: some View {
        ForEach(report.categories, id: \.self) { type in
            Button {
                filter = Filter(category: type)
                mode = .list
            } label: {
                HStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 3).fill(color(for: type)).frame(width: 10, height: 10)
                    Text(type.label)
                }
                .font(.callout).padding(5).contentShape(Rectangle())
            }
            .buttonStyle(.plain).modifier(ToolFeedback(radius: 6, tint: color(for: type)))
        }
    }

    private var list: some View {
        VStack(spacing: 8) {
            ToolHeadingLayout(spacing: 8, minimumTitleWidth: 160) {
                ToolSearchField(L10n.tr("搜索文件名", "Search filenames"), text: $filter.query)
                    .frame(minWidth: 160)
                Menu {
                    Picker(L10n.tr("文件类型", "File type"), selection: $filter.category) {
                        Text(L10n.tr("全部", "All")).tag(nil as FileTypeCategory?)
                        ForEach(report.categories, id: \.self) { type in
                            Text(type.label).tag(Optional(type))
                        }
                    }.pickerStyle(.inline)
                    Divider()
                    Picker(L10n.tr("排序方式", "Sort by"), selection: $filter.byName) {
                        Text(L10n.tr("占用从大到小", "Largest first")).tag(false)
                        Text(L10n.tr("文件名", "File name")).tag(true)
                    }.pickerStyle(.inline)
                } label: {
                    Label(filter.category?.label ?? L10n.tr("筛选", "Filter"), systemImage: "line.3.horizontal.decrease.circle")
                }
                .menuStyle(.button).buttonStyle(ToolActionStyle(.secondary, compact: true))
                if filter != Filter() {
                    let clear = L10n.tr("清除筛选", "Clear filters")
                    Button { filter = Filter() } label: { ManagerSymbol("xmark.circle") }
                        .buttonStyle(ToolIconStyle(compact: true)).accessibilityLabel(clear).help(clear)
                }
            }
            if filter != applied && filter != Filter() {
                TaskSpinner(size: 22).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if visible.isEmpty {
                ToolEmptyState.search(text: filter.query)
            } else {
                ScrollViewReader { proxy in
                    List(visible, id: \.url) { node in
                        HStack(spacing: 8) {
                            Button { inspect(node) } label: {
                                HStack(spacing: 10) {
                                    itemIcon(node)
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text(verbatim: node.name).lineLimit(1).truncationMode(.middle)
                                        ProgressView(value: Double(node.size), total: Double(max(1, report.current.bytes)))
                                            .tint(color(for: node.fileTypeCategory)).accessibilityHidden(true)
                                    }
                                    Text(node.formattedSize).monospacedDigit().fixedSize()
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 7).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain).modifier(ToolFeedback(radius: 8, tint: .managerAccent))
                            .help(node.url.path)
                            fileActions(node)
                        }
                    }
                    .listStyle(.inset).scrollContentBackground(.hidden).toolSurface()
                    .onAppear {
                        if revealTail, visible.indices.contains(SpaceLensReport.chartLimit) {
                            proxy.scrollTo(visible[SpaceLensReport.chartLimit].url, anchor: .top)
                        }
                        revealTail = false
                    }
                }
            }
        }
        .task(id: filter) {
            let request = filter
            if request == Filter() {
                matches.removeAll()
                applied = request
                return
            }
            if !request.query.isEmpty { try? await Task.sleep(for: .milliseconds(120)) }
            guard !Task.isCancelled, let value = try? await request.apply(to: report.current.nodes),
                  request == filter, !Task.isCancelled else { return }
            matches = value
            applied = request
        }
    }

    @ViewBuilder private var changes: some View {
        if let date = report.previousDate, let bytes = report.previousBytes {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.tr("与上次成功扫描相比", "Since the last successful scan")).font(.headline)
                    Text(date.displayString(date: .numeric, time: .standard))
                        .foregroundStyle(Color.managerMuted).font(.caption)
                }
                Spacer()
                deltaLabel(before: bytes, after: report.current.bytes).font(.title2.weight(.semibold))
            }
            .padding(14).toolSurface()
            if report.changes.isEmpty {
                ToolEmptyState(L10n.tr("没有检测到占用变化", "No changes in space used"), symbol: "checkmark.circle")
            } else {
                List(report.changes, id: \.node.url) { change in
                    let node = change.node
                    HStack(spacing: 10) {
                        let label = HStack(spacing: 10) {
                            itemIcon(node)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(verbatim: node.name).lineLimit(1).truncationMode(.middle)
                                HStack(spacing: 5) {
                                    if let before = change.before {
                                        Text(FileSizeFormatter.format(before))
                                    } else { Text(L10n.tr("新增", "Added")) }
                                    ManagerSymbol("arrow.forward")
                                    if let after = change.after {
                                        Text(FileSizeFormatter.format(after))
                                    } else { Text(L10n.tr("已移出", "No longer here")) }
                                }
                                .font(.caption).monospacedDigit().foregroundStyle(Color.managerMuted)
                            }
                            Spacer(minLength: 4)
                            deltaLabel(before: change.before ?? 0, after: change.after ?? 0)
                        }.padding(.vertical, 5).contentShape(Rectangle())
                        if change.after == nil {
                            label.help(node.url.path)
                        } else {
                            Button { inspect(node) } label: { label }
                                .buttonStyle(.plain).help(node.url.path)
                            fileActions(node)
                        }
                    }
                }.listStyle(.inset).scrollContentBackground(.hidden).toolSurface()
            }
        } else {
            VStack(spacing: 14) {
                ManagerSymbol("chart.line.uptrend.xyaxis").font(.system(size: 28)).foregroundStyle(Color.managerAccent)
                Text(report.current.partial ? partialMessage :
                        L10n.tr("重新扫描此文件夹即可查看占用变化。", "Rescan this folder to see what changed."))
                    .multilineTextAlignment(.center)
                Button(L10n.tr("重新扫描", "Rescan"), action: rescan).buttonStyle(ToolActionStyle(.primary))
            }.frame(maxWidth: .infinity, maxHeight: .infinity).toolSurface()
        }
    }

    private func deltaLabel(before: UInt64, after: UInt64) -> some View {
        let value = SpaceLensReport.Change.distance(before, after)
        let sign = value == 0 ? "" : (after > before ? "+" : "−")
        let increase: Color = scheme == .dark ? .orange : Color(red: 0.64, green: 0.27, blue: 0.03)
        let decrease: Color = scheme == .dark ? .teal : Color(red: 0, green: 0.4, blue: 0.42)
        return Text(verbatim: sign + FileSizeFormatter.format(value))
            .fontWeight(.semibold).monospacedDigit().fixedSize()
            .foregroundStyle(value == 0 ? Color.managerMuted : (after > before ? increase : decrease))
    }

    private func itemIcon(_ node: TreemapNode) -> some View {
        ManagerSymbol(node.isDirectory ? "folder.fill" : "doc.fill").font(.title3)
            .foregroundStyle(color(for: node.fileTypeCategory)).frame(width: 24)
    }

    @ViewBuilder private func fileActions(_ node: TreemapNode) -> some View {
        if !node.isDirectory {
            Button { preview = node.url } label: { ManagerSymbol("eye") }
                .buttonStyle(ToolIconStyle(compact: true)).help(previewTitle).accessibilityLabel(previewTitle)
                .accessibilityLabel(node.name + " · " + previewTitle)
        }
        Button { reveal(node) } label: { ManagerSymbol("magnifyingglass") }
            .buttonStyle(ToolIconStyle(compact: true)).help(finderTitle).accessibilityLabel(finderTitle)
            .accessibilityLabel(node.name + " · " + finderTitle)
    }

    private func reveal(_ node: TreemapNode) {
        NSWorkspace.shared.activateFileViewerSelecting([node.url])
    }

    private func inspect(_ node: TreemapNode) {
        if node.url == root {
            filter = Filter()
            revealTail = true
            mode = .list
        } else if node.isDirectory && !NSEvent.modifierFlags.contains(.command) {
            inspectFolder(node.url)
        } else {
            reveal(node)
        }
    }

    private func color(for category: FileTypeCategory) -> Color {
        switch category {
        case .folders: .blue
        case .documents: .orange
        case .images: .green
        case .video: .purple
        case .audio: .pink
        case .archives: .yellow
        case .code: .cyan
        case .diskImages: .teal
        case .applications: .indigo
        case .system: .gray
        case .other: Color(white: 0.6)
        }
    }

    private func treemapCell(_ item: TreemapRect) -> some View {
        let cat = item.node.fileTypeCategory
        let cellColor = color(for: cat)

        return Button { inspect(item.node) } label: {
            RoundedRectangle(cornerRadius: 7)
                .fill(LinearGradient(colors: [cellColor.opacity(0.48), cellColor.opacity(0.22)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: max(item.rect.width - 3, 0), height: max(item.rect.height - 3, 0))
                .overlay {
                    if item.rect.width > 60 && item.rect.height > 30 {
                        VStack(spacing: 2) {
                            Text(verbatim: item.node.name)
                                .font(.system(size: max(9, min(13, item.rect.width / 10))))
                                .lineLimit(1)
                            if item.rect.height > 42 {
                                Text(item.node.formattedSize)
                                    .lineLimit(1).minimumScaleFactor(0.82)
                                    .font(.system(size: max(9, min(11, item.rect.width / 12))))
                                    .opacity(0.82)
                            }
                        }
                        .foregroundStyle(.primary)
                        .padding(4)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .modifier(ToolFeedback(radius: 7, tint: .managerAccent))
        .accessibilityLabel(item.node.name + " · " + item.node.formattedSize)
        .help(item.node.name + " · " + item.node.formattedSize + " · " + item.node.fileTypeCategory.label)
        .position(x: item.rect.midX, y: item.rect.midY)
    }

}
