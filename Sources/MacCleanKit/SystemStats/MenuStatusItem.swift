import AppKit
import SwiftUI

/// Both the quick menu and the optional login helper own the same type of
/// status item. The home screen reuses readings from the same process.
@MainActor
package final class MenuStatusItem: NSObject, NSPopoverDelegate, NSWindowDelegate {
    package let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let defaults = SharedAppState.defaults
    private var started = false
    private var onSample: ((SystemStatsCollector.SystemStats?, NetworkSpeedMonitor.NetworkSpeed?) -> Void)?
    private var poll: Task<Void, Never>?
    private var singleClick: Task<Void, Never>?
    private var hover: Task<Void, Never>?
    private var tracking: NSTrackingArea?
    private var panel: NSPanel?
    private var pinned: PinnedMenuWindow?
    private var collectingProcesses = false
    private var editingTools = false
    private let latest = StatusReading()
    package var extraDetails: ((@escaping (String?) -> Void) -> AnyView)?
    package var onQuit: (() -> Void)?
    private let dashboard = NSPopover()
    package var onRightClick: ((NSStatusBarButton) -> Void)?
    package var openModule: ((String?) -> Void)?
    private var hoverEnabled: Bool { defaults.object(forKey: MenuReadout.hoverKey) as? Bool ?? true }
    private var choice: String { defaults.string(forKey: MenuBarMetric.defaultsKey) ?? MenuReadout.standard }
    package enum TrashAction { case review, empty }
    package var onTrashAction: (TrashAction) -> Void = { _ in }

    package init(autosaveName: String) {
        super.init()
        item.autosaveName = autosaveName
        guard let button = item.button else { return }
        let image = ManagerMark.template.copy() as? NSImage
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
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(appearanceChanged(_:)),
            name: ManagerTheme.changed, object: nil, suspensionBehavior: .deliverImmediately)
    }

    @objc private func appearanceChanged(_ notification: Notification) {
        // Never let a status item's wallpaper-dependent appearance override the user's choice.
        let appearance = ManagerTheme.trayAppearance
        dashboard.appearance = appearance
        panel?.appearance = appearance
        pinned?.appearance = appearance
        dashboard.contentViewController?.view.appearance = appearance
    }

    @objc private func readoutChanged(_ notification: Notification) {
        // Only read the local preference. Never accept values from the notification.
        render()
        updatePolling()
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
        if let pinned {
            latest.compact = false
            pinned.orderFrontRegardless()
        } else if dashboard.isShown {
            dashboard.performClose(nil)
        } else {
            dashboard.appearance = ManagerTheme.trayAppearance
            var content = content(for: .click)
            if let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? button.window?.screen {
                content.availableHeight = max(340, screen.visibleFrame.height - 36)
            }
            dashboard.contentViewController = NSHostingController(rootView: content)
            dashboard.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
    }

    private func content(for mode: StatusPreview.Mode) -> StatusPreview {
        var content = StatusPreview(mode: mode, reading: latest)
        content.onTrashAction = { [weak self] action in
            self?.dismissPreview()
            self?.dashboard.performClose(nil)
            self?.onTrashAction(action)
        }
        content.togglePin = { [weak self] in self?.togglePinned() }
        if mode != .hover {
            content.openModule = { [weak self] id in
                self?.dashboard.performClose(nil)
                self?.openModule?(id)
            }
            content.editingChanged = { [weak self] editing in
                self?.editingTools = editing
                self?.updatePolling()
            }
            content.extraDetails = extraDetails
            content.onQuit = onQuit
        }
        return content
    }

    func togglePinned() {
        guard started else { return }
        if let pinned {
            pinned.close()
            return
        }
        singleClick?.cancel()
        singleClick = nil
        let origin = dashboard.contentViewController?.view.window?.frame ?? panel?.frame
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) }
            ?? item.button?.window?.screen ?? NSScreen.main
        guard let area = screen?.visibleFrame else { return }

        let height = min(536, area.height - 12)
        let width = StatusPreview.size.width
        let frame = NSRect(x: origin?.minX ?? (area.maxX - width - 20),
                           y: (origin?.maxY ?? (area.maxY - 24)) - height, width: width, height: height)
        let window = PinnedMenuWindow(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                                      backing: .buffered, defer: false)
        window.title = L10n.tr("性能浮窗", "Performance panel")
        window.appearance = ManagerTheme.trayAppearance
        window.isOpaque = false
        window.backgroundColor = .clear
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        window.hasShadow = true
        window.delegate = self
        window.setFrameAutosaveName("MacManager.PinnedOverview.v1")
        window.fit(height: height)
        pinned = window
        LocalTrashStatus.shared.beginObserving()
        PerformancePanel.shared.update(true)
        latest.limit = (window.screen?.visibleFrame.height ?? area.height) - 12
        var view = content(for: .pinned)
        view.resized = { [weak window] height in
            DispatchQueue.main.async { [weak window] in window?.fit(height: height) }
        }
        let host = PreviewHost(rootView: view)
        host.sizingOptions = []
        window.contentView = host
        window.orderFrontRegardless()
        dismissPreview()
        dashboard.performClose(nil)
        updatePolling()
    }

    package func windowDidChangeScreen(_ notification: Notification) {
        guard let pinned, let screen = pinned.screen else { return }
        latest.limit = screen.visibleFrame.height - 12
        pinned.fit(height: pinned.frame.height)
    }

    package func windowDidChangeOcclusionState(_ notification: Notification) { updatePolling() }

    package func windowWillClose(_ notification: Notification) {
        guard let pinned, notification.object as? NSWindow === pinned else { return }
        self.pinned = nil
        pinned.delegate = nil
        latest.compact = false
        editingTools = false
        if started { PerformancePanel.shared.update(false) }
        LocalTrashStatus.shared.endObserving()
        updatePolling()
    }

    package func popoverWillShow(_ notification: Notification) {
        LocalTrashStatus.shared.beginObserving()
    }

    package func popoverDidShow(_ notification: Notification) {
        updatePolling()
    }

    package func popoverDidClose(_ notification: Notification) {
        LocalTrashStatus.shared.endObserving()
        dashboard.contentViewController = nil
        editingTools = false
        updatePolling()
    }

    package func start(onSample: ((SystemStatsCollector.SystemStats?, NetworkSpeedMonitor.NetworkSpeed?) -> Void)? = nil) {
        guard !started else { return }
        started = true
        self.onSample = onSample
        PerformancePanel.shared.attach(self)
        updatePolling()
    }

    // Hover is enabled by default. Only an open preview needs live data.
    // The standalone widget can also request samples for its health alerts.
    private var needsSamples: Bool {
        started && (onSample != nil || needsProcesses || panel != nil || choice != MenuReadout.standard)
    }

    private var needsProcesses: Bool {
        !editingTools && (dashboard.isShown || pinned?.occlusionState.contains(.visible) == true)
    }

    private func updatePolling() {
        let detailed = started && needsProcesses
        if !needsSamples || collectingProcesses != detailed {
            poll?.cancel()
            poll = nil
            collectingProcesses = detailed
            if !detailed { latest.leaders = nil }
        }
        guard needsSamples, poll == nil else { return }
        if detailed {
            // The process table and both forms of the full panel share one
            // interval. A brief hover never starts process enumeration.
            poll = Task { [weak self] in
                for await sample in MonitorFeed.shared.updates() {
                    guard let self, !Task.isCancelled else { return }
                    self.latest.leaders = MenuLeaders(sample)
                    self.receive(sample.stats, sample.network)
                }
            }
            return
        }
        poll = Task { [weak self] in
            var initial = true
            while !Task.isCancelled {
                guard await self?.sampleIfNeeded() == true else { return }
                // CPU load and transfer rates need two samples to form a live interval.
                do { try await Task.sleep(for: .seconds(initial ? 1 : 3)) } catch { return }
                initial = false
            }
        }
    }

    private func sampleIfNeeded() async -> Bool {
        if panel != nil && !hoverEnabled { dismissPreview() }
        guard !Task.isCancelled else { return false }
        guard needsSamples else {
            poll = nil
            render()
            return false
        }
        let reading = await LiveSystemStats.shared.read()
        guard !Task.isCancelled else { return false }
        receive(reading.stats, reading.network)
        return true
    }

    private func receive(_ stats: SystemStatsCollector.SystemStats?, _ speed: NetworkSpeedMonitor.NetworkSpeed?) {
        latest.stats = stats
        latest.speed = speed
        onSample?(stats, speed)
        render()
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
        guard hoverEnabled, singleClick == nil, !dashboard.isShown, pinned == nil else { return }
        hover?.cancel()
        guard panel == nil else { return }
        hover = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(260)) } catch { return }
            guard let self, self.singleClick == nil, self.hoverEnabled, !self.dashboard.isShown, self.pinned == nil, NSEvent.pressedMouseButtons == 0,
                  !NSEvent.modifierFlags.contains(.command), let button = self.item.button,
                  let window = button.window, !button.isHighlighted else { return }
            let anchor = window.convertToScreen(button.convert(button.bounds, to: nil))
            let pointer = NSEvent.mouseLocation
            guard let screen = NSScreen.screens.first(where: { $0.frame.contains(pointer) }) else { return }
            let size = StatusPreview.size
            let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                                styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
            panel.appearance = ManagerTheme.trayAppearance
            panel.isReleasedWhenClosed = false
            panel.level = .popUpMenu
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
            panel.hidesOnDeactivate = false
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = true
            let content = PreviewHost(rootView: self.content(for: .hover))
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
            self.updatePolling()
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
        updatePolling()
    }

    package func remove() {
        DistributedNotificationCenter.default().removeObserver(self, name: MenuReadout.changed, object: nil)
        DistributedNotificationCenter.default().removeObserver(self, name: ManagerTheme.changed, object: nil)
        singleClick?.cancel()
        singleClick = nil
        started = false
        pinned?.close()
        PerformancePanel.shared.detach(self)
        onSample = nil
        updatePolling()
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
    var leaders: MenuLeaders?
    var limit: CGFloat = 600
    var compact = false
}

