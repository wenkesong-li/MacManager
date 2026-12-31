import AppKit

/// MenuBarAgent can deliver two left mouse-ups with clickCount == 1.
/// Match presses on the same item only, using the user's double-click speed.
@MainActor
package final class StatusItemClicks {
    package enum Action {
        case single(CGPoint)
        case double
        case secondary
    }

    private static weak var pendingItem: StatusItemClicks?
    private var pending: Task<Void, Never>?
    private var firstClick: TimeInterval = 0
    private var ignoreRepeatsUntil: ContinuousClock.Instant?
    package var isPending: Bool { pending != nil }

    package init() {}

    package func cancel() {
        pending?.cancel()
        pending = nil
        if Self.pendingItem === self { Self.pendingItem = nil }
    }

    package func handle(_ event: NSEvent?, doubleClick: Bool = true,
                        perform: @escaping @MainActor (Action) -> Void) {
        if Self.pendingItem !== self { Self.pendingItem?.cancel() }
        let waiting = isPending
        cancel()
        let point = NSEvent.mouseLocation
        guard let event else { perform(.single(point)); return }
        // The remotely hosted button may forward a mouse-up without its modifiers.
        let flags = event.modifierFlags.union(NSEvent.modifierFlags)
        guard !flags.contains(.command) else { return } // ⌘-drag reorders items.
        if event.type == .rightMouseUp || event.type == .rightMouseDown || flags.contains(.control) {
            perform(.secondary)
            return
        }
        // Keyboard and accessibility activation must never change power state.
        guard event.type == .leftMouseUp || event.type == .leftMouseDown else {
            perform(.single(point))
            return
        }

        let interval = NSEvent.doubleClickInterval
        let now = ContinuousClock.now
        if let ignoreRepeatsUntil, now < ignoreRepeatsUntil { return }
        guard event.clickCount <= 2 else { return }
        guard doubleClick, flags.isDisjoint(with: [.option, .shift]) else {
            ignoreRepeatsUntil = now + .seconds(interval)
            perform(.single(point))
            return
        }
        let time = event.timestamp > 0 ? event.timestamp : ProcessInfo.processInfo.systemUptime
        if waiting, time >= firstClick, time - firstClick <= interval || event.clickCount == 2 {
            ignoreRepeatsUntil = now + .seconds(interval)
            perform(.double)
            return
        }

        firstClick = time
        Self.pendingItem = self
        pending = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(interval))
                // Don't put a panel underneath a second press still in flight.
                let deadline = ContinuousClock.now + .seconds(interval)
                while NSEvent.pressedMouseButtons & 1 != 0, ContinuousClock.now < deadline {
                    try await Task.sleep(for: .milliseconds(25))
                }
            } catch { return }
            guard let self, !Task.isCancelled else { return }
            self.cancel()
            guard NSEvent.pressedMouseButtons == 0, !NSEvent.modifierFlags.contains(.command) else { return }
            perform(.single(point))
        }
    }
}
