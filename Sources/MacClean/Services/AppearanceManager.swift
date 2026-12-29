import AppKit
import MacCleanKit

/// Light/Dark/System override for the whole app, stored in UserDefaults
/// under `AppearanceManager.defaultsKey`. `.system` clears the override so
/// the app follows the OS appearance again.
///
/// The standalone status helper receives the resolved preference keys
/// and follows the same choice, including system changes.
public enum AppearanceMode: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .system: L10n.tr("跟随系统", "System", "Системная")
        case .light: L10n.tr("浅色", "Light", "Светлая")
        case .dark: L10n.tr("深色", "Dark", "Тёмная")
        }
    }

    /// nil means "follow the system" (clears `NSApp.appearance`).
    public var nsAppearance: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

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
        apply(storedMode)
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
