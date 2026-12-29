import SwiftUI
import MacCleanKit

struct ServiceSettingsSheet: View {
    let service: DeveloperRuntime
    @Environment(\.dismiss) private var dismiss
    private let local = LocalDeveloperServices.shared
    private let control = DeveloperControl.shared
    @State private var passwordMode = false
    @State private var ports: LocalServicePorts?
    @State private var port = ""
    @State private var console = ""
    @State private var username = ""
    @State private var current = ""
    @State private var newPassword = ""
    @State private var repeated = ""
    @State private var requiresCurrent = true
    @State private var loading = true
    @State private var failure: String?
    @State private var saving = false
    @State private var reviewing = false
    @State private var ready = false
    @State private var generation = 0

    private var item: DeveloperRuntime {
        control.runtimes.first(where: { $0.id == service.id }) ?? service
    }
    private var status: LocalDeveloperServices.Status { local.status(for: item) }
    private var filePassword: Bool { LocalCredentialManager.supports(item) }
    private var needsStop: Bool { !passwordMode || filePassword }
    private var blocked: Bool { loading || saving || control.busy || control.scanning }
    private var changed: Bool {
        if passwordMode {
            let limit = filePassword ? 256 : item.name == "Nacos" ? 72 : 46
            guard newPassword.utf8.count <= limit else { return false }
            return (!requiresCurrent || !current.isEmpty) && (filePassword || !username.isEmpty)
                && newPassword.utf8.count >= 8 && newPassword.utf8.elementsEqual(repeated.utf8)
                && !newPassword.utf8.elementsEqual(current.utf8)
        }
        guard let ports, let value = Int(port), (1024...65535).contains(value) else { return false }
        if ports.console != nil {
            guard let number = Int(console), (1024...65535).contains(number), number != value else { return false }
            if item.name == "Nacos" && (value > 64534 || number == value + 1000 || number == value + 1001) { return false }
            return number != ports.console || value != ports.port
        }
        return value != ports.port
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 17) {
            HStack(spacing: 13) {
                DeveloperServiceIcon(name: item.name, size: 37)
                    .frame(width: 54, height: 54).background(Color.managerPanel, in: RoundedRectangle(cornerRadius: 15))
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.name + "  " + (item.version ?? "")).font(.title3.weight(.semibold)).lineLimit(1)
                    Text(item.root.path).font(.caption).foregroundStyle(Color.managerMuted)
                        .lineLimit(1).truncationMode(.middle).help(item.root.path)
                }
                Spacer()
                Text(control.control(for: item).status).font(.callout.weight(.semibold))
                    .foregroundStyle(status.managed ? DeveloperPalette.aqua : Color.managerMuted)
            }
            if reviewing {
                review
            } else {
                HStack(spacing: 9) {
                    tab(false, L10n.tr("服务端口", "Ports"), "network")
                    tab(true, L10n.tr("访问密码", "Password"), "key")
                    Spacer()
                    if loading { ProgressView().controlSize(.small) }
                    else {
                        Button { generation += 1 } label: { Image(systemName: "arrow.clockwise") }
                            .buttonStyle(ToolIconStyle()).help(L10n.tr("重新读取", "Reload"))
                            .accessibilityLabel(L10n.tr("重新读取", "Reload"))
                    }
                }.disabled(blocked)
                if passwordMode {
                    if ready { passwordFields }
                } else if let ports {
                    portFields(ports)
                }
                if !loading { guidance }
            }
            if let failure {
                Label(failure, systemImage: "exclamationmark.triangle")
                    .font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 10) {
                if saving { ProgressView().controlSize(.small) }
                Spacer()
                Button(reviewing ? L10n.tr("返回修改", "Back") : L10n.tr("关闭", "Close")) {
                    if reviewing { reviewing = false } else { dismiss() }
                }.buttonStyle(ToolActionStyle(.secondary)).keyboardShortcut(.cancelAction).disabled(saving)
                if needsStop && status.managed && !reviewing {
                    Button(L10n.tr("停止服务…", "Stop service…")) { control.request(.stop, for: item) }
                        .buttonStyle(ToolActionStyle(.secondary)).disabled(blocked || !status.canStop)
                } else if !needsStop && status.canStart && !reviewing {
                    Button(L10n.tr("启动服务…", "Start service…")) { control.request(.start, for: item) }
                        .buttonStyle(ToolActionStyle(.primary)).disabled(blocked)
                } else {
                    Button(reviewing ? L10n.tr("确认应用", "Apply changes") : L10n.tr("检查修改", "Review changes")) {
                        failure = nil
                        if reviewing { save() } else { reviewing = true }
                    }.buttonStyle(ToolActionStyle(.primary))
                        .disabled(blocked || !changed || !ready || (needsStop ? status.running : !status.managed))
                }
            }
        }
        .padding(22).frame(width: 512)
        .background(Color.managerCanvas)
        .tint(Color.managerAccent)
        .interactiveDismissDisabled(saving)
        .onAppear { username = service.name == "MySQL" ? "root" : "nacos" }
        .onDisappear { clearPasswords() }
        .onChange(of: control.scanning) { was, now in
            if was && !now && !saving && !reviewing { generation += 1 }
        }
        .task(id: generation) { await reload() }
    }

    private func tab(_ password: Bool, _ title: String, _ symbol: String) -> some View {
        Button {
            guard passwordMode != password else { return }
            clearPasswords()
            ready = false
            failure = nil
            passwordMode = password
            generation += 1
        } label: {
            Label(title, systemImage: symbol)
        }.buttonStyle(ToolActionStyle(passwordMode == password ? .primary : .secondary, compact: true))
    }

    private func portFields(_ original: LocalServicePorts) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            field(original.console == nil ? L10n.tr("服务端口", "Service port") : "API", text: $port, number: true)
            if original.console != nil {
                field(L10n.tr("控制台", "Console"), text: $console, number: true)
            }
            if item.name == "Nacos", let value = Int(port), (1024...64534).contains(value) {
                Text(L10n.tr("同时预留 gRPC 端口 ", "Reserved gRPC ports ") + String(value + 1000) + " / " + String(value + 1001))
                    .font(.caption).foregroundStyle(Color.managerMuted)
            }
            if !changed && (port != String(original.port) || console != (original.console.map(String.init) ?? "")) {
                Text(L10n.tr("端口需在 1024–65535 之间，不能与其他端口重叠。", "Ports must be distinct and within 1024–65535."))
                    .font(.caption).foregroundStyle(.orange)
            }
        }
        .padding(15).toolSurface()
    }

    private var passwordFields: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !filePassword { field(L10n.tr("账号", "Account"), text: $username) }
            if requiresCurrent { field(L10n.tr("当前密码", "Current"), text: $current, secure: true) }
            field(L10n.tr("新密码", "New password"), text: $newPassword, secure: true)
            field(L10n.tr("再次输入", "Repeat"), text: $repeated, secure: true)
            if !repeated.isEmpty && !newPassword.utf8.elementsEqual(repeated.utf8) {
                Text(L10n.tr("两次输入的密码不同。", "The passwords do not match.")).font(.caption).foregroundStyle(.orange)
            } else if !newPassword.isEmpty && newPassword.utf8.elementsEqual(current.utf8) {
                Text(L10n.tr("请使用与当前密码不同的新密码。", "Use a different password.")).font(.caption).foregroundStyle(.orange)
            } else {
                Text(filePassword ? L10n.tr("8–256 字节，不含空格、引号、反斜杠、#、$ 和反引号。",
                                             "8–256 bytes. Avoid spaces, quotes, backslashes, #, $ and backticks.")
                     : item.name == "Nacos" ? L10n.tr("仅限当前管理员本人，新密码为 8–72 字节。", "Current administrator only. Use 8–72 bytes.")
                     : L10n.tr("通过本机 mysqladmin 修改当前账号。新密码为 8–46 字节。", "Uses local mysqladmin for this account. Use 8–46 bytes."))
                    .font(.caption).foregroundStyle(Color.managerMuted).fixedSize(horizontal: false, vertical: true)
            }
        }.padding(15).toolSurface()
    }

    private func field(_ label: String, text: Binding<String>, secure: Bool = false, number: Bool = false) -> some View {
        HStack {
            Text(label).frame(width: 96, alignment: .leading)
            Group {
                if secure { SecureField("", text: text) }
                else if number && status.running {
                    Text(verbatim: text.wrappedValue).monospacedDigit().textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else if number {
                    TextField("", text: Binding(get: { text.wrappedValue }, set: { input in
                        if input.count <= 5 && input.utf8.allSatisfy({ (48...57).contains($0) }) { text.wrappedValue = input }
                    })).monospacedDigit()
                } else { TextField("", text: text) }
            }.textFieldStyle(.plain).accessibilityLabel(label).padding(.horizontal, 10).frame(height: 32)
                .background(Color.managerCanvas.opacity(0.78), in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(.primary.opacity(0.09)))
                .disabled(!ready || blocked || (needsStop && status.running && !number))
        }
    }

    private var guidance: some View {
        Group {
            if status.running && !status.managed {
                Text(L10n.tr("服务由其他工具启动，请先在原工具中停止。", "Stop the service in the application that started it."))
            } else if needsStop {
                Text(status.running
                    ? L10n.tr("请先停止服务再编辑。停止会中断现有连接，保存后需手动启动。", "Stop the service before editing. Connections will drop. Start it manually after saving.")
                    : L10n.tr("保存后下次启动生效，使用此服务的客户端需要同步修改。", "Effective on the next start. Update clients that connect to this service."))
            } else if !status.managed {
                Text(L10n.tr("请先由 Mac Manager 启动该服务，再用当前账号验证。", "Start this service in Mac Manager to verify your current account."))
            } else if let address = local.consoleURL(for: item) {
                Button(L10n.tr("打开本机控制台", "Open local console")) { NSWorkspace.shared.open(address) }.buttonStyle(.link)
            } else if item.name == "MySQL" {
                Link(L10n.tr("MySQL 密码策略说明", "MySQL password policy"), destination: LocalCredentialManager.mysqlGuide)
            }
        }.font(.callout).foregroundStyle(Color.managerMuted).fixedSize(horizontal: false, vertical: true)
    }

    private var review: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(passwordMode ? L10n.tr("确认更新访问密码", "Confirm password change")
                              : L10n.tr("确认更改端口", "Confirm port changes")).font(.headline)
            if passwordMode {
                Text(filePassword ? (item.name == "Redis" ? "Redis · default" : "MinIO · root") : item.name + " · " + username)
            } else if let ports {
                Text("TCP   " + String(ports.port) + "  →  " + port).monospacedDigit()
                if let before = ports.console {
                    Text(L10n.tr("控制台   ", "Console   ") + String(before) + "  →  " + console).monospacedDigit()
                }
            }
            Divider()
            Text(needsStop
                 ? L10n.tr("将更新本机配置，清除记住的启动确认。服务保持停止。", "The local configuration will change. Saved start confirmation will be reset. The service will stay stopped.")
                 : L10n.tr("立即修改当前账号的密码，请同步更新客户端的连接信息。", "This changes your account immediately. Update your clients to reconnect."))
                .foregroundStyle(Color.managerMuted)
            if needsStop && status.loginEnabled {
                Text(L10n.tr("此服务的登录自启授权会失效，保存后请重新开启。", "Enable login startup again to approve the new configuration.")).foregroundStyle(.orange)
            }
        }.fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            .padding(16).toolSurface()
    }

    private func clearPasswords() { current = ""; newPassword = ""; repeated = "" }

    private func reload() async {
        guard !saving else { return }
        loading = true
        failure = nil
        ready = false
        ports = nil
        defer { if !Task.isCancelled { loading = false } }
        do {
            if !passwordMode {
                let original = try await local.loadPorts(for: item)
                guard !Task.isCancelled else { return }
                ports = original
                port = String(original.port)
                console = original.console.map(String.init) ?? ""
            } else if filePassword {
                requiresCurrent = try await LocalCredentialManager.inspect(item)
            } else {
                guard status.managed else { return }
                requiresCurrent = true
                if item.name == "Nacos" { try await NacosAccount.check(item) }
            }
            if !Task.isCancelled { ready = true }
        } catch { if !Task.isCancelled { failure = error.localizedDescription } }
    }

    private func save() {
        let target = item
        saving = true
        Task {
            defer { saving = false }
            do {
                _ = try await control.changeSettings(for: target) {
                    if !passwordMode {
                        guard let ports, let value = Int(port) else { throw LocalServicePorts.Problem.unsupported }
                        return try await local.savePorts(for: target, original: ports, port: value, console: Int(console))
                    }
                    if filePassword {
                        return try await LocalCredentialManager.change(target, current: current, newPassword: newPassword)
                    }
                    try await local.withAccountChange(for: target) {
                        if target.name == "Nacos" {
                            try await NacosAccount.change(target, username: username, currentPassword: current, newPassword: newPassword)
                        } else if target.name == "MySQL" {
                            try await MySQLAccount.change(target, username: username, current: current, newPassword: newPassword)
                        } else { throw LocalServicePorts.Problem.unsupported }
                    }
                    return L10n.tr("密码已修改，请同步更新客户端。", "Password changed. Update your clients.")
                }
                if needsStop { control.forgetStart(target) }
                clearPasswords()
                dismiss()
            } catch {
                failure = error.localizedDescription
                current = ""
                reviewing = false
            }
        }
    }
}
