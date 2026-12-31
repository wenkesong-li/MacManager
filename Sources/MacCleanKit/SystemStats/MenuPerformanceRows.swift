import SwiftUI

/// Keep only the displayed rows in the status item. Process samples may
/// contain hundreds of entries and should not survive a closed dashboard.
struct MenuLeaders {
    let cpu: MonitorReadings.Row?
    let power: MonitorReadings.Row?
    let sampling: Bool

    init(_ sample: MonitorReadings) {
        cpu = sample.topCPU
        power = sample.powerRanking.first
        sampling = sample.sampling
    }
}

struct MenuPerformanceRows: View {
    let stats: SystemStatsCollector.SystemStats?
    let leaders: MenuLeaders?
    let pinned: Bool
    @Binding var compact: Bool
    let togglePin: () -> Void
    let open: ((String?) -> Void)?

    var body: some View {
        VStack(spacing: 5) {
            HStack(spacing: 7) {
                fan
                ThermalBadge(state: stats?.thermals.thermalState)
                Spacer(minLength: 0)
                if pinned {
                    control(compact ? "chevron.down" : "chevron.up",
                            compact ? L10n.tr("展开", "Expand") : L10n.tr("收起", "Collapse")) {
                        compact.toggle()
                    }
                }
                control(pinned ? "pin.slash" : "pin", PerformancePanel.shared.actionTitle, action: togglePin)
            }
            .frame(height: 28)
            if let open {
                Divider().padding(.horizontal, 6)
                let sampling = leaders?.sampling != false
                let cpu = leaders?.cpu
                let watts = leaders?.power?.appPowerWatts
                let busy = L10n.tr("正在采样…", "Sampling…")
                let percent = cpu?.cpuPercent.map {
                    ($0 / 100).formatted(.percent.precision(.fractionLength(0)).locale(AppLanguage.displayLocale))
                }
                row(icon: "cpu", label: L10n.tr("按 CPU 占用查看进程", "View processes by CPU usage"),
                    name: cpu?.name ?? L10n.tr("进程监控", "Process monitor"),
                    value: sampling ? busy : ("CPU " + (percent ?? "—")), alert: cpu?.sustainedLoad == true) {
                    open("process-monitor")
                }
                row(icon: "bolt", label: L10n.tr("按功耗查看应用", "View apps by power use"),
                    name: leaders?.power?.name ?? L10n.tr("应用能耗排行", "App energy ranking"),
                    value: sampling ? busy : (watts == nil ? L10n.tr("未提供功耗数据", "Power data unavailable")
                                                        : "CPU " + MonitorReadings.watts(watts)),
                    hint: MonitorReadings.powerHint) {
                    open("power-monitor")
                }
            }
        }
        .padding(.horizontal, 5)
        .padding(.vertical, open == nil ? 0 : 5)
        .background(MenuInk.accent.opacity(0.065), in: RoundedRectangle(cornerRadius: 14))
        .foregroundStyle(MenuInk.title)
    }

    private var fan: some View {
        let label = L10n.tr("风扇转速", "Fan speed")
        let details = stats?.fanDetails ?? L10n.tr("传感器不可用", "Sensor unavailable")
        return HStack(spacing: 6) {
            ManagerSymbol("fanblades").foregroundStyle(MenuInk.accent).frame(width: 17)
            Text(stats?.fanSpeedText ?? label + " —")
                .fontWeight(.semibold).lineLimit(1).minimumScaleFactor(0.78)
        }
        .padding(.leading, 6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label).accessibilityValue(details)
        .help(label + " · " + details)
    }

    private func control(_ icon: String, _ name: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ManagerSymbol(icon).frame(width: 29, height: 26)
        }
        .buttonStyle(MenuActionStyle())
        .accessibilityLabel(name).help(name)
    }

    private func row(icon: String, label: String, name: String, value: String,
                     alert: Bool = false, hint: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                ManagerSymbol(icon).frame(width: 17)
                Text(verbatim: name).foregroundStyle(MenuInk.title).truncationMode(.middle)
                Spacer(minLength: 0)
                Text(verbatim: value).foregroundStyle(alert ? Color.orange : MenuInk.accent)
                    .minimumScaleFactor(0.82).layoutPriority(1)
                ManagerSymbol("chevron.forward").font(.system(size: 10)).foregroundStyle(ManagerTheme.current.muted)
            }
            .lineLimit(1).font(.system(size: 12, weight: .semibold)).monospacedDigit()
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, minHeight: 24)
            .contentShape(Rectangle())
        }
        .buttonStyle(MenuActionStyle(quiet: true))
        .accessibilityLabel(label).accessibilityValue(name + " · " + value)
        .help([label, name + " · " + value, hint].compactMap { $0 }.joined(separator: "\n"))
    }
}
