import AppKit
import SwiftUI

@MainActor
final class StatusPopoverPanel: NSPanel {
    static func present<Content: View>(width: CGFloat, at point: CGPoint = NSEvent.mouseLocation,
                                       @ViewBuilder content: (CGFloat) -> Content) -> StatusPopoverPanel? {
        // Status items on macOS 27 can be hosted remotely. Their button's
        // window can be missing or at (0,0), even for an item on screen.
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }) ?? NSScreen.main else { return nil }
        let bounds = screen.visibleFrame.insetBy(dx: 8, dy: 8)
        let centerX = point.y >= screen.visibleFrame.maxY - 4 ? point.x : bounds.maxX - width / 2
        let originX = max(bounds.minX, min(bounds.maxX - width, centerX - width / 2))
        let panel = StatusPopoverPanel(contentRect: CGRect(x: originX, y: bounds.maxY - 100, width: width, height: 100),
                               styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.isRestorable = false
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.identifier = CaptureManager.overlayID
        panel.collectionBehavior = [.fullScreenAuxiliary, .moveToActiveSpace, .transient]
        let root = content(bounds.height)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 19, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 19, style: .continuous)
                .strokeBorder(.primary.opacity(0.14)).allowsHitTesting(false))
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { [weak panel] height in
                panel?.resize(height, in: bounds)
            }
        let host = NSHostingView(rootView: root)
        host.sizingOptions = []
        panel.contentView = host
        panel.resize(host.fittingSize.height, in: bounds)
        panel.makeKeyAndOrderFront(nil)
        return panel
    }

    var onDismiss: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        ShortcutCenter.shared.handlePanelShortcut(event) || super.performKeyEquivalent(with: event)
    }
    override func keyDown(with event: NSEvent) {
        if !ShortcutCenter.shared.handlePanelShortcut(event) { super.keyDown(with: event) }
    }
    override func cancelOperation(_ sender: Any?) { orderOut(nil) }
    func resize(_ proposed: CGFloat, in area: CGRect) {
        guard proposed.isFinite, proposed > 0 else { return }
        let height = min(area.height, ceil(proposed))
        guard abs(height - frame.height) > 0.5 else { return }
        let rect = CGRect(x: frame.minX, y: area.maxY - height, width: frame.width, height: height)
        setFrame(rect, display: true)
    }
    override func resignKey() {
        super.resignKey()
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.isKeyWindow, self.attachedSheet == nil, self.isVisible else { return }
            self.orderOut(nil)
        }
    }
    override func orderOut(_ sender: Any?) {
        super.orderOut(sender)
        onDismiss?()
        onDismiss = nil
    }
}
