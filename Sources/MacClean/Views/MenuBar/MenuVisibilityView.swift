import MacCleanKit
import SwiftUI

struct MenuVisibilityView: View {
    private enum Section { case apps, system, disabled }
    @Bindable private var controls = MenuVisibility.shared
    @Bindable private var tools = DesktopTools.shared
    @State private var section = Section.apps
    @State private var query = ""
    @State private var pending: MenuSwitch?
    private var rows: [MenuSwitch] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return controls.rows.filter { row in
            let match = switch section {
            case .apps: !row.system
            case .system: row.system
            case .disabled: !row.allowed
            }
            return match && (term.isEmpty || row.name.localizedStandardContains(term))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 9) {
                Label(L10n.tr("系统显示开关", "Menu bar visibility"), managerSymbol: "switch.2")
                    .font(.headline)
                Spacer()
                Button { controls.openSettings() } label: {
                    Label(L10n.tr("系统设置", "Settings"), managerSymbol: "arrow.up.forward.app")
                }.buttonStyle(ToolActionStyle(.secondary, compact: true))
                Button { controls.sync() } label: {
                    Label(L10n.tr("同步开关", "Read switches"), managerSymbol: "arrow.clockwise")
                }.buttonStyle(ToolActionStyle(.primary, compact: true))
            }.disabled(controls.busy)
            Text(L10n.tr("同步时会打开系统设置，读取允许出现在菜单栏的应用和系统项目。已允许的应用可能尚未运行。",
                         "Sync opens System Settings to read which apps and controls may appear. An allowed app may not be running."))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if !MenuShelf.shared.accessible {
                Button(MenuShelf.permissionName) { MenuShelf.shared.permissions() }
                    .buttonStyle(ToolActionStyle(.secondary, compact: true))
            }
            if controls.busy {
                TaskActivity(L10n.tr("正在同步系统显示开关…", "Syncing visibility switches…"))
            } else if !controls.message.isEmpty {
                Label(controls.message, managerSymbol: controls.verified ? "checkmark.circle.fill" : "exclamationmark.triangle")
                    .font(.callout).foregroundStyle(controls.verified ? Color.green : .orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let time = controls.updated {
                let apps = controls.rows.filter { !$0.system }
                let system = controls.rows.filter(\.system)
                HStack {
                    Text(L10n.tr("允许显示", "Allowed"))
                    if !apps.isEmpty {
                        Text(L10n.format("应用 \(apps.filter(\.allowed).count)/\(apps.count)", "Apps \(apps.filter(\.allowed).count)/\(apps.count)"))
                    }
                    Text(L10n.format("系统 \(system.filter(\.allowed).count)/\(system.count)", "System \(system.filter(\.allowed).count)/\(system.count)"))
                    Spacer()
                    Text(L10n.tr("上次同步", "Last sync"))
                    Text(time, style: .time)
                }.font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                FilterToolbar(filterFirst: false) {
                    HStack(spacing: 6) {
                        ManagerSymbol("magnifyingglass").foregroundStyle(.secondary)
                        TextField(L10n.tr("查找开关", "Search switches"), text: $query).textFieldStyle(.plain)
                        if !query.isEmpty {
                            Button { query = "" } label: { ManagerSymbol("xmark.circle.fill") }
                                .buttonStyle(ToolIconStyle(compact: true)).accessibilityLabel(L10n.tr("清除", "Clear"))
                        }
                    }.padding(.horizontal, 9).frame(height: 31).background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 8))
                    ToolFilter(title: L10n.tr("类型", "Type"), selection: $section, options: [
                        .init(.apps, L10n.tr("应用", "Apps"), "app"),
                        .init(.system, L10n.tr("系统", "System"), "gearshape"),
                        .init(.disabled, L10n.tr("已关闭", "Off"), "eye.slash")
                    ])
                }
                let matches = rows
                if matches.isEmpty {
                    HStack(spacing: 9) {
                        Text(L10n.tr("没有匹配的开关", "No matching switches")).foregroundStyle(Color.managerMuted)
                        if !query.isEmpty {
                            Button(L10n.tr("清空搜索", "Clear search")) { query = "" }.buttonStyle(.link)
                        }
                    }.padding(.vertical, 8)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 202), spacing: 10)], spacing: 6) {
                        ForEach(matches) { row in
                            Toggle(isOn: Binding(get: { row.allowed }, set: { _ in pending = row })) {
                                HStack(spacing: 6) {
                                    ManagerSymbol(row.system ? "gearshape" : "app")
                                        .foregroundStyle(row.allowed ? Color.managerAccent : .secondary)
                                    Text(row.name).lineLimit(1).truncationMode(.middle)
                                    Spacer(minLength: 1)
                                    if !row.editable { ManagerSymbol("lock").font(.caption) }
                                }
                            }
                            .toggleStyle(.switch).controlSize(.small).disabled(!row.editable || controls.busy)
                            .help(row.editable ? row.name : L10n.tr("本应用、重名项和受限开关请在系统设置中管理。",
                                                                "Manage this app, duplicates and restricted items in System Settings."))
                            .padding(.horizontal, 10).frame(height: 36)
                            .background(row.allowed ? Color.managerAccent.opacity(0.075) : Color.managerMuted.opacity(0.05),
                                        in: RoundedRectangle(cornerRadius: 10))
                        }
                    }
                }
            }
            Divider()
            HStack {
                Toggle(L10n.tr("菜单栏浮窗按钮", "Shelf button"), isOn: Binding(get: { tools.enabled }, set: { tools.setEnabled($0) }))
                Spacer()
                if tools.enabled && tools.revealOnHover {
                    Picker(L10n.tr("延迟", "Delay"), selection: $tools.hoverDelay) {
                        ForEach([150, 350, 600, 1000], id: \.self) { t in Text(L10n.format("\(t) 毫秒", "\(t) ms")).tag(t) }
                    }.fixedSize()
                }
                Toggle(L10n.tr("悬停打开", "Open on hover"), isOn: $tools.revealOnHover).disabled(!tools.enabled)
            }.toggleStyle(.switch).controlSize(.small)
        }
        .padding(18).toolSurface()
        .onChange(of: controls.updated, initial: true) { _, _ in
            if !controls.rows.isEmpty && controls.rows.allSatisfy(\.system) { section = .system }
        }
        .modifier(MenuSwitchConfirmation(pending: $pending))
    }
}

// A context-menu request and its alert belong to the initiating window. The
// actual settings reader remains shared and validates the switch again.
struct MenuSwitchConfirmation: ViewModifier {
    @Binding var pending: MenuSwitch?
    private let controls = MenuVisibility.shared

    func body(content: Content) -> some View {
        content.alert(L10n.tr("修改系统菜单栏？", "Change the menu bar?"),
               isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
               presenting: pending) { row in
            Button(L10n.tr("取消", "Cancel"), role: .cancel) {}
            Button(row.allowed ? L10n.tr("关闭显示", "Turn off") : L10n.tr("允许显示", "Allow")) {
                controls.sync(change: row)
            }.disabled(controls.busy)
        } message: { row in
            Text(row.allowed
                 ? L10n.format("将在系统设置中关闭「\(row.name)」的菜单栏显示。此设置会保留，之后可在“已关闭”中恢复。",
                           "Turn off \(row.name) in System Settings. This persists until you restore it under Off.")
                 : L10n.format("将在系统设置中允许「\(row.name)」显示。正在运行的应用可能需要重启。",
                           "Allow \(row.name) in System Settings. An open app might need to restart."))
        }
    }
}
