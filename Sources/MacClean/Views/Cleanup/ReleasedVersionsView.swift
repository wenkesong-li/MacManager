import AppKit
import MacCleanKit
import SwiftUI

struct ReleasedVersionsButton: View {
    let tool: ToolchainTool
    @Binding var selection: ToolchainTool?

    var body: some View {
        Button { selection = tool } label: {
            Label(L10n.tr("全部版本", "All versions"), managerSymbol: "list.bullet.rectangle")
        }
        .buttonStyle(ToolActionStyle(.secondary, compact: true)).fixedSize()
        .disabled(ToolchainCenter.shared.saving)
        .help(L10n.tr("查看本机与官网版本，安装或切换默认版本", "Browse installed and published versions, install or change defaults"))
        .accessibilityIdentifier("versions.open." + tool.rawValue)
    }
}

struct ReleasedVersionsView: View {
    let tool: ToolchainTool
    @Environment(\.dismiss) private var dismiss
    @State private var catalog = VersionCatalog()
    @State private var refreshID = 0
    @State private var query = ""
    @State private var scope = Scope.all
    @State private var review: ToolchainDraft?
    @State private var pending: Installation?
    @State private var warning: String?
    @State private var hasAttemptedInstall = false
    @State private var showingLog = false
    @State private var stopping = false
    @State private var wroteProfile = false
    private let local = ToolchainCenter.shared
    private let services = DeveloperControl.shared
    private let deployment = DeploymentCenter.shared

    private enum Scope { case all, installed, available }
    private struct Installation {
        let version: String
        let plan: VersionInstallPlan
    }