private struct StatusPreview: View {
    @ObservedObject private var language = InterfaceLanguage.shared
    enum Mode { case hover, click, pinned }
    static let size = NSSize(width: 388, height: 330)
    let mode: Mode
    @Bindable var reading: StatusReading
    var availableHeight: CGFloat = 600
    var onTrashAction: (MenuStatusItem.TrashAction) -> Void = { _ in }
    var openModule: ((String?) -> Void)?
    var togglePin: () -> Void = {}
    var extraDetails: ((@escaping (String?) -> Void) -> AnyView)?
    var onQuit: (() -> Void)?
    var resized: ((CGFloat) -> Void)?
    var editingChanged: (Bool) -> Void = { _ in }
    private var compact: Bool { mode == .pinned && reading.compact }
    @State private var detailsHeight: CGFloat = 356
    @State private var shelfHeight: CGFloat = 155
    @State private var footerHeight: CGFloat = 37
    @State private var editing = false

    var body: some View {
        let locale = language.resolved
        panelContent
            .environment(\.locale, Locale(identifier: locale.localeIdentifier))
            .environment(\.layoutDirection, locale.isRightToLeft ? .rightToLeft : .leftToRight)
    }

    private var limit: CGFloat { mode == .pinned ? reading.limit : availableHeight }

