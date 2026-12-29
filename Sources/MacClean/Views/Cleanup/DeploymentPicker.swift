import SwiftUI
import MacCleanKit

struct DeploymentPicker: View {
    @Environment(\.dismiss) private var dismiss
    @State private var center = DeploymentCenter.shared
    @State private var spec = DeploymentSpec()
    @State private var confirming = false
    @State private var stopping = false
    @State private var showingLog = false
    @State private var browsingFormulas = false
    @State private var releaseTool: ToolchainTool?

    private var docker: Bool { spec.method == .docker }
    private var available: Bool { docker ? center.dockerAvailable : center.brewAvailable }
    private var channel: String { docker ? "Docker" : "Homebrew" }
    private var hasLog: Bool { center.busy || center.error != nil || !center.output.isEmpty }
    private var formulas: [String] { center.catalog[spec.tool] ?? [] }

    private var command: String {
        var preview = spec
        preview.password = docker && spec.tool.requiresPassword ? "••••••••" : ""
        return center.preview(preview)
    }

    var body: some View {
        VStack(spacing: 12) {
            header
            if showingLog || center.busy {
                log
            } else {
                HStack(spacing: 12) {
                    tools
                    settings
                }
            }
        }
        .padding(16)
        .frame(width: 744, height: 480)
        .background(Color.managerCanvas)
        .tint(Color.managerAccent)
        .onAppear {
            showingLog = center.busy
            if !center.busy && !center.scanning { center.refresh() }
            syncFormula()
        }
        .sheet(item: $releaseTool) { ReleasedVersionsView(tool: $0) }
        .sheet(isPresented: $browsingFormulas) { FormulaBrowser() }
        .onDisappear { spec.password = "" }
        .onChange(of: center.catalog) { syncFormula() }
        .alert(L10n.tr("确认部署", "Confirm deployment") + " · " + spec.tool.title, isPresented: $confirming) {
            Button(L10n.tr("取消", "Cancel"), role: .cancel) {}
            Button(L10n.tr("确认执行", "Run deployment")) {
                guard !center.busy, !center.scanning, available, center.issue(spec) == nil else { return }
                showingLog = true
                center.deploy(spec)
                spec.password = ""
            }
            .accessibilityIdentifier("deployment.confirm")
        } message: {
            Text(verbatim: (docker
                ? L10n.tr("将拉取镜像并启动容器，请核对本机端口和数据卷。", "Review the local port and volume before pulling the image and starting the container.")
                : L10n.tr("Homebrew 将下载并安装所选软件及所需依赖。", "Homebrew will download and install the selected package and its dependencies.")) + "\n\n" + command)
        }
        .alert(L10n.tr("停止部署？", "Stop deployment?"), isPresented: $stopping) {
            Button(L10n.tr("继续部署", "Keep deploying"), role: .cancel) {}
            Button(L10n.tr("停止部署", "Stop deployment"), role: .destructive) {
                if center.busy { center.cancel() }
            }
        } message: {
            Text(L10n.tr("已下载的文件和已完成的更改可能保留。", "Downloaded files and completed changes may remain."))
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "shippingbox").font(.title2).foregroundStyle(Color.managerAccent)
            Text(L10n.tr("部署软件", "Deploy software")).font(.title2.bold()).accessibilityAddTraits(.isHeader)
            Spacer()
            if !showingLog && !center.busy {
                if hasLog {
                    Button(L10n.tr("执行记录", "Last run")) { showingLog = true }
                        .buttonStyle(ToolActionStyle(.secondary, compact: true))
                }
                if center.scanning { ProgressView().controlSize(.small) }
                Button { center.refresh() } label: {
                    Label(L10n.tr("刷新渠道", "Refresh channels"), systemImage: "arrow.clockwise")
                }
                .buttonStyle(ToolActionStyle(.secondary, compact: true)).disabled(center.scanning)
                .accessibilityIdentifier("deployment.refresh")
            }
            Button { dismiss() } label: { Image(systemName: "xmark") }
                .buttonStyle(ToolIconStyle())
                .accessibilityLabel(L10n.tr("关闭", "Close")).help(L10n.tr("关闭", "Close"))
                .accessibilityIdentifier("deployment.close")
                .keyboardShortcut(.cancelAction)
        }
    }

    private var tools: some View {
        VStack(spacing: 0) {
            toolList
            Divider()
            Button { browsingFormulas = true } label: {
                Label(L10n.tr("其他软件", "More software"), systemImage: "plus.magnifyingglass")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(ToolActionStyle(.secondary, compact: true))
            .accessibilityIdentifier("deployment.more")
            .help(L10n.tr("搜索并安装其他 Homebrew 软件", "Find and install other Homebrew packages"))
            .padding(8)
        }.frame(width: 166).toolSurface()
    }

    private var toolList: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                ForEach([true, false], id: \.self) { supportsDocker in
                    let tools = ToolchainTool.allCases.filter { !$0.images.isEmpty == supportsDocker }
                    if !tools.isEmpty {
                        Text(supportsDocker ? L10n.tr("支持容器", "Container support") : L10n.tr("本机工具", "Local tools"))
                            .font(.caption.weight(.semibold)).foregroundStyle(Color.managerMuted)
                            .padding(.horizontal, 9).padding(.top, 6).padding(.bottom, 2)
                        ForEach(tools) { tool in
                            let selected = spec.tool == tool
                            Button {
                                guard !selected else { return }
                                choose(tool, method: supportsDocker ? spec.method : .brew)
                            } label: {
                                HStack {
                                    Text(tool.title).fontWeight(selected ? .semibold : .medium)
                                    Spacer(minLength: 3)
                                    if selected { Image(systemName: "chevron.right").font(.caption.bold()) }
                                }
                                .padding(.horizontal, 9).frame(height: 28)
                                .foregroundStyle(selected ? Color.managerAccent : .primary)
                                .background(Color.managerAccent.opacity(selected ? 0.12 : 0), in: RoundedRectangle(cornerRadius: 8))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain).modifier(ToolFeedback(radius: 8, tint: .managerAccent))
                            .accessibilityAddTraits(selected ? .isSelected : [])
                            .accessibilityIdentifier("deployment.tool." + tool.rawValue)
                        }
                    }
                }
            }.padding(8)
        }
    }

    private func choose(_ tool: ToolchainTool, method: DeploymentMethod) {
        spec = DeploymentSpec(tool: tool, method: method)
        syncFormula()
    }

    private func syncFormula() {
        if !docker, !formulas.contains(spec.formula), let first = formulas.first { spec.formula = first }
    }

    private var settings: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text(spec.tool.title).font(.title3.bold())
                ReleasedVersionsButton(tool: spec.tool, selection: $releaseTool)
                Spacer()
                if spec.tool.images.isEmpty {
                    Label("Homebrew", systemImage: "shippingbox").foregroundStyle(Color.managerMuted)
                } else {
                    ToolFilter(title: L10n.tr("部署方式", "Deployment method"), selection: Binding(
                        get: { spec.method }, set: { method in
                            if method != spec.method { choose(spec.tool, method: method) }
                        }
                    ), options: [
                        .init(.brew, "Homebrew", "shippingbox"),
                        .init(.docker, "Docker", "cube")
                    ])
                    .accessibilityIdentifier("deployment.method")
                }
            }.padding(14)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if !center.scanning && !available { missingChannel }
                    if docker { dockerFields } else { brewFields }
                    if docker || !spec.formula.isEmpty {
                        VStack(alignment: .leading, spacing: 5) {
                            Label(L10n.tr("命令预览", "Command preview"), systemImage: "terminal")
                                .font(.caption.weight(.semibold)).foregroundStyle(Color.managerMuted)
                            Text(verbatim: command)
                                .font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading).padding(10)
                        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 9))
                    }
                }.padding(14)
            }
            .id(spec.tool.rawValue + channel)
            Divider()
            actions
        }.toolSurface()
    }

    private var missingChannel: some View {
        HStack {
            Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
            Text(docker ? L10n.tr("Docker 不可用，请安装或启动后刷新。", "Install or start Docker, then refresh.")
                        : L10n.tr("未找到 Homebrew，请安装后刷新。", "Install Homebrew, then refresh."))
            Spacer(minLength: 2)
            if let url = URL(string: docker ? "https://docs.docker.com/desktop/setup/install/mac-install/" : "https://brew.sh/") {
                Link(L10n.tr("安装说明", "Install guide"), destination: url)
            }
        }.font(.callout)
    }

    private var brewFields: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker(L10n.tr("软件包", "Formula"), selection: $spec.formula) {
                ForEach(formulas, id: \.self) { name in
                    Text(name + (center.installed.contains(name) ? L10n.tr(" · 已安装", " · Installed") : "")).tag(name)
                }
                if !formulas.contains(spec.formula) {
                    Text(spec.formula.isEmpty ? L10n.tr("暂无版本", "No versions") : spec.formula).tag(spec.formula)
                }
            }
            .disabled(formulas.isEmpty || center.scanning)
            .accessibilityIdentifier("deployment.formula")
            Text(L10n.tr("安装在本机。完成后可在「版本切换」中选择终端使用的版本。", "Installs locally. Use Switch versions to choose a terminal default after installation."))
                .font(.callout).foregroundStyle(Color.managerMuted)
        }
    }

    private var dockerFields: some View {
        VStack(alignment: .leading, spacing: 9) {
            Picker(L10n.tr("镜像", "Image"), selection: $spec.image) {
                ForEach(spec.tool.images, id: \.self) { image in Text(image).tag(image) }
            }.accessibilityIdentifier("deployment.image")
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                GridRow {
                    field(L10n.tr("容器名称", "Container name"), text: $spec.name, key: "name")
                    field(L10n.tr("命名卷", "Named volume"), text: $spec.volume, key: "volume")
                }
                GridRow {
                    field(L10n.tr("本机端口", "Local port"), text: $spec.port, key: "port")
                    if spec.tool.requiresPassword {
                        let label = L10n.tr("数据库密码", "Database password")
                        VStack(alignment: .leading, spacing: 3) {
                            Text(label).font(.caption).foregroundStyle(Color.managerMuted)
                            SecureField(label, text: $spec.password).labelsHidden().privacySensitive()
                                .accessibilityLabel(label).accessibilityIdentifier("deployment.password")
                        }
                    }
                }
            }
            HStack {
                Text(verbatim: "127.0.0.1:\(spec.port) → \(spec.tool.containerPort)")
                    .font(.caption.monospacedDigit()).foregroundStyle(Color.managerMuted)
                Spacer()
                Toggle(L10n.tr("自动重启", "Auto restart"), isOn: $spec.restart)
                    .toggleStyle(.switch).controlSize(.small)
                    .accessibilityIdentifier("deployment.restart")
            }
            if spec.tool.requiresPassword {
                Label(L10n.tr("密码会传入容器环境，Docker 管理员可以读取。", "Docker administrators can read the password in the container environment."),
                      systemImage: "lock.shield").font(.caption).foregroundStyle(Color.managerMuted)
            }
        }.textFieldStyle(.roundedBorder)
    }

    private func field(_ label: String, text: Binding<String>, key: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.caption).foregroundStyle(Color.managerMuted)
            TextField(label, text: text).labelsHidden()
                .accessibilityLabel(label).accessibilityIdentifier("deployment." + key)
        }
    }

    private var actions: some View {
        let issue = center.issue(spec)
        return HStack(spacing: 10) {
            if center.scanning {
                Text(L10n.tr("正在检测部署渠道…", "Checking deployment channels…"))
            } else if let problem = issue ?? center.error {
                Text(problem).lineLimit(2).help(problem).textSelection(.enabled)
            }
            Spacer(minLength: 0)
            Button { confirming = true } label: {
                Label(docker ? L10n.tr("部署容器", "Deploy container") : L10n.tr("安装软件", "Install package"),
                      systemImage: docker ? "shippingbox" : "arrow.down.circle")
            }
            .buttonStyle(ToolActionStyle(.primary)).fixedSize()
            .disabled(!available || center.scanning || center.busy || issue != nil)
            .accessibilityIdentifier("deployment.review")
        }.font(.callout).foregroundStyle(Color.managerMuted).padding(12)
    }

    private var log: some View {
        VStack(spacing: 0) {
            HStack {
                if center.busy { ProgressView().controlSize(.small) }
                Text(center.busy ? L10n.tr("正在部署", "Deploying") : L10n.tr("执行记录", "Last run")).font(.headline)
                Spacer()
                if center.busy {
                    Text(L10n.tr("关闭窗口后会继续部署", "Deployment continues if you close this window"))
                        .font(.callout).foregroundStyle(Color.managerMuted)
                    Button(L10n.tr("停止部署", "Stop deployment")) { stopping = true }
                        .buttonStyle(ToolActionStyle(.secondary, compact: true))
                        .accessibilityIdentifier("deployment.stop")
                } else {
                    Button(L10n.tr("返回配置", "Back to setup")) { showingLog = false }
                        .buttonStyle(ToolActionStyle(.secondary, compact: true))
                }
            }.padding(14)
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(verbatim: center.output).font(.system(.callout, design: .monospaced))
                        if let error = center.error {
                            Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                        }
                        Color.clear.frame(height: 1).id("end")
                    }.textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(14)
                }
                .onChange(of: center.output, initial: true) { proxy.scrollTo("end", anchor: .bottom) }
                .onChange(of: center.error) { proxy.scrollTo("end", anchor: .bottom) }
            }
        }.toolSurface()
    }
}
