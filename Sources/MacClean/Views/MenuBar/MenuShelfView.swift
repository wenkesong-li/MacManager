import SwiftUI
import MacCleanKit

struct MenuShelfView: View {
    let floating: Bool
    @State private var group: String
    @State private var query = ""
    @State private var onlyHidden = false
    @State private var selection: String?
    @AppStorage("shelf.useList") private var useList = false
    @Bindable private var controls = MenuVisibility.shared

    init(floating: Bool = false, favoritesOnly: Bool = false) {
        self.floating = floating
        _group = State(initialValue: favoritesOnly ? "*" : "")
    }

    private var results: [ShelfItem] {
        shelf.filtered(query: query, group: group, onlyHidden: onlyHidden)
    }
    @Bindable private var shelf = MenuShelf.shared
    @State private var adding = false
    @State private var name = ""
    @State private var groupItem: ShelfItem?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 8) {
                Label(L10n.tr("实时菜单栏", "Live menu bar"), systemImage: "menubar.rectangle").font(.headline)
                if shelf.loading { ProgressView().controlSize(.small) }
                else if let time = shelf.lastUpdate {
                    Text(time, style: .time).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                }
                Spacer()
                Button { useList.toggle() } label: {
                    Image(systemName: useList ? "square.grid.2x2" : "list.bullet")
                }.buttonStyle(ToolIconStyle())
                    .accessibilityLabel(useList ? L10n.tr("网格视图", "Grid view") : L10n.tr("列表视图", "List view"))
                    .help(useList ? L10n.tr("网格视图", "Grid view") : L10n.tr("列表视图", "List view"))
                Button { shelf.refresh() } label: {
                    Image(systemName: "arrow.clockwise")
                }.buttonStyle(ToolIconStyle()).help(L10n.tr("刷新菜单栏", "Refresh menu bar")).accessibilityLabel(L10n.tr("刷新菜单栏", "Refresh menu bar"))
                Button { shelf.toggle() } label: {
                    Label(floating ? L10n.tr("关闭", "Close") : L10n.tr("聚合浮窗", "Open shelf"),
                          systemImage: floating ? "xmark" : "macwindow.on.rectangle")
                }.buttonStyle(ToolActionStyle(.secondary, compact: true))
            }
            if let image = shelf.strip {
                Image(decorative: image, scale: 1).resizable().interpolation(.high).scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 7))
                    .overlay {
                        GeometryReader { proxy in
                            Color.clear.contentShape(Rectangle())
                                .onTapGesture(coordinateSpace: .local) { location in
                                    shelf.openFromPreview(x: location.x, width: proxy.size.width)
                                }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: 46, alignment: .trailing)
                    .accessibilityLabel(L10n.tr("当前显示器菜单栏实时预览", "Live menu bar on this display"))
                    .help(L10n.tr("当前显示器的实时菜单栏。单击可操作的图标打开菜单。", "Live menu bar. Click an available item to open its menu."))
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
                    Image(systemName: "hand.raised").foregroundStyle(.orange)
                    Text(MenuShelf.permissionGuide)
                        .font(.callout).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button(L10n.tr("管理权限", "Permissions")) { shelf.permissions() }
                        .buttonStyle(ToolActionStyle(.secondary, compact: true))
                }
            } else {
                filters
                if !shelf.hint.isEmpty { Text(shelf.hint).foregroundStyle(.orange).font(.callout) }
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
                                ForEach(matches) { item in tile(item).id(item.id) }
                            }.padding(1)
                        }
                        .frame(maxHeight: floating ? .infinity : 164)
                        .onChange(of: selection) { _, value in
                            if let value { proxy.scrollTo(value, anchor: .center) }
                        }
                    }
                }
                if !floating {
                    Text(L10n.tr("可见 \(shelf.items.filter(\.visible).count)  ·  未显示 \(shelf.items.filter { !$0.visible }.count)    点击打开原菜单，右键收藏或分组。",
                                 "Visible \(shelf.items.filter(\.visible).count) · Not visible \(shelf.items.filter { !$0.visible }.count)   Click to open, right-click to organize."))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            if floating { Spacer(minLength: 0) }
        }.padding(floating ? 15 : 18)
        .background {
            if floating {
                RoundedRectangle(cornerRadius: 18).fill(.regularMaterial)
                    .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.primary.opacity(0.14)))
            }
        }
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
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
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
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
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
        .background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 10))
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
            } else { Image(systemName: "app.dashed") }
        }.frame(width: 49, height: 27)
    }

    private func tile(_ item: ShelfItem) -> some View {
        Button { shelf.open(item) } label: {
            let selected = selection == item.id && focused
            let layout = useList ? AnyLayout(HStackLayout(spacing: 8)) : AnyLayout(VStackLayout(spacing: 5))
            layout {
                icon(item)
                if useList {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.name).font(.system(size: 12, weight: .medium)).lineLimit(1)
                        HStack(spacing: 4) {
                            if !item.visible { Image(systemName: "eye.slash") }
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
            .background(selected ? Color.indigo.opacity(0.14) : .primary.opacity(0.047), in: RoundedRectangle(cornerRadius: 10))
            .overlay {
                if selected { RoundedRectangle(cornerRadius: 10).strokeBorder(.indigo.opacity(0.7)) }
            }
            .overlay(alignment: .topTrailing) {
                if shelf.pinned(item) { Image(systemName: "star.fill").foregroundStyle(.orange).font(.caption2).padding(4) }
            }
            .overlay(alignment: .topLeading) {
                if !item.visible && !useList { Image(systemName: "eye.slash").foregroundStyle(.secondary).font(.caption2).padding(4) }
            }.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .modifier(ToolFeedback(radius: 10, tint: .indigo))
        .help([item.detail, item.name, item.visible ? L10n.tr("可见", "Visible") : L10n.tr("未显示", "Not visible"),
               shelf.groupName(item)].compactMap { $0 }.joined(separator: " · "))
        .accessibilityLabel(item.name + (item.visible ? L10n.tr("，可见", ", visible") : L10n.tr("，未显示", ", not visible")))
        .contextMenu {
            if item.canOrganize {
                Button(shelf.pinned(item) ? L10n.tr("取消收藏", "Unfavorite") : L10n.tr("收藏", "Favorite")) { shelf.togglePin(item) }
                if shelf.pinned(item) {
                    Button(L10n.tr("移到收藏首位", "Move to first favorite")) { shelf.prioritize(item) }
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
                    Button(row.allowed ? L10n.tr("隐藏「\(row.name)」菜单栏图标…", "Hide \(row.name) from menu bar…")
                        : L10n.tr("允许「\(row.name)」显示…", "Allow \(row.name)…")) {
                        controls.pending = row
                    }.disabled(controls.busy)
                } else {
                    Button(L10n.tr("同步系统显示开关", "Sync visibility switches")) { controls.sync() }.disabled(controls.busy)
                }
            }
        }
    }
}
