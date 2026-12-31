import AppKit
import SwiftUI

/// The process that owns M also owns its floating window. The host forwards
/// the command when the optional login item is running, never the readings.
@MainActor @Observable
package final class PerformancePanel: NSObject {
    package static let shared = PerformancePanel()
    package private(set) var isVisible = false
    @ObservationIgnored private weak var owner: MenuStatusItem?
    private let isHelper = Bundle.main.bundleIdentifier == MCConstants.menuBundleIdentifier
    private static let request = Notification.Name(MCConstants.menuBundleIdentifier + ".panelRequest")
    private static let status = Notification.Name(MCConstants.menuBundleIdentifier + ".panelStatus")

    private override init() {
        super.init()
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(received(_:)),
            name: isHelper ? Self.request : Self.status, object: nil, suspensionBehavior: .deliverImmediately)
    }

    package var actionTitle: String {
        isVisible ? L10n.tr("取消置顶", "Unpin") : L10n.tr("钉在桌面", "Pin to desktop")
    }

    package var menuTitle: String {
        L10n.tr("性能浮窗", "Performance panel") + " · " + actionTitle
    }

    func attach(_ item: MenuStatusItem) {
        owner = item
        if isVisible { item.togglePinned() }
        else { update(false) }
    }

    func detach(_ item: MenuStatusItem) {
        guard owner === item else { return }
        // Retain the last pin state across a live handover of the M icon.
        owner = nil
    }

    func update(_ showing: Bool) {
        isVisible = showing
        if isHelper {
            DistributedNotificationCenter.default().postNotificationName(Self.status,
                object: showing ? "on" : "off", userInfo: nil, deliverImmediately: true)
        }
    }

    package func connectToHelper() {
        guard !isHelper, owner == nil else { return }
        DistributedNotificationCenter.default().postNotificationName(Self.request, object: isVisible ? "pin" : "query",
            userInfo: nil, deliverImmediately: true)
    }

    package func toggle() {
        if let owner { owner.togglePinned() }
        else if !isHelper {
            DistributedNotificationCenter.default().postNotificationName(Self.request, object: "toggle",
                userInfo: nil, deliverImmediately: true)
        }
    }

    @objc private func received(_ notification: Notification) {
        guard let value = notification.object as? String else { return }
        if isHelper, let owner {
            if value == "toggle" || (value == "pin" && !isVisible) { owner.togglePinned() }
            if value == "query" { update(isVisible) }
        } else if !isHelper, owner == nil, value == "on" || value == "off" {
            isVisible = value == "on"
        }
    }
}

/// Borderless panels need to become key for the shortcut editor's search field.
final class PinnedMenuWindow: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    func fit(height: CGFloat) {
        guard let area = (screen ?? NSScreen.main)?.visibleFrame.insetBy(dx: 6, dy: 6) else { return }
        var rect = frame
        rect.size.height = min(ceil(height), area.height)
        rect.origin.x = min(max(rect.minX, area.minX), area.maxX - rect.width)
        rect.origin.y = max(area.minY, min(frame.maxY, area.maxY) - rect.height)
        if frame != rect { setFrame(rect, display: true) }
    }
}

struct PanelDragArea: NSViewRepresentable {
    final class DragView: NSView {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
    }
    func makeNSView(context: Context) -> NSView { DragView() }
    func updateNSView(_ nsView: NSView, context: Context) {}
}
