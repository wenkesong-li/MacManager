import SwiftUI
import MacCleanKit

/// Show regular apps only. Use public workspace APIs without editing Dock preferences.
struct RunningAppsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var apps: [NSRunningApplication] = []
    @State private var query = ""
    @State private var failed = false
    private let workspace = NSWorkspace.shared

    private var filtered: [NSRunningApplication] {
        apps.filter { query.isEmpty || $0.localizedName?.localizedCaseInsensitiveContains(query) == true }
    }

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Text(L10n.tr("程序坞中的运行应用", "Running Dock apps")).font(.title2.bold())
                Spacer()
                Button(L10n.tr("完成", "Done")) { dismiss() }
                    .buttonStyle(ToolActionStyle(.primary, compact: true)).keyboardShortcut(.cancelAction)
            }
            HStack(spacing: 9) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(L10n.tr("搜索运行中的应用", "Search running apps"), text: $query).textFieldStyle(.plain)
                Text("\(filtered.count)").foregroundStyle(.secondary)
            }.padding(11).toolSurface()
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(filtered, id: \.processIdentifier) { app in
                        row(app)
                        if app != filtered.last { Divider().padding(.leading, 55) }
                    }
                }
            }.toolSurface()
            .overlay {
                if filtered.isEmpty {
                    Text(L10n.tr("没有匹配的应用", "No matching apps")).foregroundStyle(.secondary)
                }
            }
            HStack {
                Text(L10n.tr("隐藏窗口会让应用继续运行。", "Hidden apps keep running."))
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.Desktop-Settings.extension") {
                        NSWorkspace.shared.open(url)
                    }
                } label: {
                    Label(L10n.tr("桌面与程序坞设置", "Desktop & Dock settings"), systemImage: "arrow.up.forward.app")
                }.buttonStyle(ToolActionStyle(.secondary, compact: true))
            }
        }
        .padding(22).frame(width: 510, height: 450)
        .onAppear(perform: refresh)
        .onReceive(workspace.notificationCenter.publisher(for: NSWorkspace.didLaunchApplicationNotification)) { _ in refresh() }
        .onReceive(workspace.notificationCenter.publisher(for: NSWorkspace.didTerminateApplicationNotification)) { _ in refresh() }
        .onReceive(workspace.notificationCenter.publisher(for: NSWorkspace.didHideApplicationNotification)) { _ in refresh() }
        .onReceive(workspace.notificationCenter.publisher(for: NSWorkspace.didUnhideApplicationNotification)) { _ in refresh() }
        .alert(L10n.tr("应用未响应，请稍后重试。", "The app did not respond. Try again."), isPresented: $failed) {
            Button(L10n.tr("好", "OK"), role: .cancel) {}
        }
    }

    private func row(_ app: NSRunningApplication) -> some View {
        let name = app.localizedName ?? app.bundleIdentifier ?? ""
        return HStack(spacing: 10) {
            Button { activate(app) } label: {
                HStack(spacing: 11) {
                    Image(nsImage: app.icon ?? NSApp.applicationIconImage).resizable().frame(width: 32, height: 32)
                    Text(name).lineLimit(1)
                    if app.isHidden {
                        Text(L10n.tr("已隐藏", "Hidden")).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            Button(app.isHidden ? L10n.tr("显示", "Show") : L10n.tr("隐藏", "Hide")) {
                failed = !(app.isHidden ? app.unhide() : app.hide())
                refresh()
            }.buttonStyle(ToolActionStyle(.secondary, compact: true))
            Button(L10n.tr("切换", "Switch")) { activate(app) }
                .buttonStyle(ToolActionStyle(.primary, compact: true))
        }.padding(.horizontal, 13).padding(.vertical, 9)
    }

    private func activate(_ app: NSRunningApplication) {
        if app.isHidden { app.unhide() }
        if app.activate() { dismiss() } else { failed = true }
    }

    private func refresh() {
        apps = workspace.runningApplications.filter {
            $0.activationPolicy == .regular && !$0.isTerminated && $0.processIdentifier != NSRunningApplication.current.processIdentifier
        }.sorted {
            ($0.localizedName ?? "").localizedStandardCompare($1.localizedName ?? "") == .orderedAscending
        }
    }
}