    private var panelContent: some View {
        Group {
            if let openModule {
                if editing {
                    MenuToolEditor { editing = false }
                        .frame(height: min(limit - 32, 492))
                } else {
                    VStack(spacing: 12) {
                        readings
                        if !compact {
                            Divider()
                            MenuShortcutShelf(edit: { editing = true }, open: { openModule($0) })
                                .onGeometryChange(for: CGFloat.self) { ceil($0.size.height) } action: { shelfHeight = $0 }
                            footer { openModule(nil) }
                                .onGeometryChange(for: CGFloat.self) { ceil($0.size.height) } action: { footerHeight = $0 }
                        }
                    }
                }
            } else {
                summary
            }
        }
        .font(.system(size: 12, weight: .medium)).monospacedDigit()
        .tint(MenuInk.accent)
        .padding(16)
        .frame(width: Self.size.width)
        .fixedSize(horizontal: false, vertical: true)
        .background(MenuDashboardGlass())
        .onChange(of: editing) { _, value in editingChanged(value) }
        .onGeometryChange(for: CGFloat.self) { ceil($0.size.height) } action: { resized?($0) }
    }

    private func footer(open: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            if let onQuit {
                Button(action: onQuit) {
                    ManagerSymbol("power").font(.system(size: 13, weight: .semibold))
                        .frame(width: 35, height: 35)
                }
                .buttonStyle(MenuActionStyle())
                .accessibilityLabel(L10n.tr("退出监视器", "Quit Monitor", "Закрыть виджет"))
                .help(L10n.tr("退出监视器", "Quit Monitor", "Закрыть виджет"))
            }
            MenuOpenButton(action: open)
        }
    }

    private var readings: some View {
        // Keep shortcuts accessible on small displays and when translated
        // labels wrap. Devices and suggestions may change while pinned.
        let reserve = compact ? 0 : 3 * 12 + 1 + shelfHeight + footerHeight
        let room = max(50, limit - 32 - reserve)
        return ScrollView {
            summary
                .onGeometryChange(for: CGFloat.self) { ceil($0.size.height) } action: { detailsHeight = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(height: min(detailsHeight, room, 450))
    }

    private var summary: some View {
        VStack(spacing: 12) {
            MenuOverview(stats: reading.stats, speed: reading.speed, draggable: mode == .pinned, openModule: openModule)
            MenuPerformanceRows(stats: reading.stats, leaders: reading.leaders,
                                pinned: mode == .pinned, compact: $reading.compact,
                                togglePin: togglePin, open: openModule)
            if !compact {
                LocalTrashRow(onTrashAction: onTrashAction)
                if let extraDetails, let openModule { extraDetails(openModule) }
            }
        }
    }
}

/// One material for the non-activating preview, the click popover and the login helper.
package struct MenuDashboardGlass: View {
    @AppStorage(ManagerTheme.materialKey, store: SharedAppState.defaults) private var opacity = ManagerTheme.defaultMaterial
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var scheme

    package init() {}

    package var body: some View {
        let theme = ManagerTheme.current
        let solid = opaque || contrast == .increased
        let shape = RoundedRectangle(cornerRadius: 21, style: .continuous)
        ZStack {
            if !solid { shape.fill(.regularMaterial) }
            shape.fill(theme.panel.opacity(solid ? 1 : min(1, max(0.25, opacity))))
            if !solid {
                shape.fill(RadialGradient(colors: [theme.highlights[0].opacity(0.32), .clear],
                                          center: .topLeading, startRadius: 0, endRadius: 225))
                shape.fill(RadialGradient(colors: [theme.highlights[2].opacity(0.24), .clear],
                                          center: .bottomTrailing, startRadius: 0, endRadius: 245))
            }
            shape.strokeBorder(solid ? Color.primary.opacity(0.25) : .white.opacity(scheme == .dark ? 0.14 : 0.72))
        }
        .allowsHitTesting(false)
    }
}

package struct MenuOpenButton: View {
    private let action: () -> Void

    package init(action: @escaping () -> Void) { self.action = action }

    package var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                ManagerSymbol("macwindow").accessibilityHidden(true)
                Text(L10n.tr("打开 Mac Manager", "Open Mac Manager", "Открыть Mac Manager"))
                Spacer()
                ManagerSymbol("arrow.up.forward").font(.system(size: 12, weight: .bold)).accessibilityHidden(true)
            }
            .font(.system(size: 13, weight: .semibold))
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 37)
        }.buttonStyle(MenuActionStyle(primary: true))
    }
}

