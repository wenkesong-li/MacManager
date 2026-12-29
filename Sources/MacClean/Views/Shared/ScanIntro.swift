import SwiftUI
import UniformTypeIdentifiers
import MacCleanKit

struct ToolGlyph: View {
    let item: SidebarItem
    let size: CGFloat

    var body: some View {
        Image(systemName: item.toolSymbol)
            .font(.system(size: size * 0.53, weight: .semibold))
            .symbolRenderingMode(.monochrome)
            .foregroundStyle(item.toolTint)
            .frame(width: size, height: size)
            .background(item.toolTint.opacity(0.105), in: RoundedRectangle(cornerRadius: size * 0.25))
            .accessibilityHidden(true)
    }
}

struct ScanIntro: View {
    @Environment(AppState.self) private var state
    let title: String
    let subtitle: String
    let theme: ModuleTheme
    let action: () -> Void

    private var target: SidebarItem {
        SidebarItem.allCases.first { $0.title == title } ?? state.selectedSidebarItem ?? .smartScan
    }

    @Environment(\.moduleIsSelected) private var visible
    @AppStorage("removeBackgroundColors") private var neutral = false
    @State private var exclusions: [String] = []
    @State private var showingExclusions = false
    @State private var addingExclusion = false
    @State private var rejected = false

    private var command: String {
        switch target {
        case .projectJunk: L10n.tr("选择文件夹…", "Choose folder…", "Выбрать папку…")
        case .duplicates: L10n.tr("查找重复项", "Find duplicates", "Найти дубликаты")
        case .trashBins: L10n.tr("检查废纸篓", "Inspect Trash", "Проверить Корзину")
        default: L10n.tr("开始扫描", "Start scan", "Начать сканирование")
        }
    }

    private var guidance: String {
        switch target {
        case .trashBins:
            L10n.tr("扫描仅列出文件。之后清空的项目无法恢复。", "Scanning only lists items. Emptying the Trash is permanent.",
                    "Проверка только показывает файлы. Очистка Корзины необратима.")
        case .mailAttachments:
            L10n.tr("清理前请另存需要保留的本地附件。", "Save any attachments you want to keep before cleaning.",
                    "Сохраните нужные вложения до очистки.")
        case .projectJunk:
            L10n.tr("只检查你选择的文件夹。清理前需手动勾选目录。", "Only the chosen folder is scanned. Select directories manually.",
                    "Проверяется выбранная папка. Отметьте каталоги вручную.")
        case .duplicates:
            L10n.tr("按文件内容比对，每组保留一个原件。大型目录可能需要几分钟。",
                    "One original is kept per group. Comparing large folders may take a few minutes.",
                    "Один оригинал в группе будет сохранён. Проверка может занять несколько минут.")
        case .largeOldFiles: subtitle
        default:
            L10n.tr("扫描不会删除文件。查看结果后再选择要清理的项目。", "Scanning leaves files in place. Review the results before cleaning.",
                    "Проверка не удаляет файлы. Перед очисткой просмотрите результаты.")
        }
    }

