import SwiftUI
import MacCleanKit

struct FinderActionsView: View {
    @State private var store = FinderActionStore()
    @State private var pending: FinderService?
    @Environment(\.moduleIsSelected) private var visible

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                ToolHeader(item: .finderActions, subtitle: L10n.tr("选择要在访达右键菜单中使用的操作", "Manage actions in the Finder context menu"))
                Button { store.refresh() } label: {
                    Label(L10n.tr("刷新", "Refresh"), systemImage: "arrow.clockwise")
                }.buttonStyle(ToolActionStyle(.secondary))
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 13) {
                        Image(systemName: "finder").font(.title).foregroundStyle(.cyan)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(L10n.tr("访达  ›  右键  ›  快速操作或服务", "Finder  ›  Right-click  ›  Quick Actions or Services"))
                                .font(.headline)
                            Text(L10n.tr("先开启下方操作，再右键点选文件或文件夹。若未出现，请检查系统的「键盘快捷键 → 服务」。",
                                         "Enable actions below, then right-click a file or folder. If missing, check Keyboard Shortcuts → Services."))
                                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer()
                        Button {
                            if let url = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension") {
                                NSWorkspace.shared.open(url)
                            }
                        } label: {
                            Label(L10n.tr("系统设置", "Settings"), systemImage: "arrow.up.forward")
                        }.buttonStyle(ToolActionStyle(.secondary, compact: true))
                    }.padding(16).toolSurface()
                    sectionHeader(L10n.tr("内置操作", "Built-in actions"), store.enabled.count, FinderAction.allCases.count)
                    VStack(spacing: 0) {
                        ForEach(FinderAction.allCases) { action in
                            row(action.title, detail: action.detail, symbol: action.icon,
                                enabled: Binding(get: { store.enabled.contains(action) },
                                                 set: { store.set(action, enabled: $0) }))
                            if action != FinderAction.allCases.last { Divider().padding(.leading, 60) }
                        }
                    }.toolSurface()
                    sectionHeader(L10n.tr("本机服务", "Local services"), store.existing.filter(\.enabled).count, store.existing.count)
                    if store.existing.isEmpty {
                        Text(L10n.tr("在个人「资源库 / Services」中未找到其他服务。", "No other services in your personal Library/Services folder."))
                            .foregroundStyle(.secondary).padding(.horizontal, 6)
                    } else {
                        VStack(spacing: 0) {
                            ForEach(store.existing) { entry in
                                row(entry.title, detail: entry.enabled ? L10n.tr("已安装", "Installed") : L10n.tr("已停用，可恢复", "Paused · restorable"),
                                    symbol: "puzzlepiece.extension", url: entry.url, enabled: Binding(get: { entry.enabled }, set: { value in
                                        if value { store.toggle(entry) } else { pending = entry }
                                    }))
                                if entry.id != store.existing.last?.id { Divider().padding(.leading, 60) }
                            }
                        }.toolSurface()
                    }
                    Text(L10n.tr("只列出个人目录中的工作流程和服务包。系统菜单、扩展与快捷指令由 macOS 另行管理。",
                                "Only user workflows and service bundles are listed. macOS manages system commands, extensions and Shortcuts separately."))
                        .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 6)
                }.padding(.horizontal, 1)
            }
        }.padding(24)
        .onChange(of: visible, initial: true) { _, selected in if selected { store.refresh() } }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if visible { store.refresh() }
        }
        .alert(L10n.tr("停用此服务？", "Pause this service?"), isPresented: Binding(
            get: { pending != nil }, set: { if !$0 { pending = nil } }), presenting: pending
        ) { entry in
            Button(L10n.tr("取消", "Cancel"), role: .cancel) {}
            Button(L10n.tr("停用", "Pause")) { store.toggle(entry) }
        } message: { entry in
            Text(L10n.tr("「\(entry.title)」会暂存到 Mac Manager 的应用支持目录，其他应用也将无法使用此服务。随时可在这里重新开启。",
                         "\(entry.title) will move to Mac Manager’s Application Support folder and become unavailable to other apps. Re-enable it here at any time."))
        }
        .alert(L10n.tr("无法变更右键操作", "Could not change Finder actions"), isPresented: Binding(
            get: { !store.error.isEmpty }, set: { if !$0 { store.error = "" } })
        ) {
            Button(L10n.tr("好", "OK"), role: .cancel) {}
        } message: { Text(store.error) }
    }

    private func sectionHeader(_ title: String, _ count: Int, _ total: Int) -> some View {
        HStack {
            Text(title).font(.headline)
            Spacer()
            Text("\(count) / \(total)").font(.callout.monospacedDigit()).foregroundStyle(.secondary)
        }.padding(.horizontal, 6)
    }

    private func row(_ title: String, detail: String, symbol: String, url: URL? = nil, enabled: Binding<Bool>) -> some View {
        HStack(spacing: 10) {
            Button { enabled.wrappedValue.toggle() } label: {
                HStack(spacing: 12) {
                    Image(systemName: symbol).font(.system(size: 16, weight: .medium))
                        .frame(width: 34, height: 34).foregroundStyle(Color.indigo)
                        .background(.indigo.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(title).fontWeight(.medium).lineLimit(1)
                        Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            if let url {
                Button { NSWorkspace.shared.activateFileViewerSelecting([url]) } label: {
                    Image(systemName: "folder")
                }.buttonStyle(ToolIconStyle()).help(L10n.tr("在访达中显示", "Reveal in Finder"))
            }
            Toggle(title, isOn: enabled).toggleStyle(.switch).labelsHidden()
        }.padding(.horizontal, 16).padding(.vertical, 11)
    }
}
