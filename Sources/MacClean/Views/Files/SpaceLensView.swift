import SwiftUI
import AppKit
import Combine
import MacCleanKit

/// Live item counter for the Space Lens scan, so the UI can show real movement
/// instead of a fixed 50%. Kept as a MainActor reference type (Sendable) so the
/// scanner's `@Sendable` progress callback can update it safely.
@MainActor
private final class SpaceLensScanProgress: ObservableObject {
    @Published var itemsScanned = 0
    var generation = UUID()
}

struct SpaceLensView: View {
    @State private var rootNode: FileNode?
    @State private var treemapRects: [TreemapRect] = []
    @State private var isScanning = false
    @State private var scanTask: Task<Void, Never>?
    @State private var nav = SpaceLensNavigation(root: MCConstants.home)
    @State private var showList = false
    @StateObject private var scanProgress = SpaceLensScanProgress()

    private let scanner = FileTreeScanner()

    private var totalFormattedSize: String {
        rootNode?.formattedTotalSize ?? ""
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            breadcrumbBar
            content
        }
        .onDisappear { if isScanning { cancelScan() } }
        .respondsToModuleShortcuts(
            onScan: startScan,
            canScan: !isScanning
        )
    }

    private var header: some View {
        HStack {
            ToolHeader(item: .spaceLens, subtitle: nav.current == MCConstants.home ? L10n.tr("个人文件夹", "Home folder") : nav.current.lastPathComponent)
                .help(nav.current.path(percentEncoded: false))
            Spacer()
            if !totalFormattedSize.isEmpty && !isScanning {
                Text(totalFormattedSize)
                    .font(.system(size: 22, weight: .semibold, design: .rounded))
                    .monospacedDigit().fixedSize()
            }
            if !isScanning {
                Button(action: chooseFolder) {
                    Label(L10n.tr("选择文件夹", "Choose folder"), systemImage: "folder")
                }
                .buttonStyle(ToolActionStyle(.secondary))
                .fixedSize()
                if rootNode != nil {
                    Button(action: startScan) { Image(systemName: "arrow.clockwise") }
                        .buttonStyle(ToolIconStyle())
                        .help(L10n.tr("重新扫描", "Rescan"))
                        .accessibilityLabel(L10n.tr("重新扫描", "Rescan"))
                }
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
    }

    private var breadcrumbBar: some View {
        Group {
            if nav.breadcrumbs.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        Button { nav.up(); startScan() } label: { Image(systemName: "chevron.up") }
                            .buttonStyle(ToolIconStyle())
                            .disabled(!nav.canGoUp)
                            .help(L10n.tr("上一级", "Up one level", "На уровень выше"))
                            .accessibilityLabel(L10n.tr("上一级", "Up one level", "На уровень выше"))
                        Button { nav.home(); startScan() } label: { Image(systemName: "house") }
                            .buttonStyle(ToolIconStyle())
                            .disabled(!nav.canGoUp)
                            .help(L10n.tr("返回起点", "Back to start", "Вернуться в начало"))
                            .accessibilityLabel(L10n.tr("返回起点", "Back to start", "Вернуться в начало"))

                        ForEach(nav.breadcrumbs, id: \.self) { url in
                            Button(url.lastPathComponent) {
                                nav.navigate(to: url)
                                startScan()
                            }
                            .buttonStyle(ToolActionStyle(.secondary, compact: true))
                            .help(url.path(percentEncoded: false))
                            .disabled(url == nav.current)
                            .accessibilityAddTraits(url == nav.current ? .isSelected : [])

                            if url != nav.breadcrumbs.last {
                                Image(systemName: "chevron.forward")
                                    .accessibilityHidden(true)
                                    .font(.system(size: 9))
                                    .foregroundStyle(.primary.opacity(0.4))
                            }
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 8)
                    .disabled(isScanning)
                }
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if isScanning {
            Spacer()
            VStack(spacing: 14) {
                ProgressView()
                    .controlSize(.large)
                    .tint(.primary)
                Text(L10n.tr("正在扫描磁盘…", "Scanning disk…", "Сканирование диска…"))
                    .font(.system(size: 14))
                    .foregroundStyle(.primary.opacity(0.7))
                if scanProgress.itemsScanned > 0 {
                    Text(L10n.tr(
                        "已扫描 \(scanProgress.itemsScanned.formatted()) 个项目",
                        "\(scanProgress.itemsScanned.formatted()) items scanned",
                        "Просканировано: \(scanProgress.itemsScanned.formatted())"
                    ))
                    .font(.system(size: 12).monospacedDigit())
                    .foregroundStyle(.secondary)
                }
                Button(L10n.tr("取消", "Cancel", "Отмена")) {
                    cancelScan()
                }
                .buttonStyle(ToolActionStyle(.secondary))
                .controlSize(.large)
            }
            Spacer()
        } else if !treemapRects.isEmpty {
            HStack(spacing: 12) {
                Text(L10n.tr("按大小显示前 \(treemapRects.count) 项",
                             "Showing the \(treemapRects.count) largest items",
                             "Самые крупные объекты: \(treemapRects.count)"))
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
                ToolFilter(title: SidebarItem.spaceLens.title, selection: $showList, options: [
                    .init(false, L10n.tr("矩形图", "Treemap", "Карта"), "rectangle.split.3x3"),
                    .init(true, L10n.tr("列表", "List", "Список"), "list.bullet")
                ])
            }
            .padding(.horizontal, 24).padding(.bottom, 8)
            if showList {
                rankedItems
            } else {
                GeometryReader { geo in
                    VStack(spacing: 0) {
                        treemapCanvas(containerSize: geo.size)
                        legend
                    }
                }
            }
        } else if rootNode != nil {
            ContentUnavailableView(
                L10n.tr("没有可显示的文件", "No files to display", "Нет файлов для отображения"),
                systemImage: "folder")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            Spacer()
            VStack(spacing: 19) {
                ScanArtwork(item: .spaceLens).accessibilityHidden(true)
                Text(L10n.tr("哪些文件占用了空间？", "What’s taking up space?", "Что занимает место?"))
                    .font(.title.bold())
                Text(L10n.tr("扫描个人文件夹，或选择其他目录查看占用分布。",
                             "Scan your home folder or choose a different folder to explore its contents.",
                             "Проверьте домашнюю папку и найдите крупные файлы в подпапках."))
                    .foregroundStyle(.secondary).multilineTextAlignment(.center)
                ScanButton(theme: .files, action: startScan).padding(.top, 6)
            }.padding(.horizontal, 24)
            Spacer()
        }
    }

    private var rankedItems: some View {
        List(treemapRects) { item in
            let node = item.node
            HStack(spacing: 12) {
                Button {
                    inspect(node)
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: node.isDirectory ? "folder.fill" : "doc.fill")
                            .font(.title3).foregroundStyle(color(for: node.fileTypeCategory))
                        VStack(alignment: .leading, spacing: 6) {
                            Text(node.name).lineLimit(1).truncationMode(.middle)
                            ProgressView(value: Double(node.size), total: Double(max(1, rootNode?.size ?? 0)))
                                .tint(color(for: node.fileTypeCategory))
                                .accessibilityHidden(true)
                        }
                        Text(node.formattedSize).monospacedDigit().fixedSize()
                        if node.isDirectory {
                            Image(systemName: "chevron.forward")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .modifier(ToolFeedback(radius: 8, tint: .managerAccent))
                .help(node.url.path(percentEncoded: false))
                Button { NSWorkspace.shared.activateFileViewerSelecting([node.url]) } label: {
                    Image(systemName: "magnifyingglass")
                }
                .buttonStyle(ToolIconStyle())
                .help(L10n.tr("在访达中显示", "Reveal in Finder", "Показать в Finder"))
                .accessibilityLabel(node.name + " · " + L10n.tr("在访达中显示", "Reveal in Finder", "Показать в Finder"))
            }
        }
        .listStyle(.inset)
        .scrollContentBackground(.hidden)
        .toolSurface()
        .padding(.horizontal, 20).padding(.bottom, 20)
    }

    private func treemapCanvas(containerSize: CGSize) -> some View {
        let canvasWidth = max(containerSize.width - 40, 100)
        let canvasHeight = max(containerSize.height - 80, 200)
        let bounds = CGRect(x: 0, y: 0, width: canvasWidth, height: canvasHeight)

        let rects = SquarifiedTreemap.layout(nodes: treemapRects.map(\.node), in: bounds)

        return ZStack {
            ForEach(rects) { item in
                treemapCell(item)
            }
        }
        .frame(width: canvasWidth, height: canvasHeight)
        .padding(.horizontal, 20)
        .padding(.top, 10)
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

    private func inspect(_ node: TreemapNode) {
        if node.isDirectory {
            nav.drillInto(node.url)
            startScan()
        } else {
            NSWorkspace.shared.activateFileViewerSelecting([node.url])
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
                            Text(item.node.name)
                                .font(.system(size: max(9, min(13, item.rect.width / 10))))
                                .lineLimit(1)
                            Text(item.node.formattedSize)
                                .font(.system(size: max(8, min(10, item.rect.width / 12))))
                                .opacity(0.7)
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

    private var legend: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(FileTypeCategory.allCases.filter { category in treemapRects.contains { $0.node.fileTypeCategory == category } }, id: \.self) { cat in
                    HStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(color(for: cat))
                            .frame(width: 10, height: 10)
                        Text(cat.label)
                            .font(.callout)
                            .foregroundStyle(.primary.opacity(0.7))
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 8)
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = nav.current
        panel.prompt = L10n.tr("扫描", "Scan", "Сканировать")
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        nav.changeRoot(to: folder)
        startScan()
    }

    private func cancelScan() {
        scanProgress.generation = UUID()
        scanTask?.cancel()
        nav.cancelPendingNavigation()
        isScanning = false
    }

    private func startScan() {
        scanTask?.cancel()
        isScanning = true
        scanProgress.itemsScanned = 0
        let root = nav.current
        let progress = scanProgress
        let generation = UUID()
        progress.generation = generation
        scanTask = Task {
            // Size only the immediate children (all the treemap shows), each
            // aggregated into one running total. Flat memory, so a full home
            // folder can no longer swap and appear to hang (issue #184).
            let children = await scanner.topLevelSizes(root: root) { count in
                Task { @MainActor in
                    if progress.generation == generation { progress.itemsScanned = count }
                }
            }
            guard !Task.isCancelled else { return }

            let total = children.reduce(UInt64(0)) {
                let sum = $0.addingReportingOverflow($1.totalSize)
                return sum.overflow ? UInt64.max : sum.partialValue
            }
            rootNode = FileNode(url: root, name: root.lastPathComponent, size: total, isDirectory: true)

            let treemapNodes = children
                .sorted { $0.totalSize > $1.totalSize }
                .prefix(50)
                .map { child in
                    TreemapNode(
                        name: child.name,
                        size: child.totalSize,
                        url: child.url,
                        isDirectory: child.isDirectory,
                        fileExtension: child.fileExtension
                    )
                }

            let bounds = CGRect(x: 0, y: 0, width: 700, height: 400)
            treemapRects = SquarifiedTreemap.layout(nodes: Array(treemapNodes), in: bounds)
            nav.commitPendingNavigation()
            isScanning = false
        }
    }
}
