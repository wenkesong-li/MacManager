import SwiftUI
import MacCleanKit

/// Public workspace APIs only. Keep visibility snapshots so SwiftUI reacts
/// to an app hiding without its NSRunningApplication identity changing.
struct RunningAppsView: View {
    private struct Entry: Identifiable {
        let app: NSRunningApplication
        let name: String
        let hidden: Bool
        var id: pid_t { app.processIdentifier }
    }

    private enum Scope { case all, visible, hidden }

    @Environment(\.dismiss) private var dismiss
    @State private var apps: [Entry] = []
    @State private var query = ""
    @State private var scope: Scope = .all
    @State private var selected = Set<pid_t>()
    @State private var lastChanges: [Entry] = []
    @State private var failed = false
    private let workspace = NSWorkspace.shared

    private var filtered: [Entry] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return apps.filter { item in
            guard scope == .all || (scope == .hidden) == item.hidden else { return false }
            return term.isEmpty || item.name.localizedCaseInsensitiveContains(term)
                || item.app.bundleIdentifier?.localizedCaseInsensitiveContains(term) == true
        }
    }

    var body: some View {
        let rows = filtered
        let selection = rows.filter { selected.contains($0.id) }
        VStack(spacing: 12) {
            HStack {
                Text(L10n.tr("程序坞中的运行应用", "Running Dock apps")).font(.title2.bold())
                Spacer()
                if !lastChanges.isEmpty {
                    Button { undo() } label: {
                        Label(L10n.tr("撤销上次操作", "Undo last change"), managerSymbol: "arrow.uturn.backward")
                    }.buttonStyle(ToolActionStyle(.secondary, compact: true))
                }
                Button(L10n.tr("完成", "Done")) { dismiss() }
                    .buttonStyle(ToolActionStyle(.primary, compact: true)).keyboardShortcut(.cancelAction)
            }
            FilterToolbar(filterFirst: false) {
                HStack(spacing: 9) {
                    ManagerSymbol("magnifyingglass").foregroundStyle(.secondary)
                    TextField(L10n.tr("应用名称或标识符", "Name or bundle ID"), text: $query)
                        .textFieldStyle(.plain)
                        .onSubmit { if let only = rows.first, rows.count == 1 { activate(only) } }
                    if !query.isEmpty {
                        Button { query = "" } label: { ManagerSymbol("xmark.circle.fill") }
                            .buttonStyle(.plain).foregroundStyle(.secondary)
                            .accessibilityLabel(L10n.tr("清除搜索", "Clear search"))
                    }
                }
                ToolFilter(title: L10n.tr("窗口状态", "Visibility"), selection: $scope, options: [
                    .init(.all, L10n.tr("全部", "All"), "square.grid.2x2"),
                    .init(.visible, L10n.tr("已显示", "Shown"), "eye"),
                    .init(.hidden, L10n.tr("已隐藏", "Hidden"), "eye.slash")
                ])
            }.padding(11).toolSurface()
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Toggle(L10n.tr("全选", "Select all"), isOn: Binding(
                        get: { !rows.isEmpty && selection.count == rows.count },
                        set: { selected = $0 ? Set(rows.map(\.id)) : [] }
                    )).toggleStyle(.checkbox).disabled(rows.isEmpty)
                    Text("\(selection.count) / \(rows.count)").font(.callout).monospacedDigit().foregroundStyle(.secondary)
                    Spacer()
                    Button(L10n.tr("显示所选", "Show selected")) { apply(selection, hide: false) }
                        .disabled(!selection.contains(where: \.hidden))
                    Button(L10n.tr("隐藏所选", "Hide selected")) { apply(selection, hide: true) }
                        .disabled(!selection.contains { !$0.hidden })
                }
                .buttonStyle(ToolActionStyle(.secondary, compact: true))
                .padding(.horizontal, 14).padding(.vertical, 8)
                Divider()
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(rows) { entry in
                            row(entry)
                            if entry.id != rows.last?.id { Divider().padding(.leading, 78) }
                        }
                    }
                }
                .overlay {
                    if rows.isEmpty {
                        Text(L10n.tr("没有匹配的应用", "No matching apps")).foregroundStyle(.secondary)
                    }
                }
            }.toolSurface()
            HStack {
                Text(L10n.tr("仅控制窗口显示，应用会在后台继续运行。", "Hiding leaves apps running in the background."))
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.Desktop-Settings.extension") {
                        NSWorkspace.shared.open(url)
                    }
                } label: {
                    Label(L10n.tr("桌面与程序坞设置", "Desktop & Dock settings"), managerSymbol: "arrow.up.forward.app")
                }.buttonStyle(ToolActionStyle(.secondary, compact: true))
            }
        }
        .padding(20).frame(width: 570, height: 458)
        .onAppear(perform: refresh)
        .onChange(of: scope) { _, _ in selected.removeAll() }
        .onChange(of: query) { _, _ in selected.removeAll() }
        .onReceive(workspace.notificationCenter.publisher(for: NSWorkspace.didLaunchApplicationNotification)) { _ in refresh() }
        .onReceive(workspace.notificationCenter.publisher(for: NSWorkspace.didTerminateApplicationNotification)) { _ in refresh() }
        .onReceive(workspace.notificationCenter.publisher(for: NSWorkspace.didHideApplicationNotification)) { _ in refresh() }
        .onReceive(workspace.notificationCenter.publisher(for: NSWorkspace.didUnhideApplicationNotification)) { _ in refresh() }
        .alert(L10n.tr("部分应用未响应，请稍后重试。", "Some apps did not respond. Try again."), isPresented: $failed) {
            Button(L10n.tr("好", "OK"), role: .cancel) {}
        }
    }

    private func row(_ entry: Entry) -> some View {
        HStack(spacing: 10) {
            Toggle(entry.name, isOn: Binding(get: { selected.contains(entry.id) }, set: { chosen in
                if chosen { selected.insert(entry.id) } else { selected.remove(entry.id) }
            })).toggleStyle(.checkbox).labelsHidden()
            Button { activate(entry) } label: {
                HStack(spacing: 10) {
                    Image(nsImage: entry.app.icon ?? NSApp.applicationIconImage).resizable().frame(width: 32, height: 32)
                    Text(entry.name).lineLimit(1)
                    if entry.hidden {
                        Text(L10n.tr("已隐藏", "Hidden")).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                }.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(entry.app.bundleIdentifier ?? entry.name)
            Button(entry.hidden ? L10n.tr("显示", "Show") : L10n.tr("隐藏", "Hide")) {
                apply([entry], hide: !entry.hidden)
            }.buttonStyle(ToolActionStyle(.secondary, compact: true))
            Button(L10n.tr("切换", "Switch")) { activate(entry) }
                .buttonStyle(ToolActionStyle(.primary, compact: true))
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(selected.contains(entry.id) ? Color.accentColor.opacity(0.08) : .clear)
    }

    private func activate(_ entry: Entry) {
        guard !entry.app.isTerminated else { refresh(); return }
        if entry.app.isHidden { entry.app.unhide() }
        if entry.app.activate() { dismiss() } else { failed = true }
    }

    private func apply(_ entries: [Entry], hide: Bool) {
        var accepted: [Entry] = []
        for entry in entries where !entry.app.isTerminated && entry.hidden != hide && entry.app.isHidden == entry.hidden {
            if hide ? entry.app.hide() : entry.app.unhide() { accepted.append(entry) }
            else { failed = true }
        }
        if !accepted.isEmpty { lastChanges = accepted }
        selected.removeAll()
        refresh()
    }

    private func undo() {
        // Restore only the original live instances, not a relaunched app
        // with the same name, and skip apps already restored elsewhere.
        var retry: [Entry] = []
        for entry in lastChanges where !entry.app.isTerminated && entry.app.isHidden != entry.hidden {
            if !(entry.hidden ? entry.app.hide() : entry.app.unhide()) { retry.append(entry) }
        }
        lastChanges = retry
        failed = !retry.isEmpty
        refresh()
    }

    private func refresh() {
        apps = workspace.runningApplications.compactMap { app in
            guard app.activationPolicy == .regular, !app.isTerminated,
                  app.processIdentifier != NSRunningApplication.current.processIdentifier else { return nil }
            return Entry(app: app, name: app.localizedName ?? app.bundleIdentifier ?? "", hidden: app.isHidden)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        selected.formIntersection(filtered.map(\.id))
        lastChanges.removeAll { $0.app.isTerminated }
    }
}
