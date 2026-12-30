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
        NSApp.applicationIconImage = browserIcon()
    }

    /// Mirror the two-panel glyph in the Finder menu. Keep the parent app's
    /// badge so the helper is distinguishable from the system Finder.
    private func browserIcon() -> NSImage {
        let badge = NSWorkspace.shared.icon(forFile: hostURL.path)
        guard let url = Bundle.main.url(forResource: "columns-2", withExtension: "svg"),
              let glyph = NSImage(contentsOf: url) else { return badge }
        return NSImage(size: NSSize(width: 512, height: 512), flipped: false) { _ in
            let tile = NSBezierPath(roundedRect: NSRect(x: 50, y: 50, width: 412, height: 412),
                                    xRadius: 98, yRadius: 98)
            NSGradient(starting: NSColor(srgbRed: 0.08, green: 0.75, blue: 0.79, alpha: 1),
                       ending: NSColor(srgbRed: 0.18, green: 0.29, blue: 0.77, alpha: 1))?
                .draw(in: tile, angle: -60)
            tile.lineWidth = 3
            NSColor.white.withAlphaComponent(0.34).setStroke()
            tile.stroke()
            if let context = NSGraphicsContext.current?.cgContext {
                // Tint the vector in an isolated layer at the Dock's actual
                // drawing scale instead of enlarging a 24 px raster image.
                let rect = NSRect(x: 96, y: 96, width: 320, height: 320)
                context.beginTransparencyLayer(auxiliaryInfo: nil)
                glyph.draw(in: rect)
                NSColor.white.setFill()
                rect.fill(using: .sourceIn)
                context.endTransparencyLayer()
            }
            badge.draw(in: NSRect(x: 298, y: 2, width: 210, height: 210))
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
