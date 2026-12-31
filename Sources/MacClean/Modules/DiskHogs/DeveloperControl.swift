import AppKit
import Observation
import MacCleanKit

/// Shared by the in-app service list and the optional menu bar icon.
@MainActor @Observable
final class DeveloperControl {
    static let shared = DeveloperControl()
    enum Action: Equatable {
        case start, stop, restart, enableLogin, disableLogin

        var title: String {
            switch self {
            case .start: L10n.tr("启动", "Start")
            case .stop: L10n.tr("停止", "Stop")
            case .restart: L10n.tr("重启", "Restart")
            case .enableLogin: L10n.tr("开启登录自启", "Enable at login")
            case .disableLogin: L10n.tr("关闭登录自启", "Disable at login")
            }
        }

        var local: LocalDeveloperServices.Action {
            switch self {
            case .start: .start
            case .stop: .stop
            case .restart: .restart
            case .enableLogin: .enableLogin
            case .disableLogin: .disableLogin
            }
        }

        var brew: DeveloperServices.Action {
            switch self {
            case .start: .start
            case .stop: .stop
            case .restart: .restart
            case .enableLogin: .enableAutoStart
            case .disableLogin: .disableAutoStart
            }
        }
    }

    struct State {
        let running, autoStart, canStart, canStop, canRestart, canToggleLogin: Bool
        let status: String
        let reason: String?

        func allows(_ action: Action) -> Bool {
            switch action {
            case .start: canStart
            case .stop: canStop
            case .restart: canRestart
            case .enableLogin: canToggleLogin && !autoStart
            case .disableLogin: canToggleLogin && autoStart
            }
        }
    }

    private(set) var runtimes: [DeveloperRuntime] = []
    private(set) var tools: [DeveloperRuntime] = []
    private(set) var services: [String: DeveloperServices.Service] = [:]
    private(set) var scanning = false
    private(set) var busy = false
    private(set) var awaitingConfirmation = false
    var working: Bool { busy && !awaitingConfirmation }
    var message: String?
    private let local = LocalDeveloperServices.shared

    private static let approvalsKey = "developer.startApprovals.v1"
    private(set) var approvedStarts: [String: String] {
        didSet { UserDefaults.standard.set(approvedStarts, forKey: Self.approvalsKey) }
    }

    private init() {
        approvedStarts = UserDefaults.standard.dictionary(forKey: Self.approvalsKey) as? [String: String] ?? [:]
    }

    func forgetStart(_ item: DeveloperRuntime) { approvedStarts[item.id] = nil }
    func forgetAllStarts() { approvedStarts.removeAll() }