    var body: some View {
        GeometryReader { area in
            let compact = area.size.width < 720 || area.size.height < 440
            let padding: CGFloat = compact ? 16 : 24
            let columns = area.size.width >= 540
            DirectionalScrollView(.vertical) {
                VStack(alignment: .leading, spacing: compact ? 14 : 20) {
                    HStack(spacing: 12) {
                        ToolHeader(item: target, subtitle: subtitle)
                            .help(subtitle)
                        Spacer(minLength: 4)
                        ScanButton(title: command, theme: theme, systemImage: target == .projectJunk ? "folder" : "viewfinder",
                                   action: action)
                            .layoutPriority(1)
                    }
                    let layout = columns ? AnyLayout(HStackLayout(alignment: .top, spacing: 0))
                                         : AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
                    layout {
                        scope(compact: compact)
                            .padding(padding)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Divider()
                        tools(compact: compact)
                            .padding(padding)
                            .frame(width: columns ? min(326, area.size.width * 0.39) : nil)
                            .frame(maxHeight: .infinity, alignment: .topLeading)
                            .background(neutral ? Color.clear : Color.managerAccent.opacity(0.045))
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
                    .toolSurface()

                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: target == .trashBins ? "exclamationmark.triangle" : "checkmark.shield")
                            .foregroundStyle(target == .trashBins ? Color.orange : Color.managerAccent)
                            .accessibilityHidden(true)
                        Text(guidance).foregroundStyle(Color.managerMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.callout)
                }
                .frame(maxWidth: 1020)
                .padding(padding)
                .frame(maxWidth: .infinity, alignment: .top)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .onChange(of: visible, initial: true) { _, selected in
            if selected { exclusions = FolderExclusionPreferences.paths }
            else { showingExclusions = false }
        }
    }

    private func scope(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(L10n.tr("检查内容", "What gets checked", "Что проверяется"))
                .font(.headline).accessibilityAddTraits(.isHeader)
                .padding(.bottom, compact ? 6 : 12)
            let lines = preview
            ForEach(lines, id: \.symbol) { line in
                if line.symbol != lines.first?.symbol { Divider().padding(.leading, 42) }
                HStack(spacing: 12) {
                    Image(systemName: line.symbol)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(target.toolTint)
                        .frame(width: 30, height: 30)
                        .background(target.toolTint.opacity(0.10), in: RoundedRectangle(cornerRadius: 9))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(line.name).font(.body.weight(.medium))
                        Text(line.value).font(.callout).foregroundStyle(Color.managerMuted)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, minHeight: compact ? 51 : 64, alignment: .leading)
                .padding(.vertical, 2)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private var exclusionsTitle: String { L10n.tr("排除文件夹", "Excluded folders", "Исключённые папки") }

    private func tools(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: compact ? 4 : 8) {
            Text(L10n.tr("扫描选项", "Scan options", "Параметры проверки"))
                .font(.headline).accessibilityAddTraits(.isHeader)
                .padding(.bottom, compact ? 5 : 10)
            shortcut(exclusionsTitle, symbol: "folder.badge.minus", count: exclusions.count) {
                rejected = false
                showingExclusions = true
            }
            .popover(isPresented: $showingExclusions) { excludedFolders }
            shortcut(L10n.tr("磁盘访问设置", "Disk access settings", "Доступ к диску"),
                     symbol: "lock.shield", external: true) {
                PermissionManager.shared.openFullDiskAccessSettings()
            }
            shortcut(SidebarItem.cleanHistory.title, symbol: "clock.arrow.circlepath") {
                state.selectedSidebarItem = .cleanHistory
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func shortcut(_ label: String, symbol: String, count: Int? = nil, external: Bool = false,
                          action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol).frame(width: 17).foregroundStyle(Color.managerAccent)
                Text(label).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if let count { Text(count.formatted()).monospacedDigit().foregroundStyle(Color.managerMuted) }
                Image(systemName: external ? "arrow.up.right" : "chevron.forward")
                    .font(.caption.weight(.semibold)).foregroundStyle(Color.managerMuted)
            }
            .font(.system(size: 13, weight: .medium))
            .padding(.horizontal, 7).padding(.vertical, 6)
            .frame(minHeight: 39)
            .contentShape(Rectangle())
            .modifier(ToolFeedback(radius: 9, tint: .managerAccent))
        }
        .buttonStyle(.plain)
        .padding(.horizontal, -7)
    }

    private var excludedFolders: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(exclusionsTitle).font(.headline)
            Text(L10n.tr("这些文件夹及其子项将从所有清理扫描中排除。",
                         "These folders and their contents are excluded from all cleanup scans.",
                         "Эти папки и их содержимое исключены из всех проверок очистки."))
                .font(.callout).foregroundStyle(Color.managerMuted)
                .fixedSize(horizontal: false, vertical: true)
            if exclusions.isEmpty {
                Text(L10n.tr("尚未添加排除项", "No exclusions added", "Нет исключений")).foregroundStyle(Color.managerMuted)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(exclusions, id: \.self) { path in
                            Text(verbatim: path).font(.callout).textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.frame(maxHeight: 150)
            }
            if rejected {
                Text(L10n.tr("无法添加。请选择主目录或外接卷下尚未排除的子文件夹，最多 50 项。",
                             "Choose a new subfolder of your home or an external volume. Limit 50 folders."))
                    .font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Button { showingExclusions = false; state.selectedSidebarItem = .settings } label: {
                    Label(L10n.tr("前往设置", "Open settings", "Настройки"), systemImage: "gearshape")
                }
                .buttonStyle(ToolActionStyle(.secondary, compact: true))
                Spacer()
                Button { addingExclusion = true } label: {
                    Label(L10n.tr("添加文件夹…", "Add folder…", "Добавить папку…"), systemImage: "folder.badge.plus")
                }
                .buttonStyle(ToolActionStyle(.primary, compact: true))
                .fileImporter(isPresented: $addingExclusion, allowedContentTypes: [.folder]) { result in
                    guard case .success(let url) = result else { return }
                    rejected = !FolderExclusionPreferences.add(url.path)
                    exclusions = FolderExclusionPreferences.paths
                }
            }
        }
        .padding(16).frame(width: 342)
    }

    private typealias PreviewLine = (symbol: String, name: String, value: String)
    private var preview: [PreviewLine] {
        switch target {
        case .largeOldFiles:
            [("house", L10n.tr("个人文件夹", "Home folder"), L10n.tr("最多 5 层", "Up to five levels")),
             ("arrow.down.circle", L10n.tr("下载文件夹", "Downloads"), L10n.tr("包括子文件夹", "Includes subfolders")),
             ("calendar", L10n.tr("旧文件", "Older files"), L10n.tr("按上次修改日期分组", "Grouped by last modification"))]
        case .duplicates:
            [("house", L10n.tr("个人文件夹", "Home folder"), L10n.tr("最多 5 层", "Up to five levels")),
             ("doc.on.doc", L10n.tr("候选文件", "Candidates"), L10n.tr("至少 1 KB，大小相同", "Same size, at least 1 KB")),
             ("square.stack", L10n.tr("内容比对", "Comparison"), L10n.tr("抽样后核对完整内容", "Samples, then full content"))]
        case .projectJunk:
            [("shippingbox", L10n.tr("项目依赖", "Project dependencies"), "node_modules"),
             ("terminal", L10n.tr("虚拟环境", "Virtual environments"), "venv"),
             ("hammer", L10n.tr("构建产物", "Build outputs"), "target · build")]
        case .trashBins:
            [("internaldrive", L10n.tr("本机磁盘", "Local disk"), L10n.tr("当前用户的废纸篓", "Current user’s Trash")),
             ("externaldrive", L10n.tr("外接磁盘", "External disks"), L10n.tr("已连接且可访问的磁盘", "Connected, accessible disks"))]
        case .privacy:
            [("globe", L10n.tr("浏览器", "Browsers"), L10n.tr("缓存和 Safari 历史记录", "Caches and Safari history")),
             ("clock", "macOS", L10n.tr("最近使用记录", "Recent items"))]
        case .malwareRemoval:
            [("bolt", L10n.tr("快速", "Quick"), L10n.tr("启动项与浏览器扩展", "Launch items and browser extensions")),
             ("shield", L10n.tr("平衡", "Balanced"), L10n.tr("另查应用支持和共享目录", "Adds application support and shared folders")),
             ("magnifyingglass", L10n.tr("深度", "Deep"), L10n.tr("另查下载文件夹", "Also checks Downloads"))]
        case .mailAttachments:
            [("envelope", L10n.tr("邮件", "Mail"), L10n.tr("本地附件与下载文件", "Local attachments and downloads")),
             ("paperclip", "Outlook · Spark", L10n.tr("本地附件缓存", "Local attachment caches"))]
        default:
            [("internaldrive", L10n.tr("缓存", "Caches"), L10n.tr("系统与应用缓存", "System and application caches")),
             ("doc.text", L10n.tr("日志", "Logs"), L10n.tr("诊断和运行记录", "Diagnostic and runtime logs")),
             ("character.bubble", L10n.tr("语言资源", "Language resources"), L10n.tr("未使用的本地化文件", "Unused localizations"))]
        }
    }
}

/// A layered disk on an isometric grid. No part of the illustration is a
/// progress indicator or represents a measured value.
struct ScanArtwork: View {
    let item: SidebarItem
    @Environment(\.reduceWorkspaceMotion) private var reduceMotion
    @Environment(\.moduleIsSelected) private var visible
    @Environment(\.colorScheme) private var scheme
    @State private var raised = false
    @AppStorage(ManagerTheme.key) private var design: ManagerTheme = .polar

    var body: some View {
        let shades = design.spectrum
        ZStack {
            RadialGradient(colors: [shades[1].opacity(scheme == .dark ? 0.50 : 0.22), .clear],
                           center: .center, startRadius: 5, endRadius: 94)
            disk
            GeometryReader { bounds in
                let radius = min(bounds.size.width, bounds.size.height) * 0.33
                let center = bounds.size.height * 0.50
                let y = center + (raised ? -radius : radius)
                let colors: [Color] = [.clear, shades[1], shades[0], .white, shades[0], shades[2], .clear]
                Capsule()
                    .fill(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
                    .frame(height: 1.6)
                    .shadow(color: shades[0], radius: 3)
                    .shadow(color: shades[1].opacity(0.85), radius: 7)
                    .offset(y: reduceMotion || !visible ? center : y)
            }
            .id(reduceMotion || !visible)
            .onChange(of: !reduceMotion && visible, initial: true) { _, active in
                raised = false
                if active {
                    withAnimation(.easeInOut(duration: 2.8).repeatForever(autoreverses: true)) {
                        raised = true
                    }
                }
            }
        }
        .frame(maxWidth: 226, idealHeight: 166, maxHeight: 188)
        .allowsHitTesting(false).accessibilityHidden(true)
    }

    private var disk: some View {
        let shades = design.spectrum
        let ink = design.fill
        return Canvas { context, size in
            let scale = min(size.width / 208, size.height / 172)
            context.translateBy(x: size.width / 2, y: size.height / 2)
            context.scaleBy(x: scale, y: scale)
            let cobalt = shades[1]
            let blue = shades[0]
            let origin = CGPoint(x: -78, y: -50)
            let end = CGPoint(x: 78, y: 44)
            var grid = Path()
            for offset in -3...3 {
                let y = CGFloat(offset) * 20
                for slope: CGFloat in [-1, 1] {
                    grid.move(to: CGPoint(x: -102, y: y - slope * 53))
                    grid.addLine(to: CGPoint(x: 102, y: y + slope * 53))
                }
            }
            context.stroke(grid, with: .radialGradient(Gradient(colors: [cobalt.opacity(0.32), .clear]),
                           center: .zero, startRadius: 40, endRadius: 106), lineWidth: 0.8)
            let plate = Path(roundedRect: CGRect(x: -61, y: -61, width: 122, height: 122),
                             cornerRadius: 15)
            for level in (0...2).reversed() {
                let y = CGFloat(level * 30) - 35
                let matrix = CGAffineTransform(translationX: 0, y: y)
                    .scaledBy(x: 1, y: 0.54).rotated(by: .pi / 4)
                let surface = plate.applying(matrix)
                for i in (1...8).reversed() {
                    let side = surface.applying(.init(translationX: 0, y: CGFloat(i)))
                    context.fill(side, with: .linearGradient(Gradient(colors: [cobalt, ink, blue]),
                                 startPoint: CGPoint(x: -76, y: 0), endPoint: CGPoint(x: 78, y: 0)))
                }
                let colors = level == 0 ? [blue, cobalt, ink] : [Color.white, blue, cobalt]
                context.fill(surface, with: .linearGradient(Gradient(colors: colors), startPoint: origin, endPoint: end))
                context.stroke(surface, with: .color(.white.opacity(0.78)), lineWidth: 1.2)
                for i in 0...2 {
                    let light = CGPoint(x: 32 + CGFloat(i * 7), y: y + 32 - CGFloat(i * 4))
                    context.fill(Path(ellipseIn: CGRect(x: light.x, y: light.y, width: 3, height: 3)),
                                 with: .color(.white.opacity(0.9)))
                }
            }
            var mark = context.resolve(Image(systemName: item.toolSymbol))
            mark.shading = .color(.white)
            let ratio = mark.size.width / max(1, mark.size.height)
            let height = min(39, 55 / max(0.2, ratio))
            context.draw(mark, in: CGRect(x: -height * ratio / 2, y: -35 - height / 2, width: height * ratio, height: height))
        }
    }
}
