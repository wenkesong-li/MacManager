import AppKit
import MacCleanKit
import SwiftUI

struct DeveloperPopover: View {
    @ObservedObject private var language = InterfaceLanguage.shared
    static let width: CGFloat = 356
    let maxHeight: CGFloat
    @State private var headerHeight: CGFloat = 68
    @State private var footerHeight: CGFloat = 48
    @State private var servicesHeight: CGFloat = 88
    private let control = DeveloperControl.shared
    private let menu = DeveloperStatusItem.shared
    private let launchers = DeveloperLaunchers.shared
    @Environment(\.colorScheme) private var scheme

    private var scanning: Bool { control.scanning || launchers.scanning }
    private var locked: Bool { control.scanning || control.busy || ManagedUpgradeCenter.shared.busy }
    private var ink: Color { .primary }
    private var pinned: [DeveloperLaunchers.App] {
        let paths = UserDefaults.standard.stringArray(forKey: "developerPinnedApps") ?? []
        return paths.compactMap { id in launchers.apps.first { $0.id == id && $0.available } }
    }

    var body: some View {
        let locale = language.resolved
        panelContent
            .environment(\.locale, Locale(identifier: locale.localeIdentifier))
            .environment(\.layoutDirection, locale.isRightToLeft ? .rightToLeft : .leftToRight)
    }

