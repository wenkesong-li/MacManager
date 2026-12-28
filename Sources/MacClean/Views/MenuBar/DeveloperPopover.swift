import AppKit
import MacCleanKit
import SwiftUI

struct DeveloperPopover: View {
    static let width: CGFloat = 324
    let maxHeight: CGFloat
    private let control = DeveloperControl.shared
    private let menu = DeveloperStatusItem.shared
    private let launchers = DeveloperLaunchers.shared
    @Environment(\.colorScheme) private var scheme

    private var scanning: Bool { control.scanning || launchers.scanning }
    private var locked: Bool { control.scanning || control.busy || ManagedUpgradeCenter.shared.busy }
    private var ink: Color {
        scheme == .dark ? Color(red: 0.9, green: 0.94, blue: 1) : Color(red: 0.1, green: 0.19, blue: 0.32)
    }
    private var pinned: [DeveloperLaunchers.App] {
        let paths = UserDefaults.standard.stringArray(forKey: "developerPinnedApps") ?? []
        return paths.compactMap { id in launchers.apps.first { $0.id == id && $0.available } }
    }

    var body: some View {
        let rows = control.runtimes.map { ($0, control.control(for: $0)) }
        let available = max(80, maxHeight - 108)
        VStack(spacing: 0) {
            header(running: rows.filter { $0.1.running }.count)
            Divider()
            ViewThatFits(in: .vertical) {
                services(rows).fixedSize(horizontal: false, vertical: true)
                ScrollView { services(rows) }.frame(height: available)
            }
            .frame(maxHeight: available)
            .fixedSize(horizontal: false, vertical: true)
            Divider()
            footer
        }
        .foregroundStyle(ink)
        .frame(width: Self.width)
        .fixedSize(horizontal: false, vertical: true)
        .background {
            RoundedRectangle(cornerRadius: 19, style: .continuous)
                .fill(scheme == .dark ? Color(red: 0.10, green: 0.13, blue: 0.18).opacity(0.86)
                                       : Color(red: 0.966, green: 0.979, blue: 1).opacity(0.9))
        }
        .onChange(of: LocalDeveloperServices.shared.revision) {
            if !control.busy { control.refresh() }
        }
    }

    private func header(running: Int) -> some View {
        HStack(spacing: 7) {
            Text(L10n.tr("环境控制", "Services")).font(.system(size: 16, weight: .semibold))
            Circle().fill(running > 0 ? Color.green : .secondary).frame(width: 6, height: 6)
                .padding(.leading, 3)
            Text(L10n.tr("\(running) 个运行中", "\(running) running"))
                .font(.system(size: 12).monospacedDigit()).foregroundStyle(ink.opacity(0.7))
            Spacer(minLength: 0)
            Button(action: control.refresh) {
                if scanning || control.busy { ProgressView().controlSize(.small).frame(width: 29, height: 29) }
                else { Image(systemName: "arrow.clockwise").frame(width: 29, height: 29).contentShape(Rectangle()) }
            }
            .accessibilityLabel(L10n.tr("刷新应用和服务", "Refresh apps and services"))
            .help(L10n.tr("刷新应用和服务", "Refresh apps and services"))
            .modifier(ToolFeedback(radius: 8, tint: ink))
            .disabled(scanning || control.busy)
            Button { menu.showOptions() } label: {
                Image(systemName: "power").font(.system(size: 17, weight: .medium))
                    .frame(width: 29, height: 29).contentShape(Rectangle())
            }
            .modifier(ToolFeedback(radius: 8, tint: ink))
            .accessibilityLabel(L10n.tr("服务控制与退出", "Service controls and quit"))
            .help(L10n.tr("服务控制、隐藏图标或退出", "Manage services, hide icon or quit"))
        }
        .font(.system(size: 15, weight: .medium)).buttonStyle(.plain)
        .padding(.leading, 19).padding(.trailing, 13).frame(height: 56)
    }

