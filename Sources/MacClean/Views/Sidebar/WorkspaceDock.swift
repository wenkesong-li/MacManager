import SwiftUI
import MacCleanKit

extension SidebarLayout {
    func workspaceTitle(for page: SidebarItem) -> String {
        let map = DockMap(self)
        return map.route(for: page).map { map.label($0) } ?? page.sidebarParent.sidebarTitle
    }

    func section(of page: SidebarItem) -> Group? {
        guard page != .smartScan, page != .settings else { return nil }
        if !hidden.contains(page) { return group(of: page) }
        return group(of: page.sidebarParent)
    }

    func destinations(in group: Group) -> [SidebarItem] {
        visible(in: group).filter { $0 != .smartScan }
    }

    func canRestore(_ page: SidebarItem, in group: Group) -> Bool {
        guard section(of: page) == group else { return false }
        let items = destinations(in: group)
        return items.contains(page) || items.contains(page.sidebarParent)
    }

    func peers(for page: SidebarItem) -> [SidebarItem] {
        guard let group = section(of: page) else { return [] }
        let anchor = hidden.contains(page) ? page.sidebarParent : page
        let route = DockRoute.destination(for: anchor, in: group)
        var links = destinations(in: group).filter { DockRoute.destination(for: $0, in: group) == route }
        if !links.contains(page), !links.contains(page.sidebarParent) {
            links.insert(page.sidebarParent, at: 0)
        }
        // A single destination already has a primary navigation button.
        return links.count > 1 ? links : []
    }
}

/// Primary destinations are projected from the user's drawer; the persisted
/// layout remains the single source of visibility, group and ordering.
private enum DockRoute: String, Identifiable {
    case home, cleanup, applications, privacy, files, utilities, developer, drawer, settings
    var id: Self { self }

    var symbol: String {
        switch self {
        case .home: "house"
        case .cleanup: "wind"
        case .applications: "square.grid.2x2"
        case .privacy: "checkmark.shield"
        case .files: "folder"
        case .utilities: "wrench.and.screwdriver"
        case .developer: "chevron.left.forwardslash.chevron.right"
        case .drawer: "square.grid.3x3"
        case .settings: "gearshape"
        }
    }

    var label: String {
        switch self {
        case .home: SidebarItem.smartScan.sidebarTitle
        case .cleanup: SidebarItem.systemJunk.sidebarTitle
        case .applications: SidebarItem.uninstaller.sidebarTitle
        case .privacy: SidebarItem.privacy.sidebarTitle
        case .files: SidebarItem.spaceLens.sidebarTitle
        case .utilities: L10n.tr("日常工具", "Everyday tools")
        case .developer: L10n.tr("开发空间", "Developer")
        case .drawer: L10n.tr("工具目录", "Library")
        case .settings: SidebarItem.settings.sidebarTitle
        }
    }

    var shortLabel: String {
        switch self {
        case .home: L10n.tr("首页", "Home")
        case .cleanup: L10n.tr("清理", "Clean")
        case .applications: L10n.tr("应用", "Apps")
        case .privacy: L10n.tr("隐私", "Privacy")
        case .files: L10n.tr("文件", "Files")
        case .utilities: L10n.tr("工具", "Tools")
        case .developer: L10n.tr("开发", "Dev")
        case .drawer: L10n.tr("目录", "All")
        default: label
        }
    }

    static func destination(for item: SidebarItem, in group: SidebarLayout.Group) -> Self {
        switch group {
        case .top: return .developer
        case .utilities: return .utilities
        case .apps: return .files
        case .system:
            switch item.sidebarParent {
            case .uninstaller: return .applications
            case .privacy: return .privacy
            default: return .cleanup
            }
        }
    }
}

private struct DockMap {
    var routes: [DockRoute] = []
    var pages: [DockRoute: [SidebarItem]] = [:]
    private let layout: SidebarLayout

    init(_ layout: SidebarLayout) {
        self.layout = layout
        if !layout.hidden.contains(.smartScan) { routes.append(.home) }
        // Keep the default presentations consistent with one another. Once
        // groups have been rearranged, use their saved order in every theme.
        let groups: [SidebarLayout.Group] = layout.groups == SidebarLayout.Group.allCases
            ? [.system, .apps, .utilities, .top] : layout.groups
        for group in groups {
            for item in layout.destinations(in: group) {
                let slot = DockRoute.destination(for: item, in: group)
                if pages[slot] == nil { routes.append(slot) }
                pages[slot, default: []].append(item)
            }
        }
    }