    @ViewBuilder private var panelContent: some View {
        let rows = control.runtimes.map { ($0, control.control(for: $0)) }
        let available = max(50, maxHeight - headerHeight - footerHeight - 2)
        VStack(spacing: 0) {
            header(running: rows.filter { $0.1.running }.count)
                .onGeometryChange(for: CGFloat.self) { ceil($0.size.height) } action: { headerHeight = $0 }
            Divider()
            ScrollView {
                services(rows)
                    .onGeometryChange(for: CGFloat.self) { ceil($0.size.height) } action: { servicesHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: min(available, servicesHeight))
            Divider()
            footer
                .onGeometryChange(for: CGFloat.self) { ceil($0.size.height) } action: { footerHeight = $0 }
        }
        .foregroundStyle(ink)
        .frame(width: Self.width)
        .fixedSize(horizontal: false, vertical: true)
        .onChange(of: LocalDeveloperServices.shared.revision) {
            if !control.busy { control.refresh() }
        }
    }

    private func header(running: Int) -> some View {
        HStack(spacing: 7) {
            ToolGlyph(item: .devControl, size: 37).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.tr("环境控制", "Services")).font(.system(size: 16, weight: .semibold, design: .rounded))
                    .accessibilityAddTraits(.isHeader)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 4) {
                    Circle().fill(running > 0 ? DeveloperPalette.aqua : Color.secondary).frame(width: 6, height: 6)
                    Text(L10n.tr("运行中", "Running") + " · " + String(running))
                        .font(.system(size: 11).monospacedDigit()).foregroundStyle(Color.managerMuted)
                }
            }
            Spacer(minLength: 0)
            Button(action: control.refresh) {
                if scanning || control.working { TaskSpinner().frame(width: 29, height: 29) }
                else { ManagerSymbol("arrow.clockwise").frame(width: 29, height: 29).contentShape(Rectangle()) }
            }
            .accessibilityLabel(L10n.tr("刷新应用和服务", "Refresh apps and services"))
            .help(L10n.tr("刷新应用和服务", "Refresh apps and services"))
            .modifier(ToolFeedback(radius: 8, tint: ink))
            .disabled(locked || launchers.scanning)
            Button { menu.showOptions() } label: {
                ManagerSymbol("power").font(.system(size: 17, weight: .medium))
                    .frame(width: 29, height: 29).contentShape(Rectangle())
            }
            .modifier(ToolFeedback(radius: 8, tint: ink))
            .accessibilityLabel(L10n.tr("服务控制与退出", "Service controls and quit"))
            .help(L10n.tr("服务控制与退出", "Service controls and quit"))
        }
        .font(.system(size: 15, weight: .medium)).buttonStyle(.plain)
        .padding(.leading, 19).padding(.trailing, 13).padding(.vertical, 8).frame(minHeight: 68)
    }

    private func services(_ rows: [(DeveloperRuntime, DeveloperControl.State)]) -> some View {
        VStack(spacing: 5) {
            if control.working {
                TaskActivity(L10n.tr("处理中…", "Processing…"), detail: control.message)
                    .padding(10)
            } else if let message = launchers.message ?? control.message, !message.isEmpty {
                HStack {
                    Text(message).font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                    Spacer(minLength: 0)
                    Button { control.message = nil; launchers.message = nil } label: {
                        ManagerSymbol("xmark.circle.fill")
                    }
                    .buttonStyle(ToolIconStyle(compact: true)).accessibilityLabel(L10n.tr("关闭提示", "Dismiss"))
                    .help(L10n.tr("关闭提示", "Dismiss"))
                }.padding(10)
            }
            if rows.isEmpty && !control.busy {
                if control.scanning {
                    TaskActivity(L10n.tr("正在扫描服务…", "Scanning services…"))
                        .padding(.horizontal, 10).frame(minHeight: 72)
                } else {
                    Text(L10n.tr("未发现开发服务", "No services found"))
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).frame(minHeight: 72)
                }
            }
            ForEach(rows, id: \.0.id) { item, state in
                service(item, state: state)
            }
            let apps = pinned
            if !apps.isEmpty {
                Divider().padding(.vertical, 6)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 36, maximum: 42), spacing: 5)], spacing: 5) {
                    ForEach(apps) { app in
                        Button { menu.perform(.app(app)) } label: {
                            ZStack {
                                if launchers.busy.contains(app.id) {
                                    TaskSpinner()
                                } else {
                                    Image(nsImage: NSWorkspace.shared.icon(forFile: app.id)).resizable()
                                }
                            }
                            .frame(width: 30, height: 30).padding(3).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .modifier(ToolFeedback(radius: 8, tint: .managerAccent))
                        .disabled(launchers.busy.contains(app.id))
                        .help(app.name).accessibilityLabel(app.name)
                    }
                }.padding(.horizontal, 9)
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
                    DeveloperServiceIcon(name: item.name, size: 25)
                        .frame(width: 34, height: 34)
                        .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 10))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: item.name).font(.system(size: 14, weight: .semibold))
                        Text([item.version.map { $0.hasPrefix("RELEASE.") ? String($0.dropFirst(8).prefix(10)) : $0 }, state.status]
                            .compactMap { $0 }.joined(separator: "  ·  "))
                            .font(.caption.monospacedDigit()).allowsTightening(true)
                            .foregroundStyle(state.running ? DeveloperPalette.aqua : Color.managerMuted)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    ManagerSymbol(state.reason != nil ? "info.circle" : "ellipsis")
                        .font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary)
                        .frame(width: 22)
                }
                .padding(.vertical, 6).frame(minHeight: 52).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .modifier(ToolFeedback(radius: 9, tint: .managerAccent))
            .help(hint)
            .accessibilityLabel(item.name + " · " + state.status + " · " + L10n.tr("更多操作", "More actions"))
            Toggle(item.name, isOn: Binding(get: { state.running }, set: { requested in
                guard requested != state.running, !locked, state.allows(action) else { return }
                menu.perform(.service(item.id, action))
            }))
            .toggleStyle(ServiceSwitchStyle())
            .accessibilityHint(state.reason ?? (action.title + " " + item.name))
            .disabled(locked || !state.allows(action))
            .help(state.reason ?? (action.title + " " + item.name))
        }
        .padding(.horizontal, 11)
        .taskStage(state.running)
        .background(Color.managerPanel.opacity(state.running ? 0.85 : 0.53), in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(state.running ? DeveloperPalette.aqua.opacity(0.32) : Color.primary.opacity(0.08))
                .allowsHitTesting(false)
        }
    }

    private var footer: some View {
        HStack {
            Button { menu.perform(.show) } label: {
                Label(L10n.tr("环境与部署", "Environments"), managerSymbol: "macwindow")
                    .padding(.horizontal, 7).frame(minHeight: 32).contentShape(Rectangle())
            }.modifier(ToolFeedback(radius: 8, tint: ink))
            Spacer()
            Button(action: menu.showLaunchers) {
                Label(L10n.tr("启动应用", "Launch app"), managerSymbol: "square.grid.2x2")
                    .padding(.horizontal, 7).frame(minHeight: 32).contentShape(Rectangle())
            }.modifier(ToolFeedback(radius: 8, tint: ink))
        }
        .font(.system(size: 13, weight: .medium)).buttonStyle(.plain)
        .fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
        .padding(.horizontal, 12).padding(.vertical, 8).frame(minHeight: 48)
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
                .fill(configuration.isOn ? Color.managerFill : off)
                .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                    Circle().fill(.white).padding(2.5)
                }
                .frame(width: 40, height: 22)
                .opacity(enabled ? 1 : 0.65)
                .frame(width: 44, height: 38).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .modifier(ToolFeedback(radius: 10, tint: .managerAccent))
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.switch)
        }
    }
}