    private func services(_ rows: [(DeveloperRuntime, DeveloperControl.State)]) -> some View {
        VStack(spacing: 0) {
            if let message = launchers.message ?? control.message, !message.isEmpty {
                HStack {
                    Text(message).lineLimit(2).help(message).font(.callout).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Button { control.message = nil; launchers.message = nil } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .buttonStyle(.plain).accessibilityLabel(L10n.tr("关闭提示", "Dismiss"))
                }.padding(10)
            }
            if rows.isEmpty {
                Text(scanning ? L10n.tr("正在扫描服务…", "Scanning services…") : L10n.tr("未发现开发服务", "No services found"))
                    .foregroundStyle(.secondary).frame(height: 72)
            }
            ForEach(rows, id: \.0.id) { item, state in
                service(item, state: state)
            }
            let apps = pinned
            if !apps.isEmpty {
                Divider().padding(.vertical, 6)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(apps) { app in
                            Button { menu.perform(.app(app)) } label: {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: app.id)).resizable()
                                    .frame(width: 30, height: 30)
                            }
                            .buttonStyle(.plain).disabled(launchers.busy.contains(app.id))
                            .help(app.name).accessibilityLabel(app.name)
                        }
                    }.padding(.horizontal, 9)
                }.frame(height: 36)
            }
        }.padding(8)
    }

    private func service(_ item: DeveloperRuntime, state: DeveloperControl.State) -> some View {
        let action: DeveloperControl.Action = state.running ? .stop : .start
        let hint = [item.name, item.version, state.status, state.reason, item.root.path]
            .compactMap { $0 }.joined(separator: "\n")
        return HStack(spacing: 10) {
            Button { menu.showActions(for: item) } label: {
                HStack(spacing: 11) {
                    DeveloperServiceIcon(name: item.name)
                    Text(item.name).font(.system(size: 15, weight: .medium)).layoutPriority(1)
                    if let version = item.version {
                        Text(version.hasPrefix("RELEASE.") ? String(version.dropFirst(8).prefix(10)) : version)
                            .font(.system(size: 11).monospacedDigit()).foregroundStyle(ink.opacity(0.7))
                    }
                    Spacer(minLength: 0)
                    Image(systemName: state.reason != nil ? "info.circle" : "ellipsis")
                        .font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary)
                        .frame(width: 22)
                }
                .lineLimit(1).frame(height: 46).contentShape(Rectangle())
            }
            .buttonStyle(.plain).help(hint)
            .accessibilityLabel(item.name + " · " + state.status + " · " + L10n.tr("更多操作", "More actions"))
            Toggle(item.name, isOn: Binding(get: { state.running }, set: { requested in
                guard requested != state.running, !locked, state.allows(action) else { return }
                menu.perform(.service(item.id, action))
            }))
            .toggleStyle(ServiceSwitchStyle())
            .disabled(locked || !state.allows(action))
            .help(state.reason ?? (action.title + " " + item.name))
        }
        .padding(.horizontal, 11)
        .modifier(ToolFeedback(radius: 10, tint: ink))
    }

    private var footer: some View {
        HStack {
            Button { menu.perform(.show) } label: {
                Label(L10n.tr("显示主界面", "Show main window"), systemImage: "macwindow")
                    .padding(.horizontal, 7).frame(height: 32).contentShape(Rectangle())
            }.modifier(ToolFeedback(radius: 8, tint: ink))
            Spacer()
            Button(action: menu.showLaunchers) {
                Label(L10n.tr("启动应用", "Launch app"), systemImage: "square.grid.2x2")
                    .padding(.horizontal, 7).frame(height: 32).contentShape(Rectangle())
            }.modifier(ToolFeedback(radius: 8, tint: ink))
        }
        .font(.system(size: 13, weight: .medium)).buttonStyle(.plain)
        .padding(.horizontal, 12).frame(height: 48)
    }
}

// Preserve the running state visually while a scan or an external owner
// temporarily makes the control read-only. Changes are confirmed by the service.
private struct ServiceSwitchStyle: ToggleStyle {
    @Environment(\.isEnabled) private var enabled
    @Environment(\.colorScheme) private var scheme

    func makeBody(configuration: Configuration) -> some View {
        let off = scheme == .dark ? Color.white.opacity(0.2) : Color(red: 0.83, green: 0.88, blue: 0.94)
        Button { configuration.isOn.toggle() } label: {
            Capsule()
                .fill(configuration.isOn ? Color(red: 0.16, green: 0.41, blue: 0.95) : off)
                .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                    Circle().fill(.white).padding(2.5)
                }
                .frame(width: 40, height: 22)
                .opacity(enabled ? 1 : 0.65)
                .frame(width: 44, height: 38).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.switch)
        }
    }
}