    func route(for item: SidebarItem) -> DockRoute? {
        if item == .smartScan { return .home }
        if item == .settings { return .settings }
        guard let group = layout.section(of: item), layout.canRestore(item, in: group) else { return nil }
        let anchor = layout.hidden.contains(item) ? item.sidebarParent : item
        return DockRoute.destination(for: anchor, in: group)
    }

    func label(_ route: DockRoute) -> String {
        let members = pages[route] ?? []
        if route == .developer && members.contains(where: { $0.sidebarParent != .diskHogs }) {
            return SidebarLayout.Group.top.title
        }
        if route == .cleanup && !members.contains(where: { $0.sidebarParent == .systemJunk }) {
            return members.count == 1 ? members[0].sidebarTitle : SidebarLayout.Group.system.title
        }
        return route.label
    }
}

struct WorkspaceDock: View {
    let layout: SidebarLayout
    @Binding var drawer: Bool
    @Environment(AppState.self) private var state
    @Environment(\.colorScheme) private var scheme
    @Environment(\.reduceWorkspaceMotion) private var reduce
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @AppStorage(ManagerTheme.materialKey) private var opacity = ManagerTheme.defaultMaterial
    @Environment(\.layoutDirection) private var direction
    @AppStorage(ManagerTheme.key) private var theme: ManagerTheme = .polar
    @State private var visited: [DockRoute: SidebarItem] = [:]
    @Namespace private var highlight

    private var selected: SidebarItem { state.workspace.selected }
    private var dark: Bool { scheme == .dark }
    private var glass: Double {
        if reduceTransparency || contrast == .increased { return 1 }
        return min(1, max(0.25, opacity))
    }

    var body: some View {
        let map = DockMap(layout)
        let active: DockRoute? = drawer ? .drawer : map.route(for: selected)
        Group {
            if theme == .dawn {
                sunrise(map, active: active)
            } else {
                sideRail(map, active: active)
            }
        }
        .animation(reduce ? nil : .spring(duration: 0.29, bounce: 0.10), value: active)
        .animation(nil, value: theme)
        .animation(nil, value: map.routes)
        .onChange(of: layout) { _, updated in
            let revised = DockMap(updated)
            visited = visited.filter { revised.route(for: $0.value) == $0.key }
            if let route = revised.route(for: selected) { visited[route] = selected }
        }
        .onChange(of: selected, initial: true) { _, page in
            if let route = map.route(for: page) { visited[route] = page }
        }
    }

    private func select(_ page: SidebarItem) {
        drawer = false
        if page.opensInOwnWindow { ManagerStatus.shared.open(page) }
        else { state.workspace.show(page) }
    }

    private func open(_ route: DockRoute, in map: DockMap) {
        switch route {
        case .drawer: drawer.toggle()
        case .home: select(.smartScan)
        case .settings: select(.settings)
        default:
            let members = map.pages[route] ?? []
            // Reuse the window's history if a change of theme moved the dock
            // from one edge to another and recreated this view.
            let previous = visited[route].map { [$0] } ?? []
            let recent = (previous + state.workspace.recent).first { map.route(for: $0) == route }
            if let page = recent ?? members.first(where: { !$0.opensInOwnWindow }) ?? members.first {
                select(page)
            }
        }
    }

