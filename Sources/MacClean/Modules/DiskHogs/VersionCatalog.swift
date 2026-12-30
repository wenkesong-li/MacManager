import Foundation
import Observation
import MacCleanKit

struct VersionInstallPlan: Equatable, Sendable {
    let title: String
    let detail: String
    let command: String
    fileprivate let route: Route
    fileprivate enum Route: Equatable, Sendable {
        case brew(String)
        case mise(bootstrap: Bool, tag: String)
    }
}

/// The release list and the available binary packages are distinct. Never
/// assume "foo@8" will install a specific patch based on the formula name.
private struct BrewVersions: Decodable, Sendable {
    struct Formula: Decodable, Sendable {
        struct Published: Decodable, Sendable { let stable: String? }
        struct Local: Decodable, Sendable { let version: String }
        let name: String
        let tap: String
        let disabled: Bool
        let versions: Published
        let installed: [Local]
    }
    let formulae: [Formula]

    static func read(_ tool: ToolchainTool, names: [String]) async throws -> [Formula] {
        let keys: [String]
        if names.isEmpty {
            let response = try await DeploymentCLI.run(.brew, ["formulae"], timeout: 35)
            keys = response.split(whereSeparator: \.isNewline).map(String.init).filter(tool.matches)
        } else {
            keys = names.filter(tool.matches)
        }
        guard !keys.isEmpty else { return [] }
        let info = try await DeploymentCLI.run(.brew, ["info", "--json=v2", "--formula"] + keys, timeout: 30)
        let data = try JSONDecoder().decode(Self.self, from: Data(info.utf8))
        return data.formulae.filter { $0.tap == "homebrew/core" && keys.contains($0.name) }
    }
}

@MainActor @Observable
final class VersionCatalog {
    private(set) var loading = false
    private(set) var note: String?
    private(set) var website: URL?
    private(set) var sourceName = ""
    private var tool: ToolchainTool?
    private var official: Set<String> = []
    private var formulae: [String: String] = [:]
    private var installedPackages: Set<String> = []
    private var hasBrew = false
    private var hasMise = false
    private var mise: [String: String] = [:]
    private var requestID = UUID()

    private struct Snapshot {
        let date: Date
        let releases: Set<String>
    }
    private static var cachedTags: [ToolchainTool: (Date, [String: String])] = [:]
    private static var cache: [ToolchainTool: Snapshot] = [:]

    var versions: [String] {
        guard let tool else { return [] }
        let local = ToolchainCenter.shared.candidates.filter { $0.tool == tool }
        let union = official.union(formulae.keys).union(installedPackages)
            .union(local.map { Self.version($0.version, for: tool) })
        return union.sorted { $0.compare($1, options: .numeric) == .orderedDescending }
    }

    func installed(_ version: String) -> [ToolchainCandidate] {
        guard let tool else { return [] }
        return ToolchainCenter.shared.candidates.filter {
            $0.tool == tool && ($0.version == version || Self.version($0.version, for: tool) == version)
        }
    }

    func packageInstalled(_ version: String) -> Bool { installedPackages.contains(version) }
    func isOfficial(_ version: String) -> Bool { official.contains(version) }

    nonisolated private static func version(_ raw: String, for tool: ToolchainTool) -> String {
        if tool == .java {
            let core = raw.prefix { $0 != "+" }
            if core.hasPrefix("1.8.0_") || core.hasPrefix("1.8.0-") { return "8.0." + core.dropFirst(6) }
            if core.hasPrefix("1.7.0_") { return "7.0." + core.dropFirst(6) }
            let parts = core.split(separator: ".")
            if parts.count == 3 && parts[1] == "0" && parts[2] == "0" { return String(parts[0]) }
            return String(core)
        }
        return raw
    }

