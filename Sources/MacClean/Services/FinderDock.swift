import AppKit
import MacCleanKit
import Observation

/// The optional Dock tile belongs to a separate windowless app in this bundle.
/// No changes to com.apple.dock, persistent pins or additional login items.
@MainActor @Observable
final class FinderDock: NSObject {
    static let shared = FinderDock()
    private static let key = "finder.showDockEntry"
    private static let helperID = "com.wenkesongli.MacManager.browser"
    private let url = Bundle.main.bundleURL.appending(path: "Contents/Helpers/MacManagerBrowser.app")
    private var helper: NSRunningApplication?
    private var exiting = false
    private(set) var enabled = false
    private(set) var busy = false
    var error: String?

    private override init() {
        super.init()
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(terminated(_:)), name: NSWorkspace.didTerminateApplicationNotification, object: nil)
        center.addObserver(self, selector: #selector(willExit), name: NSWorkspace.willPowerOffNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(willExit), name: NSApplication.willTerminateNotification, object: nil)
    }

    func start() {
        if UserDefaults.standard.bool(forKey: Self.key) { setEnabled(true) }
    }

    func setEnabled(_ value: Bool) {
        guard !busy, value != enabled else { return }
        error = nil
        busy = true
        Task {
            defer { busy = false }
            if value {
                do {
                    let app = try await launch()
                    guard !app.isTerminated else { throw CocoaError(.executableNotLoadable) }
                    helper = app
                } catch {
                    self.error = L10n.tr("无法启动程序坞入口，请检查 Mac Manager 安装是否完整。",
                                         "Could not launch the Dock icon. Check your Mac Manager installation.")
                    return
                }
            } else if let app = helper, !app.isTerminated {
                app.terminate()
                for _ in 0..<25 where !app.isTerminated {
                    try? await Task.sleep(for: .milliseconds(80))
                }
                guard app.isTerminated else {
                    error = L10n.tr("程序坞入口未退出，请重试。", "The Dock app did not quit. Try again.")
                    return
                }
                helper = nil
            }
            enabled = value
            UserDefaults.standard.set(value, forKey: Self.key)
        }
    }

    private func launch() async throws -> NSRunningApplication {
        guard Bundle(url: url)?.bundleIdentifier == Self.helperID else {
            throw CocoaError(.fileNoSuchFile)
        }
        // Reopening an already running tile is a Dock click. Do not send
        // that event while starting the main app as a hidden login item.
        if let running = NSRunningApplication.runningApplications(withBundleIdentifier: Self.helperID)
            .first(where: { !$0.isTerminated && $0.bundleURL?.path == url.path }) {
            return running
        }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = false
        config.addsToRecentItems = false
        config.promptsUserIfNeeded = false
        config.allowsRunningApplicationSubstitution = false
        config.arguments = ["--host", String(ProcessInfo.processInfo.processIdentifier)]
        let app = try await NSWorkspace.shared.openApplication(at: url, configuration: config)
        guard app.bundleURL?.path == url.path else { throw CocoaError(.executableNotLoadable) }
        return app
    }

    @objc private func willExit() { exiting = true }

    @objc private func terminated(_ note: Notification) {
        guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              app == helper else { return }
        helper = nil
        enabled = false
        // Quitting just the Dock icon turns off the switch. At logout the
        // system may quit either process first, so retain the preference.
        if !exiting { UserDefaults.standard.set(false, forKey: Self.key) }
    }
}
