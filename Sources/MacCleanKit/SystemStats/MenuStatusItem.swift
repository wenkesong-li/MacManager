import AppKit
import SwiftUI

/// Both the quick menu and the optional login helper own the same type of
/// status item. The home screen reuses readings from the same process.
@MainActor
package final class MenuStatusItem: NSObject, NSPopoverDelegate {
    package let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let defaults = SharedAppState.defaults
    private var poll: Task<Void, Never>?
    private var singleClick: Task<Void, Never>?
    private var hover: Task<Void, Never>?
    private var tracking: NSTrackingArea?
    private var panel: NSPanel?
    private var latest = StatusPreview()
    private let dashboard = NSPopover()
    package var onLeftClick: ((NSStatusBarButton) -> Void)?
    package var onRightClick: ((NSStatusBarButton) -> Void)?
    package var openModule: ((String?) -> Void)?
    private var hoverEnabled: Bool { defaults.object(forKey: MenuReadout.hoverKey) as? Bool ?? true }
    private var choice: String { defaults.string(forKey: MenuBarMetric.defaultsKey) ?? MenuReadout.standard }
    package enum TrashAction { case review, empty }
    package var onTrashAction: (TrashAction) -> Void = { _ in }
    package var allowsPreview: () -> Bool = { true }

    package init(autosaveName: String) {
        super.init()
        item.autosaveName = autosaveName
        guard let button = item.button else { return }
        let image = Bundle.main.url(forResource: "mark", withExtension: "svg").flatMap { NSImage(contentsOf: $0) }
            ?? NSImage(systemSymbolName: "macwindow", accessibilityDescription: MCConstants.appName)
        image?.isTemplate = true
        image?.size = NSSize(width: 18, height: 18)
        button.image = image
        button.imagePosition = .imageOnly
        button.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        button.setAccessibilityLabel(MCConstants.appName)
        button.target = self
        button.action = #selector(clicked(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        button.setAccessibilityHelp(L10n.tr("单击查看系统状态，双击打开主窗口，右键打开功能列表。",
                                            "Click for system status, double-click for the main window, right-click for tools."))
        dashboard.delegate = self
        dashboard.animates = false
        dashboard.behavior = .transient
        let area = NSTrackingArea(rect: .zero, options: [.activeAlways, .inVisibleRect, .mouseEnteredAndExited],
                                  owner: self, userInfo: nil)
        button.addTrackingArea(area)
        tracking = area
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(readoutChanged(_:)),
            name: MenuReadout.changed, object: nil, suspensionBehavior: .deliverImmediately)
    }

    @objc private func readoutChanged(_ notification: Notification) {
        // Only read the local preference. Never accept values from the notification.
        render()
        if latest.stats == nil && choice != MenuReadout.standard {
            Task { [weak self] in
                let reading = await LiveSystemStats.shared.read()
                guard let self, self.poll != nil else { return }
                self.latest.stats = reading.stats
                self.latest.speed = reading.network
                self.render()
            }
        }
    }

    @objc private func clicked(_ button: NSStatusBarButton) {
        let event = NSApp.currentEvent
        let secondary = event?.type == .rightMouseUp || event?.type == .rightMouseDown ||
            event?.modifierFlags.contains(.control) == true
        dismissPreview()
        let pending = singleClick != nil
        singleClick?.cancel()
        singleClick = nil
        if secondary {
            dashboard.performClose(nil)
            onRightClick?(button)
            return
        }
        if event?.type == .keyDown || event?.type == .keyUp {
            showDashboard(button)
            return
        }
        // A status item action may be forwarded without the original mouse-up.
        // Match two primary actions even if AppKit resets the click count.
        let mouse = event?.type == .leftMouseDown || event?.type == .leftMouseUp
        if pending || (mouse && event?.clickCount == 2) {
            dashboard.performClose(nil)
            // Leave button tracking and dismiss the transient popover before
            // activating a window, or AppKit can restore the previous app.
            DispatchQueue.main.async { [weak self] in self?.openModule?(nil) }
            return
        }
        singleClick = Task { [weak self, weak button] in
            do { try await Task.sleep(for: .seconds(NSEvent.doubleClickInterval)) } catch { return }
            // Double-click timing is measured between presses. Never display
            // the single-click popover under a second press still in flight.
            while NSEvent.pressedMouseButtons & 1 != 0 {
                do { try await Task.sleep(for: .milliseconds(16)) } catch { return }
            }
            guard !Task.isCancelled, let self, let button else { return }
            self.singleClick = nil
            self.showDashboard(button)
        }
    }

    private func showDashboard(_ button: NSStatusBarButton) {
        if let onLeftClick {
            onLeftClick(button)
        } else if dashboard.isShown {
            dashboard.performClose(nil)
        } else {
            dashboard.contentViewController = NSHostingController(rootView: dashboardContent)
            dashboard.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            // An icon-only status item with hover off may have no previous sample.
            Task { [weak self] in
                let reading = await LiveSystemStats.shared.read()
                guard let self, self.dashboard.isShown else { return }
                self.latest.stats = reading.stats
                self.latest.speed = reading.network
                self.render()
            }
        }
    }

    private var dashboardContent: StatusPreview {
        var content = latest
        content.openModule = { [weak self] id in
            self?.dashboard.performClose(nil)
            self?.openModule?(id)
        }
        return content
    }

    package func popoverWillShow(_ notification: Notification) {
        LocalTrashStatus.shared.beginObserving()
    }

    package func popoverDidClose(_ notification: Notification) {
        LocalTrashStatus.shared.endObserving()
        dashboard.contentViewController = nil
    }

    package func start(onSample: ((SystemStatsCollector.SystemStats?, NetworkSpeedMonitor.NetworkSpeed?) -> Void)? = nil) {
        guard poll == nil else { return }
        latest.onTrashAction = { [weak self] action in
            self?.dismissPreview()
            self?.dashboard.performClose(nil)
            self?.onTrashAction(action)
        }
        poll = Task { [weak self] in
            var tick = 0
            while !Task.isCancelled {
                guard let self else { return }
                if !self.hoverEnabled { self.dismissPreview() }
                if onSample != nil || self.dashboard.isShown || self.choice != MenuReadout.standard || self.hoverEnabled {
                    let reading = await LiveSystemStats.shared.read()
                    self.latest.stats = reading.stats
                    self.latest.speed = reading.network
                    guard !Task.isCancelled else { return }
                    onSample?(self.latest.stats, self.latest.speed)
                }
                self.render()
                // CPU load and transfer rates need two samples to form a live interval.
                tick += 1
                try? await Task.sleep(for: .seconds(tick == 1 ? 1 : 3))
            }
        }
    }

    private func render() {
        guard let button = item.button else { return }
        let label = latest.stats.flatMap { MenuReadout.text(choice, stats: $0, network: latest.speed) } ?? ""
        if button.title != label {
            button.title = label
            button.imagePosition = label.isEmpty ? .imageOnly : .imageLeading
            button.setAccessibilityLabel(label.isEmpty ? MCConstants.appName : "\(MCConstants.appName)  \(label)")
        }
        // Reading changes are observed in place. Replacing the hosting root
        // on every sample would interrupt a drag or steal focus from search.
    }

    @objc(mouseEntered:) private func entered(_ event: NSEvent) {
        guard hoverEnabled, singleClick == nil, !dashboard.isShown, allowsPreview() else { return }
        hover?.cancel()
        guard panel == nil else { return }
        hover = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(260)) } catch { return }
            guard let self, self.singleClick == nil, self.hoverEnabled, !self.dashboard.isShown, self.allowsPreview(), NSEvent.pressedMouseButtons == 0,
                  !NSEvent.modifierFlags.contains(.command), let button = self.item.button,
                  let window = button.window, !button.isHighlighted else { return }
            let anchor = window.convertToScreen(button.convert(button.bounds, to: nil))
            let pointer = NSEvent.mouseLocation
            guard let screen = NSScreen.screens.first(where: { $0.frame.contains(pointer) }) else { return }
            let size = StatusPreview.size
            let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                                styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
            panel.isReleasedWhenClosed = false
            panel.level = .popUpMenu
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
            panel.hidesOnDeactivate = false
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = true
            let content = PreviewHost(rootView: self.latest)
            content.addTrackingArea(NSTrackingArea(rect: .zero,
                options: [.activeAlways, .inVisibleRect, .mouseEnteredAndExited], owner: self, userInfo: nil))
            panel.contentView = content
            let bounds = screen.visibleFrame.insetBy(dx: 8, dy: 6)
            let center = anchor.contains(pointer) ? anchor.midX : pointer.x
            let x = min(max(center - size.width / 2, bounds.minX), bounds.maxX - size.width)
            let top = anchor.contains(pointer) ? min(bounds.maxY, anchor.minY - 6) : bounds.maxY
            panel.setFrameTopLeftPoint(NSPoint(x: x.rounded(), y: top))
            LocalTrashStatus.shared.beginObserving()
            self.panel = panel
            panel.orderFrontRegardless()
        }
    }

    @objc(mouseExited:) private func exited(_ event: NSEvent) {
        hover?.cancel()
        guard panel != nil else { return }
        // Leave enough time to cross the gap between the status item and the panel.
        hover = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(280)) } catch { return }
            guard let self, let panel = self.panel else { return }
            let point = NSEvent.mouseLocation
            if panel.frame.contains(point) { return }
            if let button = self.item.button, let window = button.window,
               window.convertToScreen(button.convert(button.bounds, to: nil)).contains(point) { return }
            self.dismissPreview()
        }
    }

    package func dismissPreview() {
        hover?.cancel()
        hover = nil
        guard let panel else { return }
        self.panel = nil
        panel.orderOut(nil)
        LocalTrashStatus.shared.endObserving()
    }

    package func remove() {
        DistributedNotificationCenter.default().removeObserver(self, name: MenuReadout.changed, object: nil)
        singleClick?.cancel()
        singleClick = nil
        poll?.cancel()
        poll = nil
        dismissPreview()
        dashboard.performClose(nil)
        if let tracking { item.button?.removeTrackingArea(tracking) }
        NSStatusBar.system.removeStatusItem(item)
    }
}