    private var busy: Bool { deployment.busy || local.saving }
    private var scanning: Bool { local.scanning || catalog.loading || deployment.scanning }
    private var term: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(spacing: 11) {
            header
            if let message = warning ?? local.error ?? (wroteProfile ? local.message : nil) {
                notice(message, caution: warning != nil || local.error != nil)
            }
            if let review {
                ToolchainConfirmation(draft: review, review: $review, warning: $warning).toolSurface()
            } else if let pending {
                confirmation(pending)
            } else if showingLog {
                log
            } else {
                browser
            }
        }
        .padding(16)
        .frame(width: 708, height: 456)
        .background(Color.managerCanvas)
        .tint(Color.managerAccent)
        .interactiveDismissDisabled(local.saving)
        .task(id: refreshID) {
            services.refresh()
            await catalog.load(tool, force: refreshID > 0)
        }
        .onChange(of: local.saving) { _, saving in
            if !saving && review != nil {
                review = nil
                wroteProfile = true
            }
        }
        .onChange(of: deployment.busy) { _, active in
            if !active && hasAttemptedInstall && deployment.error == nil {
                if scope == .available { scope = .all }
                showingLog = false
                refreshID += 1
            }
        }
        .alert(L10n.tr("停止安装？", "Stop installation?"), isPresented: $stopping) {
            Button(L10n.tr("取消", "Cancel"), role: .cancel) {}
            Button(L10n.tr("停止安装", "Stop installation"), role: .destructive) {
                if deployment.busy { deployment.cancel() }
            }
        } message: {
            Text(L10n.tr("已完成的更改可能保留。", "Completed changes may remain."))
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Text(tool.title).font(.title2.bold())
            Text(L10n.tr("全部版本", "All versions")).font(.title3.weight(.medium))
                .foregroundStyle(Color.managerMuted)
            Spacer()
            if scanning || local.saving { ProgressView().controlSize(.small) }
            if review == nil && pending == nil && !showingLog {
                if let website = catalog.website {
                    Link(destination: website) {
                        Label(catalog.sourceName.isEmpty ? L10n.tr("官网", "Official site") : catalog.sourceName,
                              managerSymbol: "arrow.up.right.square")
                            .font(.callout.weight(.medium)).lineLimit(1)
                    }.help(website.absoluteString)
                } else if !catalog.sourceName.isEmpty {
                    Text(catalog.sourceName).font(.callout).foregroundStyle(Color.managerMuted).lineLimit(1)
                }
                Button {
                    warning = nil
                    wroteProfile = false
                    refreshID += 1
                } label: { Label(L10n.tr("刷新", "Refresh"), managerSymbol: "arrow.clockwise") }
                    .buttonStyle(ToolActionStyle(.secondary, compact: true))
                    .disabled(busy || scanning).accessibilityIdentifier("versions.refresh")
            }
            Button { dismiss() } label: { ManagerSymbol("xmark") }
                .buttonStyle(ToolIconStyle()).disabled(local.saving)
                .keyboardShortcut(review == nil && pending == nil && !showingLog ? .cancelAction : nil)
                .accessibilityLabel(L10n.tr("关闭", "Close")).help(L10n.tr("关闭", "Close"))
        }
    }

    private var browser: some View {
        let installed = local.candidates.filter { $0.tool == tool }
        let matches = installed.filter { item in
            term.isEmpty || [item.version, item.source, item.executable.path].contains { $0.localizedCaseInsensitiveContains(term) }
        }
        let localRows = scope == .available ? [] : matches
        // The installed formula can have a different version than its command.
        // Surface both records without offering a duplicate install or a bogus default.
        var packages: [String] = []
        var online: [String] = []
        for version in catalog.versions where catalog.installed(version).isEmpty {
            if catalog.packageInstalled(version), catalog.plan(version) == nil {
                packages.append(version)
            } else if scope != .installed, term.isEmpty || version.localizedCaseInsensitiveContains(term),
                      scope != .available || catalog.plan(version) != nil {
                online.append(version)
            }
        }
        let packageRows = scope == .available ? [] : packages.filter {
            term.isEmpty || $0.localizedCaseInsensitiveContains(term) || "Homebrew".localizedCaseInsensitiveContains(term)
        }
        return VStack(spacing: 9) {
            FilterToolbar(spacing: 12) {
                ToolFilter(title: L10n.tr("版本范围", "Show versions"), selection: $scope, options: [
                    .init(.all, L10n.tr("全部", "All"), "list.bullet"),
                    .init(.installed, L10n.tr("已安装", "Installed"), "checkmark.circle", count: installed.count + packages.count),
                    .init(.available, L10n.tr("可安装", "Installable"), "arrow.down.circle")
                ])
                ToolSearchField(L10n.tr("搜索版本、来源或路径", "Version, source or path"), text: $query)
                    .accessibilityIdentifier("versions.search")
            }
            if let note = catalog.note, !note.isEmpty { notice(note, caution: true) }
            if localRows.isEmpty && packageRows.isEmpty && online.isEmpty {
                empty.frame(maxWidth: .infinity, maxHeight: .infinity).toolSurface()
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        if !localRows.isEmpty {
                            section(L10n.tr("本机安装", "On this Mac"), count: localRows.count)
                            ForEach(localRows) { item in localRow(item) }
                        }
                        if !packageRows.isEmpty {
                            section(L10n.tr("Homebrew 软件包", "Homebrew packages"), count: packageRows.count)
                            ForEach(packageRows, id: \.self) { version in remoteRow(version) }
                        }
                        if !online.isEmpty {
                            section(L10n.tr("更多版本", "More versions"), count: online.count)
                            ForEach(online, id: \.self) { version in remoteRow(version) }
                        } else if catalog.loading && scope != .installed {
                            ProgressView(L10n.tr("正在读取版本目录…", "Loading releases…"))
                                .controlSize(.small).padding(16)
                        }
                    }.padding(.horizontal, 12).padding(.bottom, 8)
                }
                .id(scope).toolSurface()
            }
            if hasAttemptedInstall {
                HStack {
                    if deployment.busy { ProgressView().controlSize(.small) }
                    let last = deployment.output.split(separator: "\n").last.map(String.init) ?? ""
                    Text(deployment.error ?? last).font(.callout).lineLimit(1).truncationMode(.middle)
                        .foregroundStyle(deployment.error == nil ? Color.managerMuted : .orange)
                    Spacer()
                    Button(L10n.tr("安装记录", "Install log")) { showingLog = true }
                        .buttonStyle(ToolActionStyle(.secondary, compact: true))
                }
            } else {
                Text(ToolchainPicker.note(tool)).font(.callout).foregroundStyle(Color.managerMuted)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    @ViewBuilder private var empty: some View {
        if scanning {
            ProgressView(L10n.tr("正在读取版本目录…", "Loading releases…"))
        } else {
            VStack(spacing: 10) {
                Label(L10n.tr("没有匹配的版本", "No matching versions"), managerSymbol: "magnifyingglass")
                    .font(.headline)
                if scope != .all || !term.isEmpty {
                    Button(L10n.tr("显示全部版本", "Show all versions")) { scope = .all; query = "" }
                        .buttonStyle(ToolActionStyle(.secondary, compact: true))
                }
            }
        }
    }

    private func section(_ title: String, count: Int) -> some View {
        HStack(spacing: 6) {
            Text(title).fontWeight(.semibold)
            Text("\(count)").monospacedDigit()
            Rectangle().fill(Color.managerMuted.opacity(0.16)).frame(height: 1).padding(.leading, 5)
        }
        .font(.caption).foregroundStyle(Color.managerMuted)
        .padding(.horizontal, 7).padding(.top, 12).padding(.bottom, 5)
    }

    private func localRow(_ item: ToolchainCandidate) -> some View {
        let managed = local.overrides[tool]?.id == item.id
        let inferred = local.overrides[tool] == nil && local.suggested[tool]?.id == item.id
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Text(item.version).font(.headline.monospacedDigit()).layoutPriority(1)
                    Label(L10n.tr("已安装", "Installed"), managerSymbol: "checkmark.circle.fill")
                        .foregroundStyle(Color.managerAccent)
                    Text(item.source).foregroundStyle(Color.managerMuted)
                    if let state = runningState(item) {
                        Text(state).fontWeight(.medium)
                    }
                    if inferred { Text(L10n.tr("推断默认", "Likely default")).foregroundStyle(Color.managerMuted) }
                }.font(.caption).lineLimit(1)
                Text(item.executable.path).font(.caption).foregroundStyle(Color.managerMuted)
                    .lineLimit(1).truncationMode(.middle).help(item.executable.path)
            }.frame(maxWidth: .infinity, alignment: .leading)
            if managed {
                Label(L10n.tr("终端默认", "Terminal default"), managerSymbol: "pin.fill")
                    .font(.callout.weight(.medium)).foregroundStyle(Color.managerAccent)
            } else {
                Button(L10n.tr("设为默认", "Set default")) {
                    warning = nil
                    wroteProfile = false
                    review = ToolchainDraft(tool: tool, selection: item)
                }
                .buttonStyle(ToolActionStyle(.secondary, compact: true))
                .disabled(busy || !local.canEdit)
                .accessibilityLabel(L10n.tr("设为默认", "Set default") + " · " + item.version + " · " + item.source)
                .accessibilityIdentifier("versions.default." + item.id)
            }
            Button { NSWorkspace.shared.activateFileViewerSelecting([item.executable]) } label: {
                ManagerSymbol("folder")
            }
            .buttonStyle(ToolIconStyle(compact: true)).help(item.executable.path)
            .accessibilityLabel(L10n.tr("在访达中显示", "Reveal in Finder") + " · " + item.version)
        }
        .padding(.horizontal, 8).padding(.vertical, 9)
        .background(Color.managerAccent.opacity(managed ? 0.07 : 0), in: RoundedRectangle(cornerRadius: 10))
    }

    /// Do not infer liveness from the version string, a PATH entry, or the selected default.
    private func runningState(_ item: ToolchainCandidate) -> String? {
        func sameInstallation(_ runtime: DeveloperRuntime) -> Bool {
            guard ToolchainTool(runtimeName: runtime.name) == item.tool else { return false }
            return runtime.executable?.path == item.executable.path ||
                runtime.executable?.deletingLastPathComponent().path == item.bin.path ||
                runtime.root.path == item.home.path || item.home.path.hasPrefix(runtime.root.path + "/libexec/") ||
                item.home.path == runtime.root.path + "/libexec" || item.home.path == runtime.root.path + "/installation" ||
                item.home.path == runtime.root.path + "/Contents/Home"
        }
        if let service = services.runtimes.first(where: sameInstallation) {
            let state = services.control(for: service)
            return state.running ? L10n.tr("运行中", "Running") : state.status
        }
        if let runtime = services.tools.first(where: sameInstallation) {
            return runtime.running ? L10n.tr("运行中", "Running") : L10n.tr("未运行", "Stopped")
        }
        return nil
    }

    private func remoteRow(_ version: String) -> some View {
        let plan = catalog.plan(version)
        return HStack(spacing: 10) {
            Text(version).font(.system(.body, design: .monospaced).weight(.medium)).lineLimit(1)
            if catalog.isOfficial(version) {
                Text(catalog.sourceName).font(.caption).foregroundStyle(Color.managerMuted).lineLimit(1)
            }
            Spacer()
            if let plan {
                Text(plan.title).font(.caption).foregroundStyle(Color.managerMuted).lineLimit(1)
                Button(L10n.tr("安装", "Install")) {
                    warning = nil
                    wroteProfile = false
                    pending = Installation(version: version, plan: plan)
                }
                .buttonStyle(ToolActionStyle(.secondary, compact: true))
                .disabled(busy || local.scanning || deployment.scanning)
                .accessibilityLabel(L10n.tr("安装", "Install") + " · " + tool.title + " " + version)
                .accessibilityIdentifier("versions.install." + version)
            } else if catalog.packageInstalled(version) {
                Label(L10n.tr("软件包已安装", "Package installed"), managerSymbol: "checkmark.circle.fill")
                    .font(.callout).foregroundStyle(Color.managerAccent)
            } else if let website = catalog.website {
                Link(destination: website) {
                    Label(L10n.tr("官网", "Website"), managerSymbol: "arrow.up.right.square")
                }
                .help(website.absoluteString).fixedSize()
            } else {
                Text(L10n.tr("暂无安装渠道", "No installer")).foregroundStyle(Color.managerMuted).font(.callout)
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 7)
        .overlay(alignment: .bottom) { Divider().opacity(0.55) }
    }

    private func confirmation(_ item: Installation) -> some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 13) {
                    Text(tool.title + " " + item.version).font(.title2.bold())
                    Label(item.plan.title, managerSymbol: "shippingbox").font(.headline)
                    Text(item.plan.detail)
                        .fixedSize(horizontal: false, vertical: true)
                        .foregroundStyle(Color.managerMuted)
                    Text(verbatim: item.plan.command)
                        .font(.system(.callout, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading).padding(12)
                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 9))
                }.textSelection(.enabled).padding(16)
            }
            Divider()
            HStack {
                Button(L10n.tr("返回选择", "Back")) { pending = nil }
                    .keyboardShortcut(.cancelAction).buttonStyle(ToolActionStyle(.secondary))
                Spacer()
                Button(L10n.tr("确认安装", "Confirm install")) { install(item) }
                    .buttonStyle(ToolActionStyle(.primary)).disabled(busy || scanning)
                    .accessibilityIdentifier("versions.confirm")
            }.padding(12)
        }.toolSurface()
    }

    private func install(_ item: Installation) {
        pending = nil
        guard !busy, !scanning, catalog.installed(item.version).isEmpty,
              catalog.plan(item.version) == item.plan else {
            warning = L10n.tr("安装选项已变化，请重新选择版本。", "Install options changed. Review the version again.")
            return
        }
        hasAttemptedInstall = true
        showingLog = true
        catalog.install(item.version)
    }

    private var log: some View {
        VStack(spacing: 0) {
            HStack {
                Button(L10n.tr("返回版本列表", "Back to versions")) { showingLog = false }
                    .keyboardShortcut(.cancelAction).buttonStyle(ToolActionStyle(.secondary, compact: true))
                Spacer()
                if deployment.busy {
                    ProgressView().controlSize(.small)
                    Button(L10n.tr("停止安装", "Stop installation")) { stopping = true }
                        .buttonStyle(ToolActionStyle(.secondary, compact: true))
                }
            }.padding(12)
            Divider()
            ScrollViewReader { reader in
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(verbatim: deployment.output).font(.system(.callout, design: .monospaced))
                        if let error = deployment.error { notice(error, caution: true) }
                        Color.clear.frame(height: 1).id("latest")
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(12).textSelection(.enabled)
                }
                .onChange(of: deployment.output, initial: true) { reader.scrollTo("latest", anchor: .bottom) }
                .onChange(of: deployment.error) { reader.scrollTo("latest", anchor: .bottom) }
            }
        }.toolSurface()
    }

    private func notice(_ text: String, caution: Bool) -> some View {
        Label(text, managerSymbol: caution ? "exclamationmark.triangle" : "checkmark.circle.fill")
            .font(.callout).foregroundStyle(caution ? Color.orange : Color.managerAccent)
            .lineLimit(2).help(text).textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
