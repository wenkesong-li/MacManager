import SwiftUI
import MacCleanKit

struct WiFiNetworksView: View {
    @State private var query = ""
    @State private var networks: [PreferredWiFiNetwork] = []
    @State private var selected: Set<PreferredWiFiNetwork.ID> = []
    @State private var isLoading = true
    @State private var isForgetting = false
    @State private var errorMessage: String?
    @State private var pendingForget: [PreferredWiFiNetwork]?
    private let client = PreferredWiFiClient.live()

    private var filtered: [PreferredWiFiNetwork] {
        guard !query.isEmpty else { return networks }
        return networks.filter {
            $0.ssid.localizedCaseInsensitiveContains(query) || $0.device.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 16) {
                ToolHeader(item: .wifiNetworks, subtitle: L10n.tr(
                    "忘记不再使用的网络需要管理员权限。",
                    "Administrator access is required to forget saved networks.",
                    "Для удаления сохранённых сетей нужны права администратора."
                ))
                Spacer()
                Button {
                    Task { await reload() }
                } label: {
                    Label(L10n.tr("刷新", "Refresh", "Обновить"), systemImage: "arrow.clockwise")
                }
                .buttonStyle(ToolActionStyle(.secondary))
                .disabled(isLoading || isForgetting)
                .help(L10n.tr("重新读取已保存的网络", "Reload saved networks", "Заново прочитать сохранённые сети"))
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)

            VStack(spacing: 0) {
                if isLoading {
                    ProtectionMessage(symbol: "wifi", text: L10n.tr("正在读取已保存的网络…", "Reading saved networks…", "Чтение сохранённых сетей…"), loading: true)
                } else if let errorMessage, networks.isEmpty {
                    ProtectionMessage(symbol: "wifi.exclamationmark", text: errorMessage)
                } else if networks.isEmpty {
                    ProtectionMessage(symbol: "wifi.slash", text: L10n.tr("没有已保存的 Wi-Fi 网络", "No saved Wi-Fi networks", "Нет сохранённых сетей Wi-Fi"))
                } else {
                    let visibleNetworks = filtered
                    ProtectionSearch(
                        query: $query,
                        placeholder: L10n.tr("搜索网络或设备", "Search networks or devices", "Поиск сетей и устройств"),
                        visible: visibleNetworks.count, total: networks.count
                    )
                    if visibleNetworks.isEmpty {
                        ProtectionMessage.noMatches
                    } else {
                        List(visibleNetworks) { net in
                            networkRow(net)
                        }
                        .listStyle(.inset)
                        .scrollContentBackground(.hidden)
                        .disabled(isForgetting)
                    }
                    Divider()
                    HStack(spacing: 12) {
                        Text(CleanupStrings.selectionSummary(selected: selected.count, total: networks.count))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 0)
                        if isForgetting { ProgressView().controlSize(.small) }
                        if !selected.isSubset(of: visibleNetworks.map(\.id)) {
                            Button(L10n.tr("显示全部所选网络", "Reveal selected networks", "Показать выбранные сети")) {
                                query = ""
                            }
                            .buttonStyle(ToolActionStyle(.secondary))
                        } else {
                            Button(L10n.tr("忘记所选", "Forget Selected", "Забыть выбранные")) {
                                pendingForget = selectedNetworks
                            }
                            .buttonStyle(ToolActionStyle(.destructive))
                            .disabled(selected.isEmpty || isLoading || isForgetting)
                        }
                    }
                    .padding(14)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 17))
            .toolSurface()
            .padding(.horizontal, 24)
            .padding(.bottom, 20)
        }
        .task { await reload() }
        .respondsToModuleShortcuts(onScan: { Task { await reload() } }, canScan: !isLoading && !isForgetting)
        .alert(
            L10n.tr("忘记所选网络？", "Forget selected networks?", "Забыть выбранные сети?"),
            isPresented: Binding(
                get: { pendingForget != nil },
                set: { if !$0 { pendingForget = nil } }
            ),
            presenting: pendingForget
        ) { nets in
            Button(L10n.tr("取消", "Cancel", "Отмена"), role: .cancel) { pendingForget = nil }
            Button(L10n.tr("忘记", "Forget", "Забыть"), role: .destructive) {
                let captured = nets
                pendingForget = nil
                Task { await forget(captured) }
            }
        } message: { nets in
            Text(L10n.tr(
                "将从这台 Mac 移除 \(nets.count) 个已保存的 Wi-Fi 网络。macOS 会要求管理员权限。正在使用的网络被移除后可能断开连接。",
                "\(nets.count) saved Wi-Fi \(nets.count == 1 ? "network" : "networks") will be removed from this Mac. macOS will ask for administrator access. Forgetting the network you are on may disconnect you.",
                "С этого Mac будет удалено \(nets.count) \(L10n.russianPlural(nets.count, one: "сохранённая сеть Wi-Fi", few: "сохранённые сети Wi-Fi", many: "сохранённых сетей Wi-Fi")). macOS запросит права администратора. Если забыть текущую сеть, соединение может оборваться."
            ) + "\n\n" + nets.prefix(8).map(\.ssid).joined(separator: " · ") + (nets.count > 8 ? " …" : ""))
        }
        .alert(L10n.tr("已保存的 Wi-Fi", "Saved Wi-Fi", "Сохранённые сети Wi-Fi"),
               isPresented: Binding(get: { errorMessage != nil && !networks.isEmpty },
                                    set: { if !$0 { errorMessage = nil } })) {
            Button(L10n.tr("好", "OK"), role: .cancel) { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func networkRow(_ net: PreferredWiFiNetwork) -> some View {
        let checked = selected.contains(net.id)
        return Toggle(isOn: Binding(
            get: { selected.contains(net.id) },
            set: { on in
                if on { selected.insert(net.id) }
                else { selected.remove(net.id) }
            }
        )) {
            HStack(spacing: 12) {
                Image(systemName: "wifi")
                    .foregroundStyle(checked ? Color.red : Color.accentColor)
                    .frame(width: 32, height: 32)
                    .background((checked ? Color.red : Color.accentColor).opacity(0.12), in: Circle())
                Text(net.ssid)
                    .font(.headline)
                    .lineLimit(2)
                    .help(net.ssid)
                Spacer()
                Text(net.device)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)
        }
        .toggleStyle(ToolRowToggleStyle())
    }

    private var selectedNetworks: [PreferredWiFiNetwork] {
        networks.filter { selected.contains($0.id) }
    }

    private func reload() async {
        isLoading = true
        errorMessage = nil
        let result = await client.listNetworks()
        switch result {
        case .success(let list):
            networks = list
            selected = selected.intersection(Set(list.map(\.id)))
        case .failure(let error):
            networks = []
            selected = []
            errorMessage = error.localizedMessage
        }
        isLoading = false
    }

    private func forget(_ nets: [PreferredWiFiNetwork]) async {
        guard !isForgetting else { return }
        isForgetting = true
        let result = await client.forget(nets)
        switch result {
        case .success:
            selected.subtract(nets.map(\.id))
            await reload()
        case .failure(let error):
            if error != .adminCancelled {
                errorMessage = error.localizedMessage
            }
            await reload()
        }
        isForgetting = false
    }
}
