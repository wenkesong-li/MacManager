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

struct ToolDirectory: View {
    let directory: WorkspaceDirectory
    var didSelect: () -> Void = {}
    @Environment(AppState.self) private var state
    @Environment(\.reduceWorkspaceMotion) private var reduced
    @Namespace private var selection
    @AppStorage(ManagerTheme.key) private var theme: ManagerTheme = .polar

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(directory.entries) { item in
                        if let label = directory.heading(item) {
                            Text(label).font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Color.managerMuted)
                                .padding(.leading, 9).padding(.top, item == directory.entries.first ? 5 : 15)
                                .padding(.bottom, 3).accessibilityAddTraits(.isHeader)
                        }
                        row(item).id(item)
                    }
                }.padding(9).frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .onChange(of: directory.page, initial: true) { _, page in proxy.scrollTo(page) }
        }
        .animation(reduced ? nil : .smooth(duration: 0.23), value: directory.page)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(directory.title)
    }

    private func row(_ item: SidebarItem) -> some View {
        let current = item == directory.page
        return Button {
            didSelect()
            if item.opensInOwnWindow { ManagerStatus.shared.open(item) }
            else { state.workspace.show(item) }
        } label: {
            HStack(spacing: 9) {
                Image(systemName: item.toolSymbol)
                    .font(.system(size: 14, weight: .medium)).frame(width: 17)
                    .foregroundStyle(current ? theme.accent : Color.managerMuted)
                Text(item.title).font(.system(size: 13, weight: current ? .semibold : .regular))
                    .lineLimit(2).minimumScaleFactor(0.83)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if item.opensInOwnWindow {
                    Image(systemName: "arrow.up.right").font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Color.managerMuted)
                }
            }
            .foregroundStyle(current ? theme.accent : Color.primary)
            .padding(.horizontal, 9).padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: 37, alignment: .leading)
            .background {
                if current {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(theme.accent.opacity(0.13))
                        .overlay(alignment: .leading) {
                            Capsule().fill(theme.accent).frame(width: 3, height: 16)
                        }
                        .matchedGeometryEffect(id: "page", in: selection)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(NavigationButtonStyle(tint: theme.accent, radius: 11))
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
                Image(systemName: "sidebar.leading").foregroundStyle(Color.managerAccent)
                Text(directory.title).fontWeight(.semibold)
                Image(systemName: "chevron.down").font(.caption2).foregroundStyle(.secondary)
            }
            .lineLimit(1).frame(minHeight: 31).padding(.horizontal, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .modifier(ToolFeedback(radius: 9, tint: .managerAccent))
        .accessibilityLabel(directory.title + " · " + L10n.tr("切换工具", "Switch tool"))
        .popover(isPresented: $showing, arrowEdge: .bottom) {
            VStack(spacing: 0) {
                ToolDirectory(directory: directory) { showing = false }
                    .frame(height: min(370, CGFloat(directory.entries.count) * 46 + 85))
                Divider()
                Toggle(L10n.tr("宽窗口常驻目录", "Pin in wide windows"), isOn: $visible)
                    .toggleStyle(.switch).controlSize(.small).padding(12)
            }.frame(width: 212)
        }
    }
}