private final class PreviewHost: NSHostingView<StatusPreview> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor @Observable
private final class StatusReading {
    var stats: SystemStatsCollector.SystemStats?
    var speed: NetworkSpeedMonitor.NetworkSpeed?
}

private struct StatusPreview: View {
    static let size = NSSize(width: 332, height: 292)
    var onTrashAction: (MenuStatusItem.TrashAction) -> Void = { _ in }
    var openModule: ((String?) -> Void)?
    private let reading = StatusReading()
    var stats: SystemStatsCollector.SystemStats? {
        get { reading.stats }
        nonmutating set { reading.stats = newValue }
    }
    var speed: NetworkSpeedMonitor.NetworkSpeed? {
        get { reading.speed }
        nonmutating set { reading.speed = newValue }
    }
    @AppStorage(MenuQuickTools.key, store: SharedAppState.defaults) private var tools = MenuQuickTools.defaults
    @State private var editing = false

    var body: some View {
        Group {
            if editing {
                MenuToolEditor { editing = false }
            } else {
                summary
            }
        }
        .font(.system(size: 12, weight: .medium)).monospacedDigit()
        .padding(16)
        .frame(width: Self.size.width, height: openModule == nil ? Self.size.height :
            (editing || MenuQuickTools.items(tools).count > 4 ? 504 : 442))
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 17))
        .overlay(RoundedRectangle(cornerRadius: 17).strokeBorder(.primary.opacity(0.12)).allowsHitTesting(false))
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Label(MCConstants.appName, systemImage: "waveform.path.ecg").font(.headline)
                Spacer()
                if let level = stats?.batteryLevel {
                    Image(systemName: stats?.batteryIsCharging == true ? "battery.100.bolt" : "battery.75")
                    Text(level, format: .percent.precision(.fractionLength(0)))
                }
            }
            if let stats {
                line("CPU", "cpu", stats.cpuUsage, .blue,
                     stats.gpuUsage.map { "GPU \($0.formatted(.percent.precision(.fractionLength(0))))" })
                line(L10n.tr("内存", "Memory"), "memorychip", stats.memoryPressure, .purple,
                     "\(FileSizeFormatter.format(stats.memoryUsed)) / \(FileSizeFormatter.format(stats.memoryTotal))")
                let disk = DiskUsage(total: stats.diskTotal, free: stats.diskFree)
                line(L10n.tr("磁盘", "Disk"), "internaldrive", disk.usedFraction, .teal,
                     L10n.tr("\(FileSizeFormatter.format(disk.free)) 可用", "\(FileSizeFormatter.format(disk.free)) free"))
                HStack(spacing: 6) {
                    Image(systemName: "arrow.down.circle.fill").foregroundStyle(.blue)
                    Text(speed?.formattedIn ?? "—")
                    Spacer()
                    Image(systemName: "arrow.up.circle.fill").foregroundStyle(.teal)
                    Text(speed?.formattedOut ?? "—")
                }
            } else {
                ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Divider()
            LocalTrashRow(onTrashAction: onTrashAction)
            if let openModule {
                MenuShortcutShelf(edit: { editing = true }, open: { openModule($0) })
                Button { openModule(nil) } label: {
                    HStack(spacing: 6) {
                        Text(L10n.tr("打开 Mac Manager", "Open Mac Manager"))
                        Image(systemName: "arrow.up.right")
                    }
                    .fontWeight(.semibold).foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 33)
                    .background(Color.indigo.gradient, in: RoundedRectangle(cornerRadius: 10))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func line(_ label: String, _ symbol: String, _ usage: Double, _ tint: Color, _ detail: String?) -> some View {
        VStack(spacing: 5) {
            HStack(spacing: 6) {
                Image(systemName: symbol).foregroundStyle(tint).frame(width: 16)
                Text(label)
                Text(usage, format: .percent.precision(.fractionLength(0))).fontWeight(.semibold)
                Spacer(minLength: 2)
                if let detail { Text(detail).foregroundStyle(.secondary).font(.caption).lineLimit(1).minimumScaleFactor(0.8) }
            }
            ProgressView(value: min(max(usage, 0), 1)).progressViewStyle(.linear).tint(tint)
        }
    }
}