    private func sideRail(_ map: DockMap, active: DockRoute?) -> some View {
        let wide = theme == .glacier
        return GeometryReader { box in
            let compact = box.size.height < 630
            let row: CGFloat = wide ? (compact ? 33 : 39) : (compact ? 40 : 46)
            let gap: CGFloat = wide ? (compact ? 2 : 5) : (compact ? 3 : 7)
            VStack(spacing: 0) {
                wordmark(showTitle: wide)
                    .padding(.top, compact ? 35 : 49)
                    .padding(.bottom, wide ? (compact ? 10 : 18) : (compact ? 12 : 29))
                if wide { findButton.padding(.bottom, compact ? 9 : 13) }
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: gap) {
                            ForEach(map.routes) { route in
                                if wide, let heading = heading(before: route, in: map.routes) {
                                    Text(heading).font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(Color.managerMuted)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(.leading, 12).padding(.top, compact ? 4 : 12)
                                        .padding(.bottom, compact ? 2 : 5)
                                        .accessibilityAddTraits(.isHeader)
                                }
                                link(route, in: map, active: route == active, format: wide ? .wide : .icon, height: row)
                                    .id(route)
                            }
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 4)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .onChange(of: active, initial: true) { _, route in
                        if let route, map.routes.contains(route) { proxy.scrollTo(route) }
                    }
                }
                Divider().opacity(0.5).padding(.horizontal, wide ? 4 : 12).padding(.vertical, compact ? 4 : 10)
                VStack(spacing: gap) {
                    link(.drawer, in: map, active: active == .drawer, format: wide ? .wide : .icon, height: row)
                    link(.settings, in: map, active: active == .settings, format: wide ? .wide : .icon, height: row)
                }
                .padding(.bottom, compact ? 10 : 17)
            }
            .padding(.horizontal, wide ? 11 : 7)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background {
            let frost = wide ? Color.cyan : Color.indigo
            theme.panel.opacity(glass + (1 - glass) * (wide ? 0.23 : 0.45))
                .overlay(LinearGradient(colors: [theme.accent.opacity(dark ? 0.03 : 0.045),
                                                  frost.opacity(dark ? 0.095 : 0.06)],
                                        startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(alignment: .trailing) { Rectangle().fill(.primary.opacity(0.085)).frame(width: 1) }
                .allowsHitTesting(false)
        }
    }

    private func heading(before route: DockRoute, in routes: [DockRoute]) -> String? {
        guard let index = routes.firstIndex(of: route), route != .home else { return nil }
        func workspace(_ item: DockRoute) -> Bool { item == .utilities || item == .developer }
        if index > 0 {
            let prior = routes[index - 1]
            if prior != .home && workspace(prior) == workspace(route) { return nil }
        }
        return workspace(route) ? L10n.tr("工作区", "Workspace") : L10n.tr("管理", "Manage")
    }

    private func wordmark(showTitle: Bool) -> some View {
        let home = L10n.tr("返回首页", "Go to Home")
        return Button { select(.smartScan) } label: {
            HStack(spacing: 8) {
                ThemeMark(theme: theme, size: 34)
                if showTitle {
                    Text(MCConstants.appName)
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .lineLimit(1).minimumScaleFactor(0.9)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(MCConstants.appName + " · " + home)
        .help(home)
    }

    private var findButton: some View {
        Button { state.findingTool = true } label: {
            HStack(spacing: 7) {
                ManagerSymbol("magnifyingglass")
                ViewThatFits(in: .horizontal) {
                    if let key = ShortcutCenter.shared.active(.toolFinder) {
                        HStack(spacing: 5) {
                            Text(L10n.tr("搜索工具", "Find tools")).fixedSize()
                            Spacer(minLength: 0)
                            Text(key.display).font(.system(size: 11, weight: .medium)).fixedSize()
                        }
                    }
                    Text(L10n.tr("搜索工具", "Find tools"))
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .foregroundStyle(Color.managerMuted)
            .padding(.horizontal, 10).padding(.vertical, 5).frame(minHeight: 32)
            .background(theme.panel.opacity(glass + (1 - glass) * 0.32), in: RoundedRectangle(cornerRadius: 11))
            .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(.primary.opacity(0.085)))
            .contentShape(Rectangle())
        }
        .buttonStyle(NavigationButtonStyle(tint: theme.accent, radius: 11))
        .accessibilityLabel(DesktopShortcut.toolFinder.title)
        .help(DesktopShortcut.toolFinder.title)
    }

    private func sunrise(_ map: DockMap, active: DockRoute?) -> some View {
        GeometryReader { bounds in
            HStack(spacing: 8) {
                wordmark(showTitle: bounds.size.width >= 940)
                    .fixedSize()
                Spacer(minLength: 0)
                if !map.routes.isEmpty {
                    ViewThatFits(in: .horizontal) {
                        topRoutes(map, active: active, format: .label)
                        topRoutes(map, active: active, format: .short)
                        topRoutes(map, active: active, format: .icon)
                    }
                    .layoutPriority(1)
                }
                Spacer(minLength: 0)
                link(.drawer, in: map, active: active == .drawer, format: .icon, height: 34)
                link(.settings, in: map, active: active == .settings, format: .icon, height: 34)
            }
            .padding(.leading, direction == .leftToRight ? 84 : 18)
            .padding(.trailing, direction == .leftToRight ? 18 : 84)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func topRoutes(_ map: DockMap, active: DockRoute?, format: DockFormat) -> some View {
        HStack(spacing: 1) {
            ForEach(map.routes) { route in
                link(route, in: map, active: active == route, format: format, height: 32)
            }
        }
        .padding(4).fixedSize()
        .background {
            Capsule().fill(theme.panel.opacity(dark ? glass + (1 - glass) * 0.32 : glass))
                .overlay(Capsule().strokeBorder(.white.opacity(dark ? 0.18 : 0.65)))
                .shadow(color: .black.opacity(0.045), radius: 8, y: 4)
        }
    }

    private enum DockFormat: String { case wide, icon, label, short }

    private func link(_ route: DockRoute, in map: DockMap, active: Bool,
                      format: DockFormat, height: CGFloat) -> some View {
        let title = map.label(route)
        // The rail scrolls independently of its footer. Don't fly the
        // highlight through the divider or across a different adaptive bar.
        let vertical = format == .icon && theme == .polar
        let footer = route == .drawer || route == .settings
        let track = "\(theme.rawValue)-\(format.rawValue)-\(footer)"
        let radius: CGFloat = theme == .dawn ? height / 2 : format == .wide ? 11 : 14
        let foreground: Color = active ? (theme == .dawn ? theme.accent : .white) : .primary
        return Button { open(route, in: map) } label: {
            HStack(spacing: 9) {
                if vertical {
                    VStack(spacing: 3) {
                        ManagerSymbol(route.symbol)
                            .font(.system(size: 17, weight: active ? .semibold : .medium))
                            .symbolVariant(active ? .fill : .none)
                            .frame(height: 19).accessibilityHidden(true)
                        Text(route.shortLabel).font(.system(size: 10.5, weight: active ? .semibold : .medium))
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else if format == .wide || format == .icon {
                    ManagerSymbol(route.symbol)
                        .font(.system(size: format == .wide ? 15 : 17, weight: .medium))
                        .symbolVariant(active ? .fill : .none)
                        .frame(width: 19).accessibilityHidden(true)
                }
                if format != .icon {
                    Text(format == .short && title == route.label ? route.shortLabel : title)
                        .font(.system(size: format == .wide ? 13.5 : 13, weight: active ? .semibold : .medium))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: format != .wide, vertical: true)
                        .frame(maxWidth: format == .wide ? .infinity : nil, alignment: .leading)
                }

            }
            .foregroundStyle(foreground)
            .padding(.horizontal, format == .icon ? 0 : format == .short ? 8 : 11)
            .padding(.vertical, format == .wide || vertical ? 4 : 0)
            .frame(width: vertical ? 69 : format == .icon ? height : nil)
            .frame(minHeight: height)
            .background {
                if active {
                    if reduce {
                        selection(radius: radius)
                    } else {
                        selection(radius: radius)
                            .matchedGeometryEffect(id: track, in: highlight)
                            .transition(.identity)
                    }
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(NavigationButtonStyle(tint: active ? foreground : theme.accent, radius: radius))
        .help(route == .drawer ? L10n.tr("浏览和排列全部工具", "Browse and organize tools") : title)
        .accessibilityLabel(title)
        .accessibilityAddTraits(active ? .isSelected : [])
        .contextMenu {
            ForEach(map.pages[route] ?? []) { item in
                Button { select(item) } label: {
                    Label(item.sidebarTitle, systemImage: item == selected ? "checkmark" : item.toolSymbol)
                }
            }
        }
    }

    @ViewBuilder private func selection(radius: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if theme == .dawn {
            shape.fill(dark ? theme.fill.opacity(0.25) : Color.white.opacity(0.92))
                .overlay(shape.strokeBorder(.white.opacity(dark ? 0.16 : 0.62)))
                .shadow(color: theme.fill.opacity(0.13), radius: 4, y: 2)
        } else {
            shape.fill(theme.actionGradient)
                .overlay(shape.strokeBorder(.white.opacity(0.24)))
                .shadow(color: theme.fill.opacity(0.21), radius: 5, y: 2)
        }
    }
}

/// Use the same feedback on all navigation levels without resizing hit targets.
struct NavigationButtonStyle: ButtonStyle {
    let tint: Color
    let radius: CGFloat
    @Environment(\.reduceWorkspaceMotion) private var reduce
    @Environment(\.isEnabled) private var enabled
    @State private var hover = false

    func makeBody(configuration: Configuration) -> some View {
        let over = enabled && hover
        let down = enabled && configuration.isPressed
        let amount: CGFloat = down ? 0.965 : over ? 1.018 : 1
        configuration.label
            .modifier(ToolFeedback(radius: radius, pressed: down, tint: tint))
            .opacity(down ? 0.82 : 1)
            .scaleEffect(reduce ? 1 : amount)
            .animation(reduce ? nil : .easeOut(duration: 0.13), value: over)
            .animation(reduce ? nil : .spring(duration: 0.19, bounce: 0.09), value: down)
            .contentShape(Rectangle())
            .onHover { hover = $0 }
    }
}