package struct MenuOverview: View {
    @AppStorage(ManagerTheme.appearanceKey, store: SharedAppState.defaults) private var appearance: WorkspaceAppearance = .dark
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var choosingTheme = false
    @AppStorage(WorkspaceName.key, store: SharedAppState.defaults) private var nickname = ""
    private let stats: SystemStatsCollector.SystemStats?
    private let speed: NetworkSpeedMonitor.NetworkSpeed?
    private let draggable: Bool

    // Hover-only previews have no navigation callback. The click panel
    // uses the same destinations as the shortcut shelf.
    private let openModule: ((String?) -> Void)?

    package init(stats: SystemStatsCollector.SystemStats?, speed: NetworkSpeedMonitor.NetworkSpeed?,
                 draggable: Bool = false, openModule: ((String?) -> Void)? = nil) {
        self.draggable = draggable
        self.openModule = openModule
        self.stats = stats
        self.speed = speed
    }

    package var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                HStack(spacing: 8) {
                    ManagerMark(size: 26).accessibilityHidden(true)
                    let title = WorkspaceName.title(nickname, fallback: MCConstants.appName)
                    Text(verbatim: title).font(.system(size: 16, weight: .bold)).minimumScaleFactor(0.83)
                        .lineLimit(1).truncationMode(.tail).help(title).accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                }
                .overlay { if draggable { PanelDragArea() } }
                styleButtons
                if let stats, let level = stats.batteryLevel, level.isFinite {
                    battery(level, charging: stats.batteryIsCharging).fixedSize()
                }
            }
            .frame(height: 28)
            // Keep the controls inside the same 117 pt region. Opening a
            // second popover would dismiss the non-activating hover panel.
            if choosingTheme {
                styleChoices
            } else if let stats {
                gauges(stats)
            } else {
                ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityLabel(L10n.tr("正在读取系统状态", "Reading system status"))
            }
            if let stats {
                HStack(spacing: 0) {
                    reading("arrow.down.circle.fill", L10n.tr("下载", "Download"), speed?.formattedIn ?? "—")
                    Divider().frame(height: 13)
                    reading("arrow.up.circle.fill", L10n.tr("上传", "Upload"), speed?.formattedOut ?? "—")
                    Divider().frame(height: 13)
                    reading("clock.fill", L10n.tr("运行时间", "Uptime"), uptime(stats.uptime))
                }
                .frame(height: 33)
                .background(MenuInk.accent.opacity(0.07), in: Capsule())
            } else if choosingTheme {
                Color.clear.frame(height: 33)
            }
        }
        .frame(height: 202)
        .foregroundStyle(MenuInk.title)
        .font(.system(size: 12, weight: .medium)).monospacedDigit()
    }

    private var styleButtons: some View {
        let next: WorkspaceAppearance = scheme == .dark ? .light : .dark
        let palette = choosingTheme ? L10n.tr("返回系统状态", "Back to system status") : L10n.tr("切换主题", "Switch theme")
        let light = L10n.tr("切换至", "Switch to ") + next.label
        return HStack(spacing: 2) {
            Button {
                withAnimation(reduced ? nil : .easeInOut(duration: 0.15)) { choosingTheme.toggle() }
            } label: {
                ManagerSymbol(choosingTheme ? "xmark" : "paintpalette")
                    .frame(width: 28, height: 28).contentShape(Rectangle())
            }
            .accessibilityLabel(palette).accessibilityValue(ManagerTheme.current.title)
            .help(palette + " · " + ManagerTheme.current.title)
            Button {
                ManagerTheme.selectFromTray(theme: .current, mode: next)
            } label: {
                ManagerSymbol(next == .light ? "sun.max" : "moon.stars")
                    .frame(width: 28, height: 28).contentShape(Rectangle())
            }
            .accessibilityLabel(light).accessibilityValue(appearance.label)
            .help(light)
        }
        .buttonStyle(MenuActionStyle(quiet: true))
        .font(.system(size: 14, weight: .semibold))
        .background(MenuInk.accent.opacity(0.07), in: Capsule())
        .fixedSize()
    }

    private var styleChoices: some View {
        VStack(spacing: 9) {
            HStack(spacing: 7) {
                ForEach(ManagerTheme.allCases) { item in
                    let selected = ManagerTheme.current == item
                    Button {
                        ManagerTheme.selectFromTray(theme: item, mode: appearance)
                    } label: {
                        VStack(spacing: 4) {
                            Capsule()
                                .fill(LinearGradient(colors: item.spectrum, startPoint: .leading, endPoint: .trailing))
                                .frame(width: 45, height: 8)
                            Text(item.title).lineLimit(2).multilineTextAlignment(.center).minimumScaleFactor(0.85)
                        }
                        .frame(maxWidth: .infinity, minHeight: 55)
                        .background(item.accent.opacity(selected ? 0.15 : 0.035), in: RoundedRectangle(cornerRadius: 11))
                        .overlay {
                            RoundedRectangle(cornerRadius: 11).strokeBorder(selected ? item.accent : .primary.opacity(0.12),
                                                                         lineWidth: selected ? 1.6 : 1)
                        }
                        .overlay(alignment: .topTrailing) {
                            if selected {
                                ManagerSymbol("checkmark.circle.fill").font(.system(size: 11))
                                    .foregroundStyle(item.accent).padding(5)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(MenuActionStyle(quiet: true))
                    .help(item.title).accessibilityLabel(item.title).accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            HStack(spacing: 4) {
                ForEach(WorkspaceAppearance.allCases) { mode in
                    let selected = mode == appearance
                    Button {
                        ManagerTheme.selectFromTray(theme: .current, mode: mode)
                    } label: {
                        HStack(spacing: 4) {
                            ManagerSymbol(mode == .system ? "circle.lefthalf.filled" :
                                  mode == .dark ? "moon.fill" : "sun.max.fill")
                            Text(mode.label).lineLimit(2).multilineTextAlignment(.center).minimumScaleFactor(0.85)
                        }
                        .frame(maxWidth: .infinity, minHeight: 30)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(MenuActionStyle(primary: selected, quiet: true))
                    .help(mode.label).accessibilityLabel(mode.label).accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(3)
            .background(MenuInk.accent.opacity(0.065), in: RoundedRectangle(cornerRadius: 13))
        }
        .frame(height: 117)
        .font(.system(size: 12, weight: .semibold))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.tr("主题与外观", "Theme and appearance"))
    }

    private func battery(_ level: Double, charging: Bool) -> some View {
        let fraction = min(1, max(0, level))
        let step = Int((fraction * 4).rounded()) * 25
        let label = charging ? L10n.tr("充电中", "Charging") : L10n.tr("电量", "Battery")
        return HStack(spacing: 5) {
            ManagerSymbol(charging ? "battery.100.bolt" : "battery.\(step)percent")
                .foregroundStyle(charging ? Color.green : (fraction < 0.2 ? Color.red : MenuInk.accent))
            Text(fraction, format: .percent.precision(.fractionLength(0)))
        }
        .padding(.horizontal, 9).frame(height: 24)
        .background(MenuInk.accent.opacity(0.08), in: Capsule())
        .accessibilityElement(children: .ignore).accessibilityLabel(label)
        .accessibilityValue(Text(fraction, format: .percent.precision(.fractionLength(0))))
        .help(label)
    }

    private func gauges(_ stats: SystemStatsCollector.SystemStats) -> some View {
        let disk = DiskUsage(total: stats.diskTotal, free: stats.diskFree)
        let free = FileSizeFormatter.format(disk.free)
        let colors = ManagerTheme.current.spectrum
        return HStack(spacing: 3) {
            metric(.optimization, route: "process-monitor", title: "CPU", symbol: "cpu", value: stats.cpuUsage,
                          detail: stats.processorCaption ?? L10n.tr("处理器", "Processor"), color: colors[0])
            metric(.optimization, route: "memory-monitor", title: L10n.tr("内存", "Memory", "Память"), symbol: "memorychip",
                          value: stats.memoryTotal > 0 ? stats.memoryPressure : nil,
                          detail: "\(FileSizeFormatter.format(stats.memoryUsed)) / \(FileSizeFormatter.format(stats.memoryTotal))",
                          color: colors[1])
            metric(.spaceLens, title: L10n.tr("磁盘", "Disk", "Диск"), symbol: "internaldrive",
                          value: stats.diskTotal > 0 ? disk.usedFraction : nil,
                          detail: free + " " + L10n.tr("可用", "free", "свободно"), color: colors[2])
        }
        .frame(height: 117)
    }

    @ViewBuilder
    private func metric(_ destination: SidebarItem, route: String? = nil, title: String, symbol: String, value: Double?,
                        detail: String, color: Color) -> some View {
        let dial = MenuUsageDial(title: title, symbol: symbol, value: value, detail: detail, color: color)
        if let openModule {
            Button { openModule(route ?? destination.deepLinkID) } label: {
                dial.foregroundStyle(MenuInk.title)
                    .overlay(alignment: .topTrailing) {
                        ManagerSymbol("arrow.up.forward").font(.system(size: 10, weight: .medium))
                            .foregroundStyle(ManagerTheme.current.muted).padding(5)
                            .allowsHitTesting(false).accessibilityHidden(true)
                    }
            }
            .buttonStyle(MenuActionStyle(quiet: true))
            .accessibilityHint(destination.title)
            .help(title + " · " + detail + "  →  " + destination.title)
        } else {
            dial
        }
    }

    private func reading(_ symbol: String, _ label: String, _ value: String) -> some View {
        HStack(spacing: 5) {
            ManagerSymbol(symbol).foregroundStyle(MenuInk.accent)
            Text(value).lineLimit(1).minimumScaleFactor(0.78)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore).accessibilityLabel(label).accessibilityValue(value)
        .help(label + " · " + value)
    }

    private func uptime(_ seconds: TimeInterval) -> String {
        let step = seconds >= 86_400 ? 3600 : 60
        let duration = Duration.seconds(Int(seconds) / step * step)
        return duration.formatted(.units(allowed: [.days, .hours, .minutes], width: .narrow,
                                         maximumUnitCount: 2)
            .locale(Locale(identifier: AppLanguage.current.localeIdentifier)))
    }
}

private struct MenuUsageDial: View {
    let title: String
    let symbol: String
    let value: Double?
    let detail: String
    let color: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let fraction = value.flatMap { $0.isFinite ? min(1, max(0, $0)) : nil }
        let amount = fraction ?? 0
        let caption = fraction == nil ? L10n.tr("暂无数据", "Unavailable") : detail
        let percentage = fraction.map { $0.formatted(.percent.precision(.fractionLength(0))) } ?? "—"
        VStack(spacing: 4) {
            ZStack {
                scale
                ring(amount)
                VStack(spacing: 3) {
                    ManagerSymbol(symbol).font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(amount > 0.9 ? Color.red : ManagerTheme.current.muted)
                    Text(percentage).font(.system(size: 19, weight: .bold, design: .rounded))
                        .lineLimit(1).minimumScaleFactor(0.72).frame(width: 57)
                }
                .offset(y: -3)
                Text(title).font(.system(size: 12, weight: .semibold))
                    .lineLimit(1).minimumScaleFactor(0.75)
                    .frame(width: 70).offset(y: 37)
            }
            .frame(width: 94, height: 94)
            Text(caption).font(.system(size: 11)).foregroundStyle(ManagerTheme.current.muted)
                .lineLimit(1).minimumScaleFactor(0.8).allowsTightening(true)
                .truncationMode(.middle)
        }
        .frame(maxWidth: .infinity, minHeight: 117)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore).accessibilityLabel(title)
        .accessibilityValue(percentage + ", " + caption)
        .help(title + "  " + percentage + " · " + caption)
    }

    private var scale: some View {
        Canvas { context, area in
            let radius = area.width / 2
            context.translateBy(x: radius, y: radius)
            context.rotate(by: .degrees(135))
            for index in 0...30 {
                let major = index.isMultiple(of: 5)
                var tick = Path()
                tick.move(to: CGPoint(x: radius - 1, y: 0))
                tick.addLine(to: CGPoint(x: radius - (major ? 6 : 3.5), y: 0))
                context.stroke(tick, with: .color(.primary.opacity(major ? 0.48 : 0.23)), lineWidth: major ? 1.4 : 1)
                context.rotate(by: .degrees(9))
            }
        }
        .frame(width: 94, height: 94)
    }

    private func ring(_ amount: Double) -> some View {
        let style = StrokeStyle(lineWidth: 6, lineCap: .round)
        let colors = amount > 0.90 ? [Color.orange, Color.red] : [color, MenuInk.accent]
        return ZStack {
            Circle().trim(from: 0, to: 0.75).stroke(MenuInk.title.opacity(0.10), style: style)
            Circle().trim(from: 0, to: 0.75 * amount)
                .stroke(AngularGradient(colors: colors, center: .center, startAngle: .zero, endAngle: .degrees(270)), style: style)
                .opacity(amount > 0 ? 1 : 0)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.34), value: amount)
        }
        .frame(width: 70, height: 70)
        .rotationEffect(.degrees(135))
    }
}
