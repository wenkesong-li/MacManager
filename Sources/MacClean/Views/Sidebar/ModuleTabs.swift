import AppKit
import SwiftUI
import MacCleanKit

/// Present one directory per workspace. A single tool never needs two
/// separate horizontal switchers. Existing route IDs stay valid in saved layouts.
struct WorkspaceDirectory {
    let page: SidebarItem
    let title: String
    let entries: [SidebarItem]
    var available: Bool { entries.count > 1 }

    init(_ page: SidebarItem, layout: SidebarLayout) {
        self.page = page
        title = layout.workspaceTitle(for: page)
        guard page != .smartScan && page != .settings else { entries = []; return }
        let peers = layout.peers(for: page)
        let groups = peers.isEmpty ? [page.sidebarParent] : peers
        var seen = Set<SidebarItem>()
        var rows: [SidebarItem] = []
        for item in groups {
            let children = item == item.sidebarParent ? item.sidebarPages : [item]
            for child in children where seen.insert(child).inserted { rows.append(child) }
        }
        if !seen.contains(page) { rows.append(page) }
        entries = rows
    }

    /// Captions separate operations, rather than repeating the parent title.
    func heading(_ item: SidebarItem) -> String? {
        switch item {
        case .diskHogs: L10n.tr("本机环境", "Environment")
        case .skills: L10n.tr("项目与 AI", "Projects & AI")
        case .systemJunk: L10n.tr("存储整理", "Storage")
        case .malwareRemoval: L10n.tr("安全与记录", "Safety & history")
        case .optimization: L10n.tr("系统状态", "System")
        case .uninstaller: L10n.tr("应用生命周期", "Applications")
        case .extensions: L10n.tr("附加组件", "Add-ons")
        case .privacy: L10n.tr("数据与授权", "Data & access")
        case .spaceLens: L10n.tr("磁盘分析", "Storage analysis")
        case .shredder: L10n.tr("文件操作", "File actions")
        case .captures: L10n.tr("采集与浏览", "Capture & browse")
        case .menuBar: L10n.tr("桌面控制", "Desktop")
        default: nil
        }
    }
}

/// The sidebar, popover and selected row share the same text budget. Measure
/// the boldest state so activating a page never resizes its own label.
@MainActor
enum DirectoryLayout {
    static let leading: CGFloat = 12
    static let inset: CGFloat = 7
    static let padding: CGFloat = 9
    static let icon: CGFloat = 24
    static let gap: CGFloat = 8
    static let arrow: CGFloat = 11
    static let fontSize: CGFloat = 13

    static func preferredWidth(_ directory: WorkspaceDirectory) -> CGFloat {
        let font = NSFont.systemFont(ofSize: fontSize, weight: .semibold)
        let widest = directory.entries.reduce(CGFloat.zero) { largest, item in
            let text = ceil((item.title as NSString).size(withAttributes: [.font: font]).width)
            return max(largest, text + (item.opensInOwnWindow ? arrow + gap : 0))
        }
        let scroll = NSScroller.preferredScrollerStyle == .legacy
            ? NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy) : 0
        return ceil(widest + icon + gap + 2 * (inset + padding) + scroll + 5)
    }

    static func pinnedWidth(_ directory: WorkspaceDirectory, available: CGFloat) -> CGFloat {
        // Keep room for the two-pane tools. A narrow window keeps the
        // breadcrumb and the same, scrollable directory in its popover.
        guard directory.available, available >= 865 else { return 0 }
        let preferred = max(186, min(264, leading + preferredWidth(directory)))
        return min(available - 700, preferred)
    }
}

