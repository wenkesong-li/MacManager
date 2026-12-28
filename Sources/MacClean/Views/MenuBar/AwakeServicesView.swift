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
            HStack(spacing: 9) {
                Text(L10n.tr("后台开发服务", "Background services")).font(.headline)
                if control.scanning || control.busy {
                    ProgressView().controlSize(.small)
                } else if !services.isEmpty {
                    Text(L10n.tr("\(services.count) 个运行中", "\(services.count) running"))
                        .monospacedDigit().font(.callout).foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                Button(action: control.refresh) {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(ToolIconStyle())
                .accessibilityLabel(L10n.tr("刷新服务状态", "Refresh service status"))
                .help(L10n.tr("刷新服务状态", "Refresh service status"))
                .disabled(control.scanning || control.busy || ManagedUpgradeCenter.shared.busy)
                Button { ManagerStatus.shared.open(.devControl) } label: {
                    Label(SidebarItem.devControl.title, systemImage: "arrow.up.right")
                }
                .buttonStyle(ToolActionStyle(.secondary, compact: true))
            }
            if services.isEmpty {
                Text(control.scanning || control.busy
                     ? L10n.tr("正在检查服务状态…", "Checking services…")
                     : L10n.tr("暂未检测到运行中的开发服务。", "No running developer services detected."))
                    .font(.callout).foregroundStyle(.secondary)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 166), spacing: 8)], spacing: 8) {
                    ForEach(services) { service in
                        HStack(spacing: 9) {
                            DeveloperServiceIcon(name: service.item.name)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(service.item.name).fontWeight(.medium).lineLimit(1)
                                HStack(spacing: 5) {
                                    Circle().fill(.green).frame(width: 6, height: 6)
                                    Text(service.managed ? L10n.tr("托管中", "Managed")
                                         : L10n.tr("外部运行中", "External"))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(9)
                        .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 10))
                        .accessibilityElement(children: .combine)
                        .help([service.item.name, service.item.version, service.item.root.path]
                            .compactMap { $0 }.joined(separator: "\n"))
                    }
                }
                Text(L10n.tr("Mac 睡眠时服务会暂停。退出 Mac Manager 会停止由它托管的服务。",
                             "Services pause when your Mac sleeps. Quitting Mac Manager stops the services it manages."))
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16).toolSurface()
        .onChange(of: selected, initial: true) { _, visible in
            if visible && !ManagedUpgradeCenter.shared.busy { control.refresh() }
        }
        .onChange(of: local.revision) {
            if selected && !control.busy && !ManagedUpgradeCenter.shared.busy { control.refresh() }
        }
    }
}