    nonisolated private static func numeric(_ value: String) -> Bool {
        let digits = value.split(separator: ".", omittingEmptySubsequences: false)
        return (1...6).contains(digits.count) && digits.allSatisfy {
            (1...6).contains($0.utf8.count) && $0.utf8.allSatisfy { (48...57).contains($0) }
        }
    }

    nonisolated private static func published(_ tool: ToolchainTool) async -> Set<String> {
        let values: [String]?
        if RuntimeFeeds.website(tool).isEmpty {
            values = try? await ReleaseFeeds.versions(tool)
        } else {
            values = try? await RuntimeFeeds.versions(tool)
        }
        return Set((values ?? []).filter(numeric))
    }

    func load(_ tool: ToolchainTool, force: Bool = false) async {
        let request = UUID()
        self.requestID = request
        self.tool = tool
        note = nil
        loading = true
        formulae = [:]
        installedPackages = []
        let address = RuntimeFeeds.website(tool)
        website = URL(string: address.isEmpty ? ReleaseFeeds.website(tool) : address)
        sourceName = tool == .java ? "Adoptium · OpenJDK · Oracle" : website?.host ?? ""
        let local = ToolchainCenter.shared
        if force { local.refresh() } else { local.loadIfNeeded() }
        hasBrew = DeploymentCLI.url(.brew) != nil
        hasMise = DeploymentCLI.url(.mise) != nil
        let cached = Self.cache[tool]
        official = cached?.releases ?? []
        let tags = Self.cachedTags[tool]
        mise = tags?.1 ?? [:]
        let reload = (hasBrew || hasMise) && (force || tags == nil || (tags?.0.timeIntervalSinceNow ?? 0) < -900)
        async let available = reload ? try? VersionPackages.releases(tool) : nil
        let names = DeploymentCenter.shared.catalog[tool] ?? []
        async let packages = hasBrew ? try? BrewVersions.read(tool, names: names) : []
        if force || cached == nil || (cached?.date.timeIntervalSinceNow ?? 0) < -900 {
            let live = await Self.published(tool)
            guard !Task.isCancelled, requestID == request else { return }
            if live.isEmpty {
                note = official.isEmpty
                    ? L10n.tr("官网暂时无法读取，以下仅显示本机和 Homebrew 版本。", "Publisher unavailable. Showing local and Homebrew versions only.")
                    : L10n.tr("官网刷新失败，显示上次读取的版本。", "Refresh failed. Showing cached releases.")
            } else {
                official = live
                Self.cache[tool] = Snapshot(date: Date(), releases: live)
            }
        }
        let (brew, index) = await (packages, available)
        guard !Task.isCancelled, requestID == request else { return }
        if let index, !index.isEmpty {
            mise = index
            Self.cachedTags[tool] = (Date(), index)
        } else if reload && note == nil {
            note = L10n.tr("mise 版本索引暂不可用，安装选项可能不完整。", "mise index unavailable. Some installation options may be missing.")
        }
        if brew == nil && note == nil {
            note = L10n.tr("Homebrew 版本读取失败，可重新刷新。", "Could not query Homebrew. Refresh to try again.")
        }
        for formula in brew ?? [] {
            for local in formula.installed {
                let base = String(local.version.prefix { $0 != "_" })
                installedPackages.insert(Self.version(base, for: tool))
            }
            guard !formula.disabled, let stable = formula.versions.stable else { continue }
            let version = Self.version(stable, for: tool)
            if Self.numeric(version), formulae[version] == nil || formula.name.contains("@") {
                formulae[version] = formula.name
            }
        }
        loading = false
    }

