import MacCleanKit
import SwiftUI

/// Both settings surfaces edit the same selection. The previous set is
/// remembered independently of the switch so "off" always means just M.
struct MenuReadoutControls: View {
    private typealias Indicator = MenuReadout.Indicator
    @AppStorage(MenuBarMetric.defaultsKey, store: SharedAppState.defaults)
    private var saved = MenuReadout.standard
    @AppStorage(MenuReadout.previousKey, store: SharedAppState.defaults)
    private var previous = MenuReadout.standard

    private var selection: Set<Indicator> { MenuReadout.selection(saved) }

    var body: some View {
        let active = selection
        let title = L10n.tr("菜单栏实时指标", "Menu bar metrics")
        let hint = active.isEmpty
            ? L10n.tr("仅显示 M，开启后恢复上次的指标组合。",
                      "Only M is shown. Turn on to restore your previous metrics.")
            : L10n.format("已显示 \(active.count) 项。关闭总开关后保留当前组合。",
                      "\(active.count) selected. Turning this off remembers your selection.")
        VStack(alignment: .leading, spacing: 10) {
            switchButton(title, isOn: Binding(get: { !selection.isEmpty }, set: toggleAll)) {
                HStack(spacing: 12) {
                    ManagerSymbol("chart.bar.fill")
                        .font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                        .frame(width: 30, height: 30)
                        .background(ManagerTheme.current.actionGradient, in: RoundedRectangle(cornerRadius: 9))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(title).font(.body.weight(.medium))
                        Text(hint).font(.callout).foregroundStyle(Color.managerMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            HStack(spacing: 7) {
                preset(L10n.tr("仅 M 图标", "M only"), values: [])
                preset(L10n.tr("内存与磁盘", "Memory & disk"), values: [.memory, .disk])
                preset(L10n.tr("CPU、内存与磁盘", "CPU, memory & disk"), values: [.cpu, .memory, .disk])
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 158), spacing: 8)], spacing: 8) {
                ForEach(Indicator.allCases) { indicator in
                    let enabled = active.contains(indicator)
                    switchButton(indicator.title, isOn: binding(for: indicator)) {
                        HStack(spacing: 7) {
                            ManagerSymbol(indicator.symbol).frame(width: 18)
                                .foregroundStyle(enabled ? Color.managerAccent : Color.managerMuted)
                            Text(indicator.title).font(.callout.weight(.medium)).lineLimit(2)
                        }
                    }
                    .controlSize(.small)
                    .padding(.horizontal, 9)
                    .frame(minHeight: 39)
                    .background(enabled ? Color.managerAccent.opacity(0.10) : Color.managerMuted.opacity(0.052),
                                in: RoundedRectangle(cornerRadius: 11))
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func preset(_ title: String, values: Set<Indicator>) -> some View {
        let chosen = selection == values
        return Button {
            if !chosen { save(values) }
        } label: {
            Text(title).lineLimit(2).minimumScaleFactor(0.86)
        }
        .buttonStyle(ToolActionStyle(chosen ? .primary : .secondary, compact: true))
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    private func switchButton(_ title: String, isOn: Binding<Bool>, @ViewBuilder label: () -> some View) -> some View {
        Button { isOn.wrappedValue.toggle() } label: {
            HStack(spacing: 8) {
                label().multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Toggle("", isOn: .constant(isOn.wrappedValue))
                    .labelsHidden().toggleStyle(.switch).tint(.managerAccent).allowsHitTesting(false)
            }
            .frame(minHeight: 36)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation {
            Toggle(title, isOn: isOn).toggleStyle(.switch)
        }
    }

    private func binding(for indicator: Indicator) -> Binding<Bool> {
        Binding(get: { selection.contains(indicator) }, set: { enabled in
            var next = selection
            if enabled { next.insert(indicator) }
            else { next.remove(indicator) }
            save(next)
        })
    }

    private func toggleAll(_ enabled: Bool) {
        let last = MenuReadout.selection(previous)
        save(enabled ? (last.isEmpty ? [.memory, .disk] : last) : [])
    }

    private func save(_ next: Set<Indicator>) {
        if !next.isEmpty { previous = MenuReadout.encode(next) }
        else if !selection.isEmpty { previous = saved }
        saved = MenuReadout.encode(next)
        DistributedNotificationCenter.default().postNotificationName(
            MenuReadout.changed, object: nil, userInfo: nil, deliverImmediately: true)
    }
}

private extension MenuReadout.Indicator {
    var symbol: String {
        switch self {
        case .cpu: "cpu"
        case .memory: "memorychip"
        case .disk: "internaldrive"
        case .gpu: "display"
        case .network: "arrow.up.arrow.down"
        case .battery: "battery.75percent"
        case .temperature: "battery.100percent"
        case .cpuTemperature: "thermometer.medium"
        case .fanSpeed: "fanblades"
        }
    }
}
