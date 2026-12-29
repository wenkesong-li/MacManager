import AppKit
import MacCleanKit

public typealias AppearanceMode = WorkspaceAppearance

/// Applies the stored mode at launch and on picker changes. @MainActor
/// because `NSApp.appearance` is main-thread state; both call sites
/// (applicationDidFinishLaunching, SwiftUI onChange) are already on main.
/// Do NOT call from completion handlers (macOS 26 SIGTRAP, issue #58).
@MainActor
public enum AppearanceManager {
    public static let defaultsKey = ManagerTheme.appearanceKey

    public static var storedMode: AppearanceMode {
        let raw = UserDefaults.standard.string(forKey: defaultsKey) ?? ""
        // Default to Dark when the user hasn't chosen: the app is designed
        // dark-first, so it should open dark out of the box regardless of the
        // system setting. Picking "System" opts back into following the OS.
        return AppearanceMode(rawValue: raw) ?? .dark
    }

    public static func applyStored() {
        importTraySelection()
        apply(storedMode)
    }

    /// The monitor can remain open after the main process quits. Adopt a
    /// pending choice before the first window publishes its own defaults.
    static func importTraySelection(applyNow: Bool = true) {
        let shared = SharedAppState.defaults
        guard let choice = shared.dictionary(forKey: ManagerTheme.pendingTrayChoice),
              let palette = choice[ManagerTheme.key] as? String, let theme = ManagerTheme(rawValue: palette),
              let raw = choice[defaultsKey] as? String, let mode = AppearanceMode(rawValue: raw) else { return }
        shared.removeObject(forKey: ManagerTheme.pendingTrayChoice)
        UserDefaults.standard.set(palette, forKey: ManagerTheme.key)
        UserDefaults.standard.set(raw, forKey: defaultsKey)
        ManagerTheme.activate(theme)
        if applyNow { apply(mode) }
    }

    public static func apply(_ mode: AppearanceMode) {
        if NSApp.appearance?.name != mode.nsAppearance?.name { NSApp.appearance = mode.nsAppearance }
        publish(theme: .stored(), mode: mode)
    }

    static func publish(theme: ManagerTheme, mode: AppearanceMode? = nil) {
        ManagerTheme.activate(theme)
        let shared = SharedAppState.defaults
        let appearance = mode ?? storedMode
        let glass = UserDefaults.standard.object(forKey: ManagerTheme.materialKey) as? Double ?? ManagerTheme.defaultMaterial
        guard shared.object(forKey: ManagerTheme.materialKey) as? Double != glass ||
                shared.string(forKey: ManagerTheme.key) != theme.rawValue ||
                shared.string(forKey: defaultsKey) != appearance.rawValue else { return }
        shared.set(glass, forKey: ManagerTheme.materialKey)
        shared.set(theme.rawValue, forKey: ManagerTheme.key)
        shared.set(appearance.rawValue, forKey: defaultsKey)
        DistributedNotificationCenter.default().postNotificationName(
            ManagerTheme.changed, object: nil, userInfo: nil, deliverImmediately: true
        )
    }
}