    func plan(_ version: String) -> VersionInstallPlan? {
        guard let tool, !loading, !packageInstalled(version), installed(version).isEmpty else { return nil }
        // Older interpreters don't expose the python3 command managed by this panel.
        if tool == .python && !version.hasPrefix("3.") { return nil }
        if let formula = formulae[version] {
            return VersionInstallPlan(title: "Homebrew",
                detail: L10n.tr("安装前会再次核对配方版本。Homebrew 会安装依赖，可能更新命令链接。不会迁移数据或重启服务。",
                                "The formula is rechecked before installation. Homebrew may install dependencies and relink commands. No service restart or data migration."),
                command: "brew install " + formula, route: .brew(formula))
        }
        guard official.contains(version), let tag = mise[version], hasMise || hasBrew else { return nil }
        let setup = hasMise ? "" : L10n.tr("本机缺少 mise。确认后将先通过 Homebrew 安装 mise。\n",
                                         "This will first install mise using Homebrew.\n")
        let target = tool.rawValue
        let command = (hasMise ? "" : "brew install mise\n") +
            "mise ls-remote " + target + "\nmise install " + target + "@" + tag
        return VersionInstallPlan(title: hasMise ? "mise" : "Homebrew + mise",
            detail: setup + L10n.tr("由 mise 核对精确版本，按需要下载插件和构建依赖。旧版可能不支持此 Mac，匹配失败会停止。安装后可另行切换默认版本。",
                             "mise checks for an exact version and may download plugins and build dependencies. Older versions may not support this Mac. No implicit version switch."),
            command: command, route: .mise(bootstrap: !hasMise, tag: tag))
    }

    func install(_ version: String) {
        guard let tool, let selection = plan(version) else { return }
        let center = DeploymentCenter.shared
        center.start(label: tool.title + " " + version) { id in
            try await VersionInstaller.install(tool, version: version, route: selection.route) { message in
                Task { @MainActor in center.append(message, job: id) }
            }
            let candidates = await ToolchainInventory.scan()
            if !candidates.contains(where: { $0.tool == tool && Self.version($0.version, for: tool) == version }) {
                DeveloperControl.shared.refresh()
                ToolchainCenter.shared.refresh()
                throw ToolchainProfile.Problem(L10n.tr("待核对：安装命令已完成，尚未找到同版本的可执行文件。请刷新核对软件包与实际版本，暂勿重复安装。",
                                               "Pending verification. Installation finished but the executable version differs. Refresh before reinstalling."))
            }
            return L10n.tr("已安装，可在已安装列表中切换默认版本。", "Installed. Choose a default from Installed.")
        }
    }

    fileprivate enum VersionInstaller {
        nonisolated static func install(_ tool: ToolchainTool, version: String, route: VersionInstallPlan.Route,
                                        progress: @escaping @Sendable (String) -> Void) async throws {
            let unavailable = ToolchainProfile.Problem(L10n.tr("安装渠道没有匹配的精确版本，已停止。请刷新或查看官网归档。",
                                                        "No matching release. Refresh or check the publisher archive."))
            try Task.checkCancellation()
            switch route {
            case .brew(let formula):
                let releases = try await BrewVersions.read(tool, names: [formula])
                guard let match = releases.first, !match.disabled,
                      let stable = match.versions.stable, VersionCatalog.version(stable, for: tool) == version else {
                    throw unavailable
                }
                guard !match.installed.contains(where: { $0.version == stable || $0.version.hasPrefix(stable + "_") })
                else { return }
                _ = try await DeploymentCLI.run(.brew, ["install", formula], progress: progress)
            case .mise(let bootstrap, let resolved):
                if bootstrap && DeploymentCLI.url(.mise) == nil {
                    _ = try await DeploymentCLI.run(.brew, ["install", "mise"], progress: progress)
                }
                try Task.checkCancellation()
                let versions = try await DeploymentCLI.run(.mise, ["ls-remote", tool.rawValue], timeout: 90)
                let available = Set(versions.split(whereSeparator: \.isWhitespace).map(String.init))
                guard available.contains(resolved),
                      (tool == .java ? VersionPackages.canonicalJava(resolved) == version : resolved == version) else {
                    throw unavailable
                }
                _ = try await DeploymentCLI.run(.mise, ["install", tool.rawValue + "@" + resolved], progress: progress)
            }
        }
    }
}