struct ToolDirectory: View {
    let directory: WorkspaceDirectory
    var didSelect: () -> Void = {}
    @Environment(AppState.self) private var state
    @Environment(\.reduceWorkspaceMotion) private var reduced
    @Namespace private var selection
    @FocusState private var focused: SidebarItem?
    @AppStorage(ManagerTheme.key) private var theme: ManagerTheme = .polar

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(directory.entries) { item in
                        if let label = directory.heading(item) {
                            Text(label).font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(Color.managerMuted)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.leading, DirectoryLayout.padding).padding(.top, item == directory.entries.first ? 7 : 13)
                                .padding(.bottom, 3).accessibilityAddTraits(.isHeader)
                        }
                        row(item).id(item)
                    }
                }.padding(DirectoryLayout.inset).frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            .onChange(of: directory.page, initial: true) { _, page in proxy.scrollTo(page) }
            .onChange(of: focused) { _, page in
                if let page { proxy.scrollTo(page) }
            }
        }
        .animation(reduced ? nil : .smooth(duration: 0.23), value: directory.page)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(directory.title)
    }

    private func open(_ item: SidebarItem) {
        didSelect()
        if item.opensInOwnWindow { ManagerStatus.shared.open(item) }
        else { state.workspace.show(item) }
    }

    private func step(_ offset: Int, from page: SidebarItem) -> KeyPress.Result {
        guard let index = directory.entries.firstIndex(of: page) else { return .ignored }
        if directory.entries.indices.contains(index + offset) {
            focused = directory.entries[index + offset]
        }
        return .handled
    }

    private func row(_ item: SidebarItem) -> some View {
        let current = item == directory.page
        return Button { open(item) } label: {
            HStack(spacing: DirectoryLayout.gap) {
                ToolGlyph(item: item, size: DirectoryLayout.icon)
                let title = item.title
                let weight: Font.Weight = current ? .semibold : .regular
                ViewThatFits(in: .horizontal) {
                    Text(title).font(.system(size: DirectoryLayout.fontSize, weight: weight)).fixedSize()
                    Text(title).font(.system(size: 12, weight: weight)).fixedSize()
                    Text(title).font(.system(size: DirectoryLayout.fontSize, weight: weight))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if item.opensInOwnWindow {
                    ManagerSymbol("arrow.up.right").font(.system(size: 10, weight: .medium))
                        .frame(width: DirectoryLayout.arrow)
                        .foregroundStyle(Color.managerMuted)
                        .accessibilityHidden(true)
                }
            }
            .foregroundStyle(current ? theme.accent : Color.primary)
            .padding(.horizontal, DirectoryLayout.padding).padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: 38, alignment: .leading)
            .background {
                if current {
                    let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
                    let marker = shape
                        .fill(theme.accent.opacity(0.13))
                        .overlay(shape.strokeBorder(theme.accent.opacity(0.18)))
                        .overlay(alignment: .leading) {
                            Capsule().fill(theme.accent).frame(width: 3, height: 17)
                        }
                    if reduced { marker }
                    else { marker.matchedGeometryEffect(id: "page", in: selection) }
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(NavigationButtonStyle(tint: theme.accent, radius: 11))
        .focusable()
        .focused($focused, equals: item)
        .onKeyPress(.upArrow) { step(-1, from: item) }
        .onKeyPress(.downArrow) { step(1, from: item) }
        .onKeyPress(keys: [.return, .space], phases: .down) { key in
            guard key.modifiers.isEmpty else { return .ignored }
            open(item)
            return .handled
        }
        .help(item.launchHelp)
        .accessibilityLabel(item.title)
        .accessibilityAddTraits(current ? .isSelected : [])
    }
}

/// A compact breadcrumb also acts as the directory button in small windows.
struct ChapterButton: View {
    let directory: WorkspaceDirectory
    @State private var showing = false
    @AppStorage("workspace.showDirectory") private var visible = true

    var body: some View {
        Button { showing.toggle() } label: {
            HStack(spacing: 7) {
                ManagerSymbol("sidebar.leading").foregroundStyle(Color.managerAccent)
                ViewThatFits(in: .horizontal) {
                    Text(directory.title).fontWeight(.semibold).fixedSize()
                    Text(directory.title).font(.callout.weight(.semibold)).fixedSize()
                    Color.clear.frame(width: 0, height: 0)
                }
                ManagerSymbol(showing ? "chevron.up" : "chevron.down").font(.caption).foregroundStyle(.secondary)
            }
            .lineLimit(1).frame(minHeight: 31).padding(.horizontal, 8)
            .background(Color.managerAccent.opacity(showing ? 0.12 : 0), in: RoundedRectangle(cornerRadius: 9))
            .contentShape(Rectangle())
        }
        .buttonStyle(NavigationButtonStyle(tint: .managerAccent, radius: 9))
        .help(directory.title)
        .accessibilityLabel(directory.title + " · " + L10n.tr("切换工具", "Switch tool"))
        .popover(isPresented: $showing, arrowEdge: .bottom) {
            VStack(spacing: 0) {
                ToolDirectory(directory: directory) { showing = false }
                    .frame(height: min(370, CGFloat(directory.entries.count) * 46 + 85))
                Divider()
                Toggle(isOn: $visible) {
                    Text(L10n.tr("宽窗口常驻目录", "Pin in wide windows"))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .toggleStyle(.switch).controlSize(.small).padding(12)
            }.frame(width: max(230, min(320, DirectoryLayout.preferredWidth(directory))))
        }
    }
}
