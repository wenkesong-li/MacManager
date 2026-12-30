import AppKit
import SwiftUI
import Observation
import os

/// Shared by the main app and the independently launched status monitor.
public enum WorkspaceAppearance: String, CaseIterable, Identifiable, Sendable {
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

/// A workspace determines navigation, artwork and materials. Light/dark
/// appearance is a separate system setting, never encoded in the theme.
package enum ManagerTheme: String, CaseIterable, Identifiable, Sendable {
    case glacier, polar, dawn

    package static let key = "workspaceTheme"
    package static let materialKey = "workspaceGlassOpacity"
    package static let defaultMaterial = 0.48
    package static let appearanceKey = "appearanceMode"
    package static let changed = Notification.Name(SharedAppState.suiteName + ".themeChanged")
    package static let pendingTrayChoice = "workspace.pendingTrayChoice"

    /// The status bar may use a different appearance than the workspace.
    @MainActor package static var trayAppearance: NSAppearance? {
        let raw = SharedAppState.defaults.string(forKey: appearanceKey) ?? ""
        return (WorkspaceAppearance(rawValue: raw) ?? .dark).nsAppearance
    }

    @MainActor static func selectFromTray(theme: Self, mode: WorkspaceAppearance) {
        let store = SharedAppState.defaults
        if Bundle.main.bundleIdentifier == MCConstants.menuBundleIdentifier {
            store.set([key: theme.rawValue, appearanceKey: mode.rawValue], forKey: pendingTrayChoice)
        } else {
            UserDefaults.standard.set(theme.rawValue, forKey: key)
            UserDefaults.standard.set(mode.rawValue, forKey: appearanceKey)
        }
        store.set(theme.rawValue, forKey: key)
        store.set(mode.rawValue, forKey: appearanceKey)
        activate(theme)
        if NSApp.appearance?.name != mode.nsAppearance?.name { NSApp.appearance = mode.nsAppearance }
        DistributedNotificationCenter.default().postNotificationName(
            changed, object: nil, userInfo: nil, deliverImmediately: true
        )
    }
    package var id: String { rawValue }

    package var title: String {
        switch self {
        case .glacier: L10n.tr("冰川", "Glacier", "Ледник")
        case .polar: L10n.tr("极夜", "Polar Night", "Полярная ночь")
        case .dawn: L10n.tr("晨曦", "Dawn", "Рассвет")
        }
    }

    package static func stored(in store: UserDefaults = .standard) -> Self {
        Self(rawValue: store.string(forKey: key) ?? "") ?? .polar
    }

    private static let palette = LivePalette()
    package static var current: Self { palette.value }
    @MainActor package static func activate(_ theme: Self) { palette.update(theme) }

    package var accent: Color {
        switch self {
        case .glacier: adaptive(0x103FA8, 0x87DDFF)
        case .polar: adaptive(0x5031AC, 0xCCBEFF)
        case .dawn: adaptive(0x91203E, 0xFFB2A7)
        }
    }

    /// These stops always carry white text, including in light mode.
    package var fill: Color {
        switch self {
        case .glacier: rgb(0x114FC4)
        case .polar: rgb(0x5D3CCC)
        case .dawn: rgb(0xB9274F)
        }
    }

    package var actionGradient: LinearGradient {
        let start: Color
        switch self {
        case .glacier: start = rgb(0x076BCB)
        case .polar: start = rgb(0x7750DE)
        case .dawn: start = rgb(0xC13F2B)
        }
        return LinearGradient(colors: [start, fill], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    package var panel: Color {
        switch self {
        case .glacier: adaptive(0xFBFDFF, 0x142A41)
        case .polar: adaptive(0xFDFCFF, 0x1A203D)
        case .dawn: adaptive(0xFFFCFA, 0x362332)
        }
    }

    package var canvas: Color {
        switch self {
        case .glacier: adaptive(0xE4F4FF, 0x081728)
        case .polar: adaptive(0xF1EFFF, 0x090E21)
        case .dawn: adaptive(0xFFF0E7, 0x221621)
        }
    }

    package var muted: Color {
        switch self {
        case .glacier: adaptive(0x354F67, 0xB1CADE)
        case .polar: adaptive(0x4C4762, 0xB8C3E2)
        case .dawn: adaptive(0x653746, 0xEAC4CF)
        }
    }

    package var spectrum: [Color] {
        switch self {
        case .glacier: [rgb(0x29D9FF), rgb(0x387BFF), rgb(0x5350EE)]
        case .polar: [rgb(0x69E2FF), rgb(0x9665FF), rgb(0xED8DF7)]
        case .dawn: [rgb(0xFFBB62), rgb(0xFF5F78), rgb(0xB477FE)]
        }
    }

    package var highlights: [Color] {
        switch self {
        case .glacier: [adaptive(0x71E7FF, 0x075E87), adaptive(0x719DFF, 0x194294), adaptive(0xA29CFF, 0x433281)]
        case .polar: [adaptive(0x78C5FF, 0x00568C), adaptive(0xA383FA, 0x4D2EB1), adaptive(0xFFACFC, 0x72259B)]
        case .dawn: [adaptive(0xFFAD66, 0x9B491D), adaptive(0xFF859D, 0x8E254A), adaptive(0xBC8FFF, 0x4F2E87)]
        }
    }

    private func rgb(_ n: Int) -> Color {
        Color(red: Double(n >> 16) / 255, green: Double(n >> 8 & 255) / 255, blue: Double(n & 255) / 255)
    }

    private func adaptive(_ day: Int, _ night: Int) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let n = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? night : day
            return NSColor(srgbRed: CGFloat(n >> 16) / 255, green: CGFloat(n >> 8 & 255) / 255,
                           blue: CGFloat(n & 255) / 255, alpha: 1)
        })
    }
}

/// Color values are also resolved from nonisolated draw code. Track reads
/// during SwiftUI rendering without replacing a tool's view identity.
private final class LivePalette: Observable, Sendable {
    private let registrar = ObservationRegistrar()
    private let storage = OSAllocatedUnfairLock(initialState: ManagerTheme.stored())

    var value: ManagerTheme {
        registrar.access(self, keyPath: \.value)
        return storage.withLock { $0 }
    }

    @MainActor func update(_ theme: ManagerTheme) {
        guard value != theme else { return }
        registrar.withMutation(of: self, keyPath: \.value) {
            storage.withLock { $0 = theme }
        }
    }
}
