import Foundation
import Observation
import MacCleanKit

@MainActor @Observable
final class DeploymentCenter {
    static let shared = DeploymentCenter()
    private(set) var catalog: [ToolchainTool: [String]] = [:]
    private(set) var formulae: [String] = []
    private(set) var installed = Set<String>()
    private(set) var brewAvailable = false
    private(set) var dockerAvailable = false
    private(set) var scanning = false
    private(set) var busy = false
    private(set) var output = ""
    private(set) var error: String?
    @ObservationIgnored private var job: Task<Void, Never>?
    @ObservationIgnored private var jobID = UUID()

    private static func installedNames() async throws -> Set<String> {
        let lines = try await DeploymentCLI.run(.brew, ["list", "--formula", "--versions"], timeout: 30)
        return Set(lines.split(whereSeparator: \.isNewline).compactMap { $0.split(separator: " ").first.map(String.init) })
    }

    func refresh() {
        guard !scanning && !busy else { return }
        scanning = true
        error = nil
        brewAvailable = DeploymentCLI.url(.brew) != nil
        dockerAvailable = DeploymentCLI.url(.docker) != nil
        Task {
            defer { scanning = false }
            guard brewAvailable else { return }
            do {
                async let current = Self.installedNames()
                let response = try await DeploymentCLI.run(.brew, ["formulae"], timeout: 40)
                installed = try await current
                let names = Set(response.split(whereSeparator: \.isWhitespace).map(String.init).filter {
                    $0.range(of: #"\A[a-z0-9][a-z0-9+@_.-]*\z"#, options: .regularExpression) != nil
                })
                formulae = names.sorted()
                for tool in ToolchainTool.allCases {
                    let matches = formulae.filter { tool.matches(formula: $0) }
                    catalog[tool] = matches.sorted {
                        if $0 == tool.defaultFormula { return $1 != tool.defaultFormula }
                        if $1 == tool.defaultFormula { return false }
                        return $0.localizedStandardCompare($1) == .orderedDescending
                    }
                }
            } catch { self.error = error.localizedDescription }
        }
    }

    func preview(_ spec: DeploymentSpec) -> String {
        ([spec.method == .brew ? "brew" : "docker"] + spec.arguments).joined(separator: " ")
    }

    func issue(_ spec: DeploymentSpec) -> String? {
        if busy || scanning { return L10n.tr("请等待当前任务完成。", "Please wait for the current task.") }
        if let issue = spec.issue { return issue }
        if spec.method == .brew {
            if !brewAvailable { return L10n.tr("请先安装 Homebrew。", "Install Homebrew first.") }
            if installed.contains(spec.formula) { return L10n.tr("该配方已安装。", "Formula already installed.") }
            if !formulae.contains(spec.formula) { return L10n.tr("在本机目录中未找到该配方，请刷新。", "Formula unavailable. Refresh the catalog.") }
        } else if !dockerAvailable {
            return L10n.tr("请先安装并启动 Docker。", "Install and start Docker first.")
        }
        return nil
    }

    func deploy(_ spec: DeploymentSpec) {
        if let issue = issue(spec) { error = issue; return }
        if spec.method == .brew { install(formula: spec.formula); return }
        start(label: spec.image) { [self] _ in
            let names = try await DeploymentCLI.run(.docker, ["ps", "-a", "--format", "{{.Names}}"], timeout: 10)
            let volumes = try await DeploymentCLI.run(.docker, ["volume", "ls", "--format", "{{.Name}}"], timeout: 10)
            guard !names.split(whereSeparator: \.isNewline).contains(Substring(spec.name)),
                  !volumes.split(whereSeparator: \.isNewline).contains(Substring(spec.volume)) else {
                throw ToolchainProfile.Problem(L10n.tr("已有同名容器或数据卷，请换一个名称。", "Container or volume already exists. Choose another name."))
            }
            guard let port = UInt16(spec.port), await LocalServiceEndpoint.portsFree([Int(port)]) else {
                throw ToolchainProfile.Problem(L10n.tr("本机端口已占用或不可用。", "Local port in use or unavailable."))
            }
            output += L10n.tr("\n正在拉取镜像并创建容器…", "\nPulling the image and creating the container…")
            let id = try await DeploymentCLI.run(.docker, spec.arguments, environment: spec.environment)
            guard id.range(of: #"\A[0-9a-f]{64}\z"#, options: .regularExpression) != nil else {
                throw ToolchainProfile.Problem(L10n.tr("未得到有效的容器标识。", "Invalid container ID."))
            }
            try await Task.sleep(for: .seconds(2))
            let state = try await DeploymentCLI.run(.docker, ["inspect", "--format", "{{.State.Status}}", id], timeout: 10)
            guard state == "running" else {
                throw ToolchainProfile.Problem(L10n.tr("容器已创建但未运行，请检查 Docker 日志。", "Container created but not running. Check Docker logs."))
            }
            return spec.name + L10n.tr(" · 容器运行中  ", " · Container running  ") + "127.0.0.1:" + spec.port
        }
    }

    func install(formula: String) {
        guard brewAvailable, !scanning, formulae.contains(formula), !installed.contains(formula) else { return }
        start(label: formula) { [self] id in
            if try await Self.installedNames().contains(formula) {
                installed.insert(formula)
                return L10n.tr("已安装，无需重复安装。", "Already installed.")
            }
            _ = try await DeploymentCLI.run(.brew, ["install", formula]) { chunk in
                Task { @MainActor in
                    guard self.busy, self.jobID == id else { return }
                    self.output = String((self.output + "\n" + chunk).suffix(8_192))
                }
            }
            installed = try await Self.installedNames()
            guard installed.contains(formula) else {
                throw ToolchainProfile.Problem(L10n.tr("安装结果未能确认，请刷新检查。", "Installation could not be confirmed. Refresh to check."))
            }
            return formula + L10n.tr(" 已安装，服务与自启动设置未改变。", " installed. Service and login preferences are unchanged.")
        }
    }

    func cancel() { job?.cancel() }

    func append(_ message: String, job id: UUID) {
        guard busy, jobID == id else { return }
        output = String((output + "\n" + message).suffix(8_192))
    }

    func start(label: String, run: @escaping @MainActor (UUID) async throws -> String) {
        guard !busy else { return }
        let activity = AppOperationActivity.shared
        guard !activity.isBusy && !activity.isPreparingUpdate && !ManagedUpgradeCenter.shared.busy else {
            error = L10n.tr("请等待其他操作结束。", "Wait for other operations to finish.")
            return
        }
        busy = true
        jobID = UUID()
        error = nil
        output = label
        job = Task {
            defer { busy = false; job = nil }
            do {
                let ticket = try await activity.begin()
                defer { activity.end(ticket) }
                let result = try await run(jobID)
                output += "\n" + result
                DeveloperControl.shared.refresh()
                ToolchainCenter.shared.refresh()
            } catch is CancellationError {
                error = L10n.tr("已请求取消，请刷新核对已完成的步骤。", "Cancellation requested. Refresh to check completed steps.")
            } catch { self.error = error.localizedDescription }
        }
    }
}
