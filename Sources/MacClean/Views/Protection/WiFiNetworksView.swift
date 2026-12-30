import AppKit
import SwiftUI
import MacCleanKit

struct WiFiNetworksView: View {
    @State private var query = ""
    @State private var networks: [PreferredWiFiNetwork] = []
    @State private var selected: Set<PreferredWiFiNetwork.ID> = []
    @State private var isLoading = true
    @State private var isForgetting = false
    @State private var openingPasswords = false
    @State private var passwordLaunchFailed = false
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
            ToolHeadingLayout {
                ToolHeader(item: .wifiNetworks, subtitle: L10n.tr(
                    "忘记不再使用的网络需要管理员权限。",
                    "Administrator access is required to forget saved networks.",
                    "Для удаления сохранённых сетей нужны права администратора."
                ))
                Button {
                    Task { await reload() }
                } label: {
                    Label(L10n.tr("刷新", "Refresh", "Обновить"), managerSymbol: "arrow.clockwise")
                }
                .buttonStyle(ToolActionStyle(.secondary))
                .disabled(isLoading || isForgetting)
                .help(L10n.tr("重新读取已保存的网络", "Reload saved networks", "Заново прочитать сохранённые сети"))
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)

            passwordAccess
                .padding(.horizontal, 24)
                .padding(.bottom, 12)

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
                        CatalogNoMatches { query = "" }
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
                        if isForgetting { TaskSpinner() }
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
            Text(L10n.format(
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

    private var passwordGuide: String {
        if #available(macOS 15, *) {
            return L10n.tr("解锁系统「密码」App，选择「Wi-Fi」后点开网络。",
                           "Unlock Passwords, choose Wi-Fi, then select a network.",
                           "Разблокируйте «Пароли», выберите Wi-Fi и откройте сеть.")
        }
        return L10n.tr("在「钥匙串访问」中搜索网络名称，打开对应项目并勾选「显示密码」。",
                       "Search for the network in Keychain Access, open the item and select Show password.",
                       "Найдите сеть в «Связке ключей», откройте запись и нажмите «Показать пароль».")
    }

    private var passwordAccess: some View {
        ToolHeadingLayout(minimumTitleWidth: 205) {
            HStack(spacing: 10) {
                ManagerSymbol("key.fill")
                    .foregroundStyle(Color.managerAccent)
                    .accessibilityHidden(true)
                Text(passwordGuide)
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Button {
                Task { await openPasswords() }
            } label: {
                Label(L10n.tr("查看密码", "View passwords", "Открыть пароли"), managerSymbol: "arrow.up.forward")
            }
            .buttonStyle(ToolActionStyle(.primary, compact: true))
            .fixedSize()
            .disabled(openingPasswords || isForgetting)
            .help(passwordGuide)
            .alert(L10n.tr("无法打开系统应用", "Could not open the system app", "Не удалось открыть приложение"),
                   isPresented: $passwordLaunchFailed) {
                Button(L10n.tr("好", "OK"), role: .cancel) {}
            } message: { Text(passwordGuide) }
        }
        .padding(14)
        .toolSurface()
    }

    // Launch only Apple's system copy, without passing an SSID or requesting credentials.
    private func openPasswords() async {
        guard !openingPasswords else { return }
        openingPasswords = true
        defer { openingPasswords = false }
        let paths: [String]
        let identifier: String
        if #available(macOS 15, *) {
            paths = ["/System/Applications/Passwords.app"]
            identifier = "com.apple.Passwords"
        } else {
            paths = ["/System/Applications/Utilities/Keychain Access.app",
                     "/System/Library/CoreServices/Applications/Keychain Access.app"]
            identifier = "com.apple.keychainaccess"
        }
        for path in paths {
            let url = URL(fileURLWithPath: path, isDirectory: true)
            guard Bundle(url: url)?.bundleIdentifier == identifier else { continue }
            if (try? await NSWorkspace.shared.openApplication(at: url, configuration: .init())) != nil { return }
        }
        passwordLaunchFailed = true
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
                ManagerSymbol("wifi")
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
