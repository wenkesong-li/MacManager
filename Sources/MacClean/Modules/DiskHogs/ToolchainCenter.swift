import Foundation
import Observation
import MacCleanKit

@MainActor @Observable
final class ToolchainCenter {
    static let shared = ToolchainCenter()
    private(set) var revision = 0
    private(set) var scanning = false
    private(set) var saving = false
    private(set) var candidates: [ToolchainCandidate] = []
    private(set) var overrides: [ToolchainTool: ToolchainCandidate] = [:]
    private(set) var suggested: [ToolchainTool: ToolchainCandidate] = [:]
    private(set) var error: String?
    private(set) var message: String?
    let profile = ToolchainProfile.location
    @ObservationIgnored private var loaded = false
    @ObservationIgnored private var snapshot: ToolchainProfile?
    var canEdit: Bool { !scanning && !saving && error == nil && snapshot != nil }

    func loadIfNeeded() {
        if !loaded { refresh() }
    }

    func refresh() {
        guard !scanning && !saving else { return }
        error = nil
        message = nil
        scanning = true
        Task {
            let list = await ToolchainInventory.scan()
            let file = profile
            let hints = await Task.detached(priority: .utility) { Self.infer(list) }.value
            do {
                let state = try await Task.detached(priority: .utility) { try ToolchainProfile(file: file) }.value
                snapshot = state
                overrides = state.selections
            } catch {
                self.error = error.localizedDescription
                snapshot = nil
                overrides = [:]
            }
            suggested = hints
            candidates = list
            scanning = false
            loaded = true
        }
    }

    func hasOverride(_ item: DeveloperRuntime) -> Bool {
        guard let tool = ToolchainTool(runtimeName: item.name) else { return false }
        return overrides[tool] != nil
    }

    func isDefault(_ item: DeveloperRuntime) -> Bool {
        guard let tool = ToolchainTool(runtimeName: item.name),
              let match = overrides[tool] ?? suggested[tool] else { return item.active }
        guard candidates.contains(where: { $0.id == match.id }) else { return false }
        return item.root.path == match.home.path
            || item.executable?.deletingLastPathComponent().path == match.bin.path
            || match.home.path.hasPrefix(item.root.path + "/Contents/Home")
            || match.home.path.hasPrefix(item.root.path + "/libexec")
    }

    func preview(_ tool: ToolchainTool, selection: ToolchainCandidate?) -> String {
        guard let candidate = selection ?? overrides[tool] else { return "" }
        return ToolchainProfile.commands(for: candidate)
    }

    func apply(_ tool: ToolchainTool, selection: ToolchainCandidate?) {
        guard canEdit, let snapshot else { return }
        let activity = AppOperationActivity.shared
        guard !activity.isBusy && !activity.isPreparingUpdate && !ManagedUpgradeCenter.shared.busy else {
            message = L10n.tr("请等待其他操作完成。", "Wait until other operations finish.")
            return
        }
        saving = true
        error = nil
        message = nil
        Task {
            defer { saving = false }
            do {
                let ticket = try await activity.begin()
                defer { activity.end(ticket) }
                if let selection {
                    let fresh = await ToolchainInventory.scan()
                    guard selection.tool == tool, fresh.contains(selection) else {
                        throw ToolchainProfile.Problem(L10n.tr("工具版本或路径已变更，请重新扫描。", "Installation changed. Refresh before applying."))
                    }
                }
                let saved = try await Task.detached(priority: .userInitiated) {
                    try snapshot.save(tool, choice: selection)
                }.value
                self.snapshot = saved
                overrides = saved.selections
                revision &+= 1
                let value = selection?.version ?? L10n.tr("已恢复", "Restored")
                message = tool.title + " · " + value + "   " +
                    L10n.tr("在新终端窗口中生效，已运行的服务不受影响。", "Open a new terminal. Running services are unchanged.")
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    /// Only hints. The GUI launch environment need not match an interactive
    /// terminal. Never execute an installed tool or a user's shell startup file.
    nonisolated private static func infer(_ list: [ToolchainCandidate]) -> [ToolchainTool: ToolchainCandidate] {
        let env = ProcessInfo.processInfo.environment
        let home = FileManager.default.homeDirectoryForCurrentUser
        let path = (env["PATH"] ?? "").split(separator: ":").filter { $0.hasPrefix("/") }.map(String.init)
        let alias = ToolchainInventory.nvmDefault(in: home)
        var result: [ToolchainTool: ToolchainCandidate] = [:]
        for tool in ToolchainTool.allCases {
            let group = list.filter { $0.tool == tool }
            if let key = tool.homeKey, let selected = env[key], let item = group.first(where: { $0.home.path == selected }) {
                result[tool] = item
                continue
            }
            for root in path + ["/opt/homebrew/bin", "/usr/local/bin"] {
                let exe = URL(filePath: root).appending(path: tool.command).resolvingSymlinksInPath()
                if let item = group.first(where: { $0.executable.resolvingSymlinksInPath().path == exe.path }) {
                    result[tool] = item
                    break
                }
            }
            if result[tool] == nil && tool == .node, let alias, !alias.isEmpty {
                result[tool] = group.first { $0.source == "nvm" && ($0.version == alias || $0.version.hasPrefix(alias + ".")) }
            }
            if result[tool] == nil && tool == .java {
                result[tool] = group.first { $0.source == "JDK" }
            }
        }
        return result
    }
}
