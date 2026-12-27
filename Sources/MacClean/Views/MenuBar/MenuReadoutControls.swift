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
            ? L10n.tr("仅显示 M。可单独开启下方指标，或打开总开关恢复组合。",
                      "Only M is shown. Choose metrics below or turn on the switch to restore your selection.")
            : L10n.tr("已显示 \(active.count) 项。关闭总开关后保留当前组合。",
                      "\(active.count) selected. Turning this off remembers your selection.")
        VStack(alignment: .leading, spacing: 10) {
            switchButton(title, isOn: Binding(get: { !selection.isEmpty }, set: toggleAll)) {
                HStack(spacing: 12) {
                    Image(systemName: "chart.bar.fill")
                        .font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                        .frame(width: 30, height: 30)
                        .background(.teal.gradient, in: RoundedRectangle(cornerRadius: 9))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(title).font(.body.weight(.medium))
                        Text(hint).font(.callout).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 178), spacing: 9)], spacing: 9) {
                ForEach(Indicator.allCases) { indicator in
                    let enabled = active.contains(indicator)
                    switchButton(indicator.title, isOn: binding(for: indicator)) {
                        HStack(spacing: 7) {
                            Image(systemName: indicator.symbol).frame(width: 18)
                                .foregroundStyle(enabled ? Color.indigo : .secondary)
                            Text(indicator.title).font(.callout.weight(.medium)).lineLimit(2)
                        }
                    }
                    .controlSize(.small)
                    .padding(.horizontal, 10)
                    .frame(minHeight: 39)
                    .background(enabled ? Color.indigo.opacity(0.11) : Color.primary.opacity(0.045),
                                in: RoundedRectangle(cornerRadius: 10))
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func switchButton(_ title: String, isOn: Binding<Bool>, @ViewBuilder label: () -> some View) -> some View {
        Button { isOn.wrappedValue.toggle() } label: {
            HStack(spacing: 8) {
                label().multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Toggle("", isOn: .constant(isOn.wrappedValue))
                    .labelsHidden().toggleStyle(.switch).tint(.indigo).allowsHitTesting(false)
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
        case .battery: "battery.75"
        case .temperature: "thermometer.medium"
        }
    }
}
