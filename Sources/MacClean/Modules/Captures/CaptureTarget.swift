import AppKit
import MacCleanKit
@preconcurrency import ScreenCaptureKit

/// Quartz and ScreenCaptureKit use top-left display points. Do not mix these
/// with AppKit screen coordinates, especially above or left of the main screen.
struct CaptureTarget {
    struct Window {
        let id: CGWindowID
        let pid: pid_t
        let frame: CGRect
        let app: String
        var isTransient = false
    }

    let display: CGDirectDisplayID
    var rect: CGRect?
    var window: Window?

    var followsWindow: Bool { window != nil }
    var isPartial: Bool { window != nil && window?.frame != rect }
    var label: String {
        if let window {
            return window.app + (isPartial ? L10n.tr(" · 窗口局部", " · Window crop") : L10n.tr(" · 跟随窗口", " · Follow window"))
        }
        return rect == nil ? L10n.tr("全屏", "Display") : L10n.tr("固定区域", "Fixed area")
    }

    mutating func adjust(_ box: CGRect) {
        rect = box
        if let window, !window.frame.contains(box) { self.window = nil }
    }

    // SCShareableContent does not promise z-order. Only use Quartz for the
    // front-to-back list of window IDs, never the potentially sensitive titles.
    @MainActor
    static func windows(_ content: SCShareableContent, on display: CGDirectDisplayID,
                        includeMenu: Bool = false, popover: NSPanel? = nil) -> [Window] {
        let allowed = Set(ManagerStatus.shared.captureWindows.map { CGWindowID($0.windowNumber) })
        let origin = CGDisplayBounds(display)
        let byID = Dictionary(content.windows.map { ($0.windowID, $0) }, uniquingKeysWith: { a, _ in a })
        let layers = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], 0) as? [[String: Any]] ?? []
        return layers.compactMap { info in
            guard let id = info[kCGWindowNumber as String] as? CGWindowID,
                  let win = byID[id], win.isOnScreen, let owner = win.owningApplication,
                  (win.windowLayer == 0 && (owner.processID != getpid() || allowed.contains(id))) ||
                  (includeMenu && win.windowLayer == NSWindow.Level.popUpMenu.rawValue) ||
                  (owner.processID == getpid() && Int(id) == popover?.windowNumber),
                  (info[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1 > 0,
                  win.frame.width >= 45, win.frame.height >= 30, origin.intersects(win.frame) else { return nil }
            return Window(id: id, pid: owner.processID,
                          frame: win.frame.offsetBy(dx: -origin.minX, dy: -origin.minY).integral,
                          app: owner.applicationName, isTransient: win.windowLayer != 0)
        }
    }
}

enum CaptureStyle {
    static let tintKey = "captures.selectionTint"
    static let inkKey = "captures.customInk"
    static let snapKey = "captures.snapWindows"
    static let blue = "#1684FF"
    static var snap: Bool { UserDefaults.standard.object(forKey: snapKey) as? Bool ?? true }
    static var tint: NSColor {
        CaptureSwatch(hex: UserDefaults.standard.string(forKey: tintKey) ?? blue)?.color ?? .systemBlue
    }
}

extension CaptureSwatch {
    init?(hex input: String) {
        var value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("#") { value.removeFirst() }
        if value.count == 3 { value = value.map { "\($0)\($0)" }.joined() }
        guard value.count == 6, value.allSatisfy(\.isHexDigit), let raw = Int(value, radix: 16) else { return nil }
        self.init(raw >> 16, (raw >> 8) & 255, raw & 255)
    }
}