    func refresh() {
        guard !scanning, !busy else { return }
        scanning = true
        DeveloperLaunchers.shared.refresh()
        let folders = (UserDefaults.standard.stringArray(forKey: "developerRuntimeFolders") ?? [])
            .map { URL(fileURLWithPath: $0, isDirectory: true) }
        Task {
            let items = await DeveloperInventory.quickRuntimes(folders: folders)
            await local.refreshAvailability(for: items)
            do {
                let rows = try await DeveloperServices.scan(items)
                services = Dictionary(rows.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            } catch {
                services = [:]
                message = error.localizedDescription
            }
            runtimes = items.filter { $0.isService || services[$0.id] != nil }
            tools = items.filter { !$0.isService && services[$0.id] == nil }
            scanning = false
        }
    }

    func control(for item: DeveloperRuntime) -> State {
        if let brew = services[item.id] {
            let ok = brew.lock == nil
            return State(running: brew.running, autoStart: brew.autoStart, canStart: ok && !brew.running,
                         canStop: ok && brew.running, canRestart: ok && brew.running, canToggleLogin: ok,
                         status: brew.status, reason: brew.lock)
        }
        let state = local.status(for: item)
        let status = state.managed ? L10n.tr("托管中", "Managed")
            : state.running ? L10n.tr("外部运行中", "External") : L10n.tr("未运行", "Stopped")
        return State(running: state.running, autoStart: state.loginEnabled, canStart: state.canStart,
                     canStop: state.canStop, canRestart: state.canRestart,
                     canToggleLogin: !state.busy && (state.loginEnabled || state.canEnableLogin),
                     status: status, reason: state.reason)
    }

    func changeSettings(for item: DeveloperRuntime, edit: () async throws -> String) async throws -> String {
        guard !scanning, !busy, !ManagedUpgradeCenter.shared.busy, !AppOperationActivity.shared.isBusy,
              !AppOperationActivity.shared.isPreparingUpdate,
              runtimes.contains(where: { $0.id == item.id && $0.version == item.version }),
              services[item.id] == nil else { throw LocalServicePorts.Problem.busy }
        busy = true
        defer { busy = false; refresh() }
        let result = try await edit()
        message = result
        return result
    }

    func request(_ action: Action, for item: DeveloperRuntime, restoreMenu: (() -> Void)? = nil) {
        guard !busy, !scanning, !ManagedUpgradeCenter.shared.busy,
              !AppOperationActivity.shared.isPreparingUpdate, !AppOperationActivity.shared.isBusy,
              let current = runtimes.first(where: { $0.id == item.id }),
              current.version == item.version, current.executable == item.executable,
              control(for: current).allows(action) else {
            message = L10n.tr("状态已变化或有任务执行中，请刷新后重试。", "Busy or state changed. Refresh and retry.")
            restoreMenu?()
            return
        }
        let brew = services[current.id]
        if brew == nil && action == .enableLogin && !LaunchAtLoginManager.shared.refreshStatus() {
            message = L10n.tr("请先在设置中开启 Mac Manager 的「登录时启动」。",
                              "First enable Launch at login for Mac Manager in Settings.")
            restoreMenu?()
            return
        }

        // Claim the request before returning to the event loop. A second click
        // from either the status item or the main window cannot start a task.
        busy = true
        let owner = restoreMenu == nil ? NSApp.keyWindow : nil
        let originalPID = local.managedPID(for: current)
        let revision = local.revision
        Task {
            let shouldRefresh = await confirmAndRun(
                action, item: current, brew: brew, originalPID: originalPID, owner: owner, restoreMenu: restoreMenu
            )
            local.discardConfirmation(for: current)
            busy = false
            if shouldRefresh || revision != local.revision { refresh() }
        }
    }

    // Cancelling a confirmation should not start a new environment scan.
    private func confirmAndRun(_ action: Action, item current: DeveloperRuntime,
                               brew: DeveloperServices.Service?, originalPID: pid_t?,
                               owner: NSWindow?, restoreMenu: (() -> Void)?) async -> Bool {
        let details: LocalDeveloperServices.LaunchDetails
        let note: String
        if let brew {
            switch action {
            case .enableLogin:
                note = L10n.tr("同时启动服务，临时运行的服务将重启。", "This also starts the service. A temporary instance will restart.")
            case .disableLogin:
                note = L10n.tr("同时停止该服务。", "This also stops the service.")
            default:
                note = L10n.tr("保留当前登录自启设置。", "The login setting will be kept.")
            }
            details = .init(path: brew.path)
        } else {
            if action == .stop || action == .disableLogin {
                details = .init(path: current.root.path)
            } else if let description = await local.launchDescription(for: current) {
                details = description
            } else {
                message = local.lastMessage
                restoreMenu?()
                return true
            }
            switch action {
            case .enableLogin: note = L10n.tr("下次登录时由 Mac Manager 启动。", "Mac Manager will launch this service at next login.")
            case .disableLogin: note = L10n.tr("当前运行状态不变。", "Current processes will be left as they are.")
            case .stop: note = L10n.tr("只停止 Mac Manager 启动的进程。", "Only the process started by Mac Manager will stop.")
            default: note = L10n.tr("退出 Mac Manager 时停止托管进程。", "The managed process stops when Mac Manager quits.")
            }
        }
        // Only explicit starts of the same, freshly verified local installation are reusable.
        let key = action == .start && brew == nil ? local.confirmationIdentity(for: current) : nil
        let remembered = key.map { approvedStarts[current.id] == $0 } ?? false
        if action == .start, !remembered, approvedStarts[current.id] != nil { forgetStart(current) }
        let response: ServiceConfirmation.Response
        if remembered {
            response = .once
        } else {
            awaitingConfirmation = true
            response = await ServiceConfirmation.show(current, action: action, details: details, note: note,
                                                      formula: brew?.formula, canRemember: key != nil, owner: owner)
            awaitingConfirmation = false
        }
        restoreMenu?()
        guard response != .cancel, !Task.isCancelled else { return false }

        // The rest of the app remained responsive while the panel was open.
        // Reject a changed action target and keep the independent launch-time
        // verification in both the Homebrew and local service paths.
        guard !ManagedUpgradeCenter.shared.busy, !AppOperationActivity.shared.isPreparingUpdate,
              !AppOperationActivity.shared.isBusy, services[current.id] == brew,
              local.managedPID(for: current) == originalPID,
              control(for: current).allows(action) else {
            message = L10n.tr("状态已变化或有任务执行中，请刷新后重试。", "Busy or state changed. Refresh and retry.")
            return true
        }
        message = action.title + " · " + current.name + "…"
        if let brew {
            do {
                let token = try await AppOperationActivity.shared.begin()
                defer { AppOperationActivity.shared.end(token) }
                message = try await DeveloperServices.perform(action.brew, service: brew)
            } catch {
                message = error.localizedDescription
            }
        } else {
            message = await local.perform(action.local, for: current)
            if let key {
                let ready = local.isManaging(current) &&
                    (!["Nacos", "MinIO"].contains(current.name) || local.consoleURL(for: current) != nil)
                if ready && response == .remember { approvedStarts[current.id] = key }
                if !ready && remembered { forgetStart(current) }
            }
        }
        return true
    }
}
