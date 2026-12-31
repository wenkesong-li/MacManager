import AppKit
import SwiftUI
import MacCleanKit

/// Apple can keep an NSHostingView mounted after minimization or close.
/// Track the actual host instead of assuming the app's key window is the host.
struct PerformanceVisibility: NSViewRepresentable {
    @Binding var visible: Bool

    final class Anchor: NSView {
        var update: ((Bool) -> Void)?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            let center = NotificationCenter.default
            center.removeObserver(self)
            if let window {
                for event in [NSWindow.didChangeOcclusionStateNotification, NSWindow.didMiniaturizeNotification,
                              NSWindow.didDeminiaturizeNotification, NSWindow.willCloseNotification] {
                    center.addObserver(self, selector: #selector(change(_:)), name: event, object: window)
                }
            }
            change(nil)
        }

        @objc private func change(_ event: Notification?) {
            let closing = event?.name == NSWindow.willCloseNotification
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                let showing = self.window.map { $0.isVisible && !$0.isMiniaturized && $0.occlusionState.contains(.visible) }
                self.update?(!closing && showing == true)
            }
        }
    }

    func makeNSView(context: Context) -> Anchor {
        let anchor = Anchor()
        anchor.update = { [binding = $visible] value in
            if binding.wrappedValue != value { binding.wrappedValue = value }
        }
        return anchor
    }

    func updateNSView(_ view: Anchor, context: Context) {}
}
