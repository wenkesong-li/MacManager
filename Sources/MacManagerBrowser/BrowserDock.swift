import AppKit
import UniformTypeIdentifiers

/// A Dock launcher only. File access always stays in the containing app.
@main @MainActor
final class BrowserDock: NSObject, NSApplicationDelegate {
    private let hostURL = Bundle.main.bundleURL.deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
    private var host: NSRunningApplication?

    static func main() {
        let app = NSApplication.shared
        let delegate = BrowserDock()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard hostURL.pathExtension == "app", Bundle(url: hostURL)?.executableURL?.lastPathComponent == "MacManager" else {
            NSApp.terminate(nil)
            return
        }
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(hostDidQuit(_:)),
            name: NSWorkspace.didTerminateApplicationNotification, object: nil)
        let args = CommandLine.arguments
        if let index = args.firstIndex(of: "--host") {
            // The host requested a silent launch, even if it vanished before
            // we started. Never open a window as a side effect of login.
            guard let arg = args.dropFirst(index + 1).first, let pid = pid_t(arg),
                  let app = NSRunningApplication(processIdentifier: pid),
                  app.bundleURL?.path == hostURL.path, !app.isTerminated else {
                NSApp.terminate(nil)
                return
            }
            host = app
        } else {
            // A user can manually keep the tile in the Dock, then open it
            // when Mac Manager is not running.
            openBrowser()
        }
        let folder = NSWorkspace.shared.icon(for: .folder)
        let badge = NSWorkspace.shared.icon(forFile: hostURL.path)
        NSApp.applicationIconImage = NSImage(size: NSSize(width: 512, height: 512), flipped: false) { rect in
            folder.draw(in: rect)
            badge.draw(in: NSRect(x: 262, y: 6, width: 245, height: 245))
            return true
        }
    }

    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        openBrowser()
        return false
    }

    private func openBrowser() {
        guard host?.isTerminated != true, let route = URL(string: "macmanager://module/file-browser") else { return }
        Task {
            let config = NSWorkspace.OpenConfiguration()
            config.allowsRunningApplicationSubstitution = false
            config.addsToRecentItems = false
            do {
                let app = try await NSWorkspace.shared.open([route], withApplicationAt: hostURL, configuration: config)
                guard app.bundleURL?.path == hostURL.path, !app.isTerminated else { throw CocoaError(.fileNoSuchFile) }
                if host == nil {
                    guard let id = app.bundleIdentifier, UserDefaults(suiteName: id)?.bool(forKey: "finder.showDockEntry") == true else {
                        NSApp.terminate(nil)
                        return
                    }
                    host = app
                }
            } catch {
                NSSound.beep()
                if host == nil { NSApp.terminate(nil) }
            }
        }
    }

    @objc private func hostDidQuit(_ note: Notification) {
        if let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication, app == host {
            NSApp.terminate(nil)
        }
    }
}
