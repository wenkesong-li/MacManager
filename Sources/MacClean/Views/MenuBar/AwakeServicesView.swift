import MacCleanKit
import SwiftUI

/// Read-only process snapshot shared with Environment Control.
struct AwakeServicesView: View {
    @Environment(\.moduleIsSelected) private var selected
    private let control = DeveloperControl.shared
    private let local = LocalDeveloperServices.shared

    private struct Service: Identifiable {
        let item: DeveloperRuntime
        let managed: Bool
        var id: String { item.id }
    }

    private var running: [Service] {
        guard selected else { return [] }
        return control.runtimes.compactMap { item -> Service? in
            let managed = local.isManaging(item)
            guard managed || control.services[item.id]?.running == true || (item.isService && item.running) else { return nil }
            return Service(item: item, managed: managed)
        }
    }

    var body: some View {
        let services = running
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                AwakeBadge(symbol: "server.rack", compact: false)
                Text(L10n.tr("后台开发服务", "Background services")).font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                if !services.isEmpty && (control.scanning || control.working) {
                    TaskSpinner(size: 15)
                        .accessibilityLabel(control.busy ? L10n.tr("处理中…", "Processing…") : L10n.tr("正在检查服务状态…", "Checking services…"))
                } else if !services.isEmpty {
                    Text("\(services.count)").font(.callout.bold().monospacedDigit())
                        .foregroundStyle(Color.managerAccent)
                        .padding(.horizontal, 7).frame(minHeight: 21)
                        .background(Color.managerAccent.opacity(0.10), in: Capsule())
                        .accessibilityLabel(L10n.format("\(services.count) 个运行中", "\(services.count) running"))
                }
                Spacer(minLength: 0)
                Button(action: control.refresh) {
                    ManagerSymbol("arrow.clockwise")
                }
                .buttonStyle(ToolIconStyle(compact: true))
                .accessibilityLabel(L10n.tr("刷新服务状态", "Refresh service status"))
                .help(L10n.tr("刷新服务状态", "Refresh service status"))
                .disabled(control.scanning || control.busy || ManagedUpgradeCenter.shared.busy)
                Button { ManagerStatus.shared.open(.devControl) } label: {
                    ViewThatFits(in: .horizontal) {
                        Label(SidebarItem.devControl.title, managerSymbol: "arrow.up.right").fixedSize()
                        ManagerSymbol("arrow.up.right")
                    }
                }
                .buttonStyle(ToolActionStyle(.secondary, compact: true))
                .accessibilityLabel(SidebarItem.devControl.title).help(SidebarItem.devControl.title)
            }
            if services.isEmpty && (control.scanning || control.working) {
                TaskActivity(control.busy ? L10n.tr("处理中…", "Processing…") : L10n.tr("正在检查服务状态…", "Checking services…"))
                    .padding(.leading, 38)
            } else if services.isEmpty {
                Text(L10n.tr("暂未检测到运行中的开发服务。", "No running developer services detected."))
                    .font(.callout).foregroundStyle(Color.managerMuted).padding(.leading, 38)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 240), spacing: 9)], spacing: 5) {
                    ForEach(services) { service in
                        HStack(spacing: 9) {
                            DeveloperServiceIcon(name: service.item.name)
                            Text(service.item.name).fontWeight(.medium).lineLimit(1)
                            if let version = service.item.version {
                                Text(version).font(.caption.monospacedDigit())
                                    .foregroundStyle(Color.managerMuted)
                                    .lineLimit(1).truncationMode(.middle).layoutPriority(-1)
                            }
                            Spacer(minLength: 0)
                            HStack(spacing: 5) {
                                Circle().fill(.green).frame(width: 6, height: 6)
                                Text(service.managed ? L10n.tr("托管中", "Managed") : L10n.tr("外部运行中", "External"))
                                    .font(.caption.weight(.medium))
                            }
                            .fixedSize().padding(.horizontal, 8).padding(.vertical, 4)
                            .background(Color.green.opacity(0.10), in: Capsule())
                        }
                        .padding(.horizontal, 9).padding(.vertical, 6)
                        .background(Color.managerMuted.opacity(0.058), in: RoundedRectangle(cornerRadius: 10))
                        .accessibilityElement(children: .combine)
                        .help([service.item.name, service.item.version, service.item.root.path]
                            .compactMap { $0 }.joined(separator: "\n"))
                    }
                }
                Label(L10n.tr("Mac 睡眠时服务会暂停。退出 Mac Manager 会停止由它托管的服务。",
                              "Services pause when your Mac sleeps. Quitting Mac Manager stops the services it manages."),
                      managerSymbol: "info.circle")
                    .font(.callout).foregroundStyle(Color.managerMuted).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading).toolSurface()
        .onChange(of: selected, initial: true) { _, visible in
            if visible && !ManagedUpgradeCenter.shared.busy { control.refresh() }
        }
        .onChange(of: local.revision) {
            if selected && !control.busy && !ManagedUpgradeCenter.shared.busy { control.refresh() }
        }
    }
}
