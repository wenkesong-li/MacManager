import SwiftUI
import MacCleanKit
import UniformTypeIdentifiers

struct ShelfDrag: Codable, Transferable {
    let view: UUID
    let id: String
    let favorite: Bool

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .json)
            .visibility(.ownProcess)
    }
}

struct MenuShelfView: View {
    let floating: Bool
    @State private var group: String
    @State private var query = ""
    @State private var onlyHidden = false
    @State private var selection: String?
    @State private var dragScope = UUID()
    @State private var dropTarget: String?
    private let order = ShelfOrder.shared
    @AppStorage("shelf.useList") private var useList = false
    private let controls = MenuVisibility.shared
    @State private var pending: MenuSwitch?

    init(floating: Bool = false, favoritesOnly: Bool = false) {
        self.floating = floating
        _group = State(initialValue: favoritesOnly ? "*" : "")
    }

    private var results: [ShelfItem] {
        order.ordered(shelf.filtered(query: query, group: group, onlyHidden: onlyHidden), pinned: shelf.pinned)
    }
    @Bindable private var shelf = MenuShelf.shared
    @State private var adding = false
    @State private var name = ""
    @State private var groupItem: ShelfItem?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 8) {
                Label(L10n.tr("实时菜单栏", "Live menu bar"), managerSymbol: floating ? "line.3.horizontal" : "menubar.rectangle")
                    .font(.headline)
                    .overlay { if floating { PanelDragHandle().help(L10n.tr("拖动浮窗", "Drag panel")) } }
                if shelf.loading || shelf.moving {
                    TaskSpinner(size: 15)
                        .accessibilityLabel(shelf.moving ? L10n.tr("处理中…", "Processing…") : L10n.tr("正在读取…", "Loading…"))
                }
                Spacer(minLength: 3)
                if let expanded = shelf.overflow?.overflowExpanded {
                    let title = expanded ? L10n.tr("收起图标", "Collapse") : L10n.tr("展开隐藏图标", "Reveal icons")
                    Button { shelf.toggleOverflow() } label: {
                        Label(title, managerSymbol: expanded ? "chevron.right.2" : "chevron.left.2")
                    }
                    .buttonStyle(ToolActionStyle(.secondary, compact: true))
                    .accessibilityLabel(title)
                    .disabled(shelf.moving)
                }
                if order.customized {
                    Button { order.reset() } label: {
                        ManagerSymbol("arrow.uturn.backward")
                    }
                    .buttonStyle(ToolIconStyle())
                    .accessibilityLabel(L10n.tr("跟随系统", "Reset order"))
                    .help(L10n.tr("恢复浮窗和卡片的系统顺序，收藏仍置顶", "Reset shelf order to the system order. Favorites stay first."))
                }
                Button { useList.toggle() } label: {
                    ManagerSymbol(useList ? "square.grid.2x2" : "list.bullet")
                }.buttonStyle(ToolIconStyle())
                    .accessibilityLabel(useList ? L10n.tr("网格视图", "Grid view") : L10n.tr("列表视图", "List view"))
                    .help(useList ? L10n.tr("网格视图", "Grid view") : L10n.tr("列表视图", "List view"))
                Button { shelf.refresh() } label: {
                    ManagerSymbol("arrow.clockwise")
                }.buttonStyle(ToolIconStyle()).disabled(shelf.loading || shelf.moving)
                    .help(L10n.tr("刷新菜单栏", "Refresh menu bar")).accessibilityLabel(L10n.tr("刷新菜单栏", "Refresh menu bar"))
                Button { shelf.toggle() } label: {
                    Label(floating ? L10n.tr("关闭", "Close") : L10n.tr("聚合浮窗", "Open shelf"),
                          managerSymbol: floating ? "xmark" : "macwindow.on.rectangle")
                }.buttonStyle(ToolActionStyle(floating ? .secondary : .primary, compact: true))
            }
            if !floating { statusLine }
            if let image = shelf.strip {
                MenuStripPreview(image: image, dragScope: dragScope)
            } else if !shelf.loading && shelf.lastUpdate != nil {
                HStack {
                    Text(L10n.tr("当前没有预览画面，请确认菜单栏已显示并允许屏幕录制。", "No preview. Show the menu bar and allow screen recording."))
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    if !CGPreflightScreenCaptureAccess() {
                        Button(L10n.tr("录屏权限设置", "Screen Recording")) { shelf.screenPermissions() }
                            .buttonStyle(ToolActionStyle(.secondary, compact: true))
                    }
                }
            }
            if !shelf.accessible {
                HStack(spacing: 12) {
                    ManagerSymbol("hand.raised").foregroundStyle(.orange)
                    Text(MenuShelf.permissionGuide)
                        .font(.callout).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button(L10n.tr("管理权限", "Permissions")) { shelf.permissions() }
                        .buttonStyle(ToolActionStyle(.secondary, compact: true))
                }
            } else {
                filters
                if !shelf.hint.isEmpty {
                    Label(shelf.hint, managerSymbol: shelf.moving ? "arrow.left.and.right" :
                            (shelf.moveVerified ? "checkmark.circle" : "info.circle"))
                        .foregroundStyle(shelf.moveVerified ? Color.green : .secondary)
                        .font(.callout).lineLimit(floating ? 2 : nil)
                }
                if !shelf.loading && shelf.items.isEmpty {
                    Button(L10n.tr("检查图标权限", "Check icon permissions")) { shelf.permissions() }
                        .buttonStyle(ToolActionStyle(.secondary, compact: true))
                }
                let matches = results
                if matches.isEmpty {
                    if !shelf.loading {
                        HStack {
                            Text(shelf.items.isEmpty ? L10n.tr("系统暂未返回可操作图标。", "No items reported by macOS.") :
                                group == "*" && query.isEmpty && !onlyHidden ?
                                L10n.tr("还没有收藏。右键点图标可以收藏。", "Right-click an icon to add a favorite.") :
                                L10n.tr("当前筛选下没有图标。", "No items match this filter."))
                                .foregroundStyle(.secondary)
                            if !group.isEmpty || onlyHidden || !query.isEmpty {
                                Button(L10n.tr("查看全部", "Show all")) { query = ""; group = ""; onlyHidden = false }
                                    .buttonStyle(.link)
                            }
                        }
                    }
                } else {
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: useList ? 234 : 78, maximum: useList ? 360 : 112), spacing: 6)], spacing: 6) {
                                ForEach(matches) { item in
                                    sortableTile(item, matches: matches).id(item.id)
                                }
                            }.padding(1)
                        }
                        .frame(maxHeight: floating ? .infinity : 304)
                        .onChange(of: selection) { _, value in
                            if let value { proxy.scrollTo(value, anchor: .center) }
                        }
                    }
                }
                Label(L10n.tr("拖动卡片调整浮窗顺序，右键可收藏置顶或分组。",
                              "Drag tiles to reorder the shelf. Right-click to pin favorites or organize groups."),
                      managerSymbol: "hand.draw")
                    .font(.caption).foregroundStyle(Color.managerMuted)
            }
            if floating { Spacer(minLength: 0) }
        }.padding(floating ? 15 : 18)
        .background {
            if floating {
                MenuDashboardGlass()
            }
        }
        .tint(.managerAccent)
        .modifier(MenuSwitchConfirmation(pending: $pending))
        .onAppear { if floating { focused = true } }
        .onExitCommand {
            if adding { adding = false }
            else if !query.isEmpty { query = "" }
            else if floating { shelf.dismiss() }
        }
        .onChange(of: shelf.groups) { _, names in
            if group != "*" && !names.contains(group) { group = "" }
        }
        .onChange(of: query) { _, _ in selection = results.first?.id }
        .onChange(of: group) { _, _ in selection = nil }
        .onChange(of: onlyHidden) { _, _ in selection = nil }
    }

    @ViewBuilder private var statusLine: some View {
        if let time = shelf.lastUpdate, shelf.accessible {
            let shown = shelf.items.filter(\.visible).count
            HStack(spacing: 13) {
                Label(L10n.format("可见 \(shown)", "Visible \(shown)"), managerSymbol: "eye")
                Label(L10n.format("未显示 \(shelf.items.count - shown)", "Not visible \(shelf.items.count - shown)"),
                      managerSymbol: "eye.slash")
                Spacer(minLength: 4)
                Text(L10n.tr("上次读取", "Last read"))
                Text(time, style: .time)
            }
            .font(.system(size: 11, weight: .medium)).monospacedDigit()
            .foregroundStyle(Color.managerMuted)
        }
        if controls.busy {
            TaskActivity(L10n.tr("正在同步系统显示开关…", "Syncing visibility switches…"))
        } else if !controls.message.isEmpty {
            Label(controls.message, managerSymbol: controls.verified ? "checkmark.circle" : "exclamationmark.triangle")
                .font(.callout).foregroundStyle(controls.verified ? Color.managerAccent : .orange)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var filters: some View {
        HStack(spacing: 8) {
            if adding {
                TextField(L10n.tr("分组名称", "Group name"), text: $name)
                    .textFieldStyle(.roundedBorder).onSubmit(addGroup)
                Button(L10n.tr("取消", "Cancel")) { adding = false }
                    .buttonStyle(ToolActionStyle(.secondary, compact: true))
                Button(L10n.tr("新建分组", "Create group"), action: addGroup)
                    .buttonStyle(ToolActionStyle(.primary, compact: true)).disabled(!validName)
            } else {
                ManagerSymbol("magnifyingglass").foregroundStyle(.secondary)
                TextField(L10n.tr("搜索图标或应用", "Search status items"), text: $query)
                    .textFieldStyle(.plain).focused($focused)
                    .onKeyPress(.downArrow) { moveSelection(1) }
                    .onKeyPress(.upArrow) { moveSelection(-1) }
                    .onSubmit {
                        let candidates = results
                        if let target = candidates.first(where: { $0.id == selection }) ?? candidates.first { shelf.open(target) }
                    }
                    .help(L10n.tr("↑ ↓ 选择，回车打开，Esc 清空", "Use arrows to select, Return to open, Esc to clear"))
                if !query.isEmpty {
                    Button { query = "" } label: { ManagerSymbol("xmark.circle.fill") }
                        .buttonStyle(.plain).accessibilityLabel(L10n.tr("清空搜索", "Clear search"))
                }
                Toggle(L10n.tr("仅未显示", "Not visible"), isOn: $onlyHidden)
                    .toggleStyle(.switch).controlSize(.small).fixedSize()
                Menu {
                    Picker(L10n.tr("分组", "Group"), selection: $group) {
                        Text(L10n.tr("全部图标", "All items")).tag("")
                        Text(L10n.tr("我的收藏", "Favorites")).tag("*")
                        ForEach(shelf.groups, id: \.self) { Text($0).tag($0) }
                    }.pickerStyle(.inline)
                    Divider()
                    Button(L10n.tr("新建分组…", "New group…")) { name = ""; groupItem = nil; adding = true }
                    if shelf.groups.contains(group) {
                        Button(L10n.tr("解散此分组", "Remove this group")) { shelf.removeGroup(group) }
                    }
                } label: {
                    Text(group.isEmpty ? L10n.tr("全部图标", "All items") :
                         group == "*" ? L10n.tr("我的收藏", "Favorites") : group)
                        .lineLimit(1)
                }.frame(width: 112)
            }
        }
        .padding(.horizontal, 10).frame(height: 37)
        .background(Color.managerPanel.opacity(0.64), in: RoundedRectangle(cornerRadius: 11))
        .overlay(RoundedRectangle(cornerRadius: 11)
            .strokeBorder(Color.managerAccent.opacity(focused ? 0.84 : 0.16)).allowsHitTesting(false))
    }

    private func moveSelection(_ delta: Int) -> KeyPress.Result {
        let candidates = results
        guard !candidates.isEmpty else { return .ignored }
        let current = candidates.firstIndex(where: { $0.id == selection }) ?? (delta > 0 ? -1 : 0)
        selection = candidates[(current + delta + candidates.count) % candidates.count].id
        return .handled
    }

    private var validName: Bool {
        let label = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(20))
        return !label.isEmpty && label != "*" && !shelf.groups.contains(label)
    }

    private func addGroup() {
        guard validName else { return }
        let title = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(20))
        shelf.addGroup(title)
        if let groupItem, shelf.groups.contains(title) { shelf.assign(groupItem, to: title) }
        groupItem = nil
        adding = false
    }

    private func icon(_ item: ShelfItem) -> some View {
        Group {
            if let image = shelf.thumbnail(item) {
                Image(decorative: image, scale: 1).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 5))
            } else if let icon = item.icon {
                Image(nsImage: icon).resizable().scaledToFit()
            } else { ManagerSymbol("app.dashed") }
        }.frame(width: 49, height: 27)
    }

    private func peers(of item: ShelfItem, in matches: [ShelfItem]) -> [String] {
        let favorite = shelf.pinned(item)
        return matches.filter { $0.canOrganize && shelf.pinned($0) == favorite }.map(\.id)
    }

    @discardableResult private func reorder(_ id: String, onto destination: String) -> Bool {
        let current = results
        guard id != destination, let target = current.first(where: { $0.id == destination }),
              target.canOrganize else { return false }
        let peers = peers(of: target, in: current)
        guard peers.contains(id) else { return false }
        let all = shelf.filtered(query: "", group: "", onlyHidden: false)
        order.move(id, to: target.id, peers: peers, all: self.peers(of: target, in: all))
        selection = id
        return true
    }

    @ViewBuilder private func sortableTile(_ item: ShelfItem, matches: [ShelfItem]) -> some View {
        let ids = peers(of: item, in: matches)
        if item.canOrganize, ids.count > 1 || item.movable, let index = ids.firstIndex(of: item.id) {
            tile(item, ids: ids, index: index)
                .draggable(ShelfDrag(view: dragScope, id: item.id, favorite: shelf.pinned(item))) {
                    icon(item).padding(7).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
                }
                .dropDestination(for: ShelfDrag.self) { drops, _ in
                    dropTarget = nil
                    guard drops.count == 1, let drag = drops.first, drag.view == dragScope,
                          drag.favorite == shelf.pinned(item) else { return false }
                    return reorder(drag.id, onto: item.id)
                } isTargeted: { active in
                    if active { dropTarget = item.id }
                    else if dropTarget == item.id { dropTarget = nil }
                }
                .accessibilityActions { orderActions(ids, index: index) }
        } else {
            tile(item, ids: [], index: 0)
        }
    }

    @ViewBuilder private func orderActions(_ ids: [String], index: Int) -> some View {
        if index > 0 {
            Button(L10n.tr("移至首位", "Move to first")) { reorder(ids[index], onto: ids[0]) }
            Button(L10n.tr("前移一位", "Move earlier")) { reorder(ids[index], onto: ids[index-1]) }
        }
        if index+1 < ids.count {
            Button(L10n.tr("后移一位", "Move later")) { reorder(ids[index], onto: ids[index+1]) }
        }
    }

    private func tile(_ item: ShelfItem, ids: [String], index: Int) -> some View {
        Button { shelf.open(item) } label: {
            let selected = selection == item.id && focused
            let layout = useList ? AnyLayout(HStackLayout(spacing: 8)) : AnyLayout(VStackLayout(spacing: 5))
            layout {
                icon(item)
                if useList {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.name).font(.system(size: 12, weight: .medium)).lineLimit(1)
                        HStack(spacing: 4) {
                            if !item.visible { ManagerSymbol("eye.slash") }
                            Text(item.visible ? L10n.tr("可见", "Visible") : L10n.tr("未显示", "Not visible"))
                            if let membership = shelf.groupName(item) { Text("· " + membership) }
                            else if item.detail != item.name && !item.isHosted { Text("· " + item.detail) }
                        }.font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 5)
                } else {
                    Text(item.name).font(.system(size: 11, weight: .medium)).lineLimit(1).truncationMode(.tail)
                }
            }
            .frame(maxWidth: .infinity, minHeight: useList ? 47 : 61)
            .padding(.horizontal, useList ? 9 : 3)
            .background(selected ? Color.managerAccent.opacity(0.14) : Color.managerMuted.opacity(0.052), in: RoundedRectangle(cornerRadius: 10))
            .overlay {
                if dropTarget == item.id {
                    RoundedRectangle(cornerRadius: 10).strokeBorder(Color.managerAccent, lineWidth: 2)
                } else if selected {
                    RoundedRectangle(cornerRadius: 10).strokeBorder(Color.managerAccent.opacity(0.7))
                }
            }
            .overlay(alignment: .topTrailing) {
                if shelf.pinned(item) { ManagerSymbol("star.fill").foregroundStyle(.orange).font(.caption2).padding(4) }
            }
            .overlay(alignment: .topLeading) {
                if !item.visible && !useList { ManagerSymbol("eye.slash").foregroundStyle(.secondary).font(.caption2).padding(4) }
            }.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .modifier(ToolFeedback(radius: 10, tint: .managerAccent))
        .help([item.detail, item.name, item.visible ? L10n.tr("可见", "Visible") : L10n.tr("未显示", "Not visible"),
               shelf.groupName(item)].compactMap { $0 }.joined(separator: " · "))
        .accessibilityLabel(item.name + (item.visible ? L10n.tr("，可见", ", visible") : L10n.tr("，未显示", ", not visible")))
        .contextMenu {
            if item.movable && shelf.leftOfOverflow(item) {
                Button {
                    shelf.moveToRight(item)
                } label: {
                    Label(L10n.tr("移到双箭头右侧", "Move right of double arrow"), systemImage: "arrow.right.to.line")
                }.disabled(shelf.moving)
                Divider()
            }
            if item.canOrganize {
                Button(shelf.pinned(item) ? L10n.tr("取消收藏", "Unfavorite") : L10n.tr("收藏", "Favorite")) { shelf.togglePin(item) }
                if ids.count > 1 {
                    Menu(L10n.tr("浮窗排序", "Shelf order")) {
                        orderActions(ids, index: index)
                    }
                }
                if shelf.groupName(item) != nil {
                    Button(L10n.tr("移出分组", "Remove from group")) { shelf.assign(item, to: nil) }
                }
                ForEach(shelf.groups, id: \.self) { title in
                    Button(L10n.tr("移至 ", "Move to ") + title) { shelf.assign(item, to: title) }
                }
                Button(L10n.tr("新建分组…", "New group…")) { name = ""; groupItem = item; adding = true }
            } else {
                Text(L10n.tr("同名图标无法单独收藏", "Duplicate icons cannot be pinned individually"))
            }
            if !floating && MenuVisibility.native {
                Divider()
                if let row = controls.matching(item), row.editable {
                    Button(row.allowed ? L10n.format("隐藏「\(row.name)」菜单栏图标…", "Hide \(row.name) from menu bar…")
                        : L10n.format("允许「\(row.name)」显示…", "Allow \(row.name)…")) {
                        pending = row
                    }.disabled(controls.busy)
                } else {
                    Button(L10n.tr("同步系统显示开关", "Sync visibility switches")) { controls.sync() }.disabled(controls.busy)
                }
            }
        }
    }
}
