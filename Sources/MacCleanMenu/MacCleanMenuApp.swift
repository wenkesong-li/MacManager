import SwiftUI
import AppKit
import MacCleanKit

@main
@MainActor
struct MacCleanMenuApp {
    static func main() {
        let app = NSApplication.shared
        AppLanguage.registerDefault(.system)
        // Single-instance enforcement. macOS does NOT auto-deduplicate
        // LSUIElement apps by bundle id the way it does for regular apps,
        // and we have two launch paths (SMAppService + NSWorkspace). Keep
        // the oldest copy; never `exit(0)` from every sibling — that took
        // the extra down when both copies started at once (issue #138).
        // Only enforce when we have a real bundle id (i.e. running from
        // the .app). Under `swift run` the bare executable has no bundle
        // id, and matching against other nil-bundle processes would make
        // the dev build exit immediately.
        if let myBundleID = Bundle.main.bundleIdentifier {
            let myPID = ProcessInfo.processInfo.processIdentifier
            let running = NSWorkspace.shared.runningApplications
            let me = running.first { $0.processIdentifier == myPID }
            let siblings = running.compactMap { app -> MenuBarInstance? in
                guard app.bundleIdentifier == myBundleID,
                      app.processIdentifier != myPID else { return nil }
                return MenuBarInstance(pid: app.processIdentifier, launchDate: app.launchDate)
            }
            // Keep-one, never both-exit. The old any-sibling check killed
            // every copy when SMAppService and NSWorkspace raced
            // (issue #138).
            if MenuBarInstancePolicy.shouldExitAsDuplicate(
                selfPID: myPID,
                selfLaunchDate: me?.launchDate,
                siblings: siblings
            ) {
                exit(0)
            }
        }
        run(app)
    }

    private static func run(_ app: NSApplication) {
        let delegate = MenuAppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
final class MenuAppDelegate: NSObject, NSApplicationDelegate {
    private let dashboard = NSPopover()
    private var status: MenuStatusItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        updateAppearance()
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(paletteDidChange(_:)),
            name: ManagerTheme.changed, object: nil, suspensionBehavior: .deliverImmediately)
        let status = MenuStatusItem(autosaveName: "MacManager.Monitor")
        self.status = status
        dashboard.behavior = .transient
        status.onLeftClick = { [weak self] button in self?.toggleDashboard(button) }
        status.openModule = { [weak self] id in
            self?.dashboard.performClose(nil)
            TipAction.open(moduleID: id)
        }
        status.onRightClick = { [weak self] button in self?.showTools(button) }
        status.allowsPreview = { [weak self] in self?.dashboard.isShown == false }
        status.onTrashAction = { MonitorActions.openTrash($0) }
        status.start { stats, speed in
            MenuStatsModel.shared.update(stats: stats, networkSpeed: speed)
        }
    }

    @objc private func paletteDidChange(_ notification: Notification) { updateAppearance() }

    private func updateAppearance() {
        let store = SharedAppState.defaults
        ManagerTheme.activate(.stored(in: store))
        let appearance = ManagerTheme.trayAppearance
        NSApp.appearance = appearance
        dashboard.appearance = appearance
        dashboard.contentViewController?.view.appearance = appearance
    }

    private func toggleDashboard(_ sender: NSStatusBarButton) {
        updateAppearance()
        status?.dismissPreview()
        if dashboard.isShown { dashboard.performClose(nil) }
        else {
            let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) }
                ?? sender.window?.screen ?? NSScreen.main
            let height = max(340, (screen?.visibleFrame.height ?? 800) - 36)
            dashboard.contentViewController = NSHostingController(rootView: MenuDashboard(availableHeight: height))
            dashboard.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
        }
    }

    private func showTools(_ button: NSStatusBarButton) {
        status?.dismissPreview()
        if dashboard.isShown { dashboard.performClose(nil) }
        let menu = NSMenu()
        func add(_ title: String, _ symbol: String, _ module: String? = nil) {
            let item = menu.addItem(withTitle: title, action: #selector(selectTool(_:)), keyEquivalent: "")
            item.image = NSImage.managerSymbol(symbol, accessibilityDescription: nil)
            item.representedObject = module
            item.target = self
        }
        add(L10n.tr("打开 Mac Manager", "Open Mac Manager"), "macwindow")
        menu.addItem(.separator())
        for tool in MonitorActions.tools { add(tool.title, tool.icon, tool.deepLinkID) }
        add(L10n.tr("废纸篓", "Trash"), "trash", "trash-bins")
        menu.addItem(.separator())
        add(L10n.tr("设置…", "Settings…"), "gearshape", "settings")
        add(L10n.tr("退出监视器", "Quit Monitor", "Закрыть виджет"), "power", "quit")
        let y = button.isFlipped ? button.bounds.maxY + 4 : button.bounds.minY - 4
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: y), in: button)
    }

    @objc private func selectTool(_ sender: NSMenuItem) {
        let id = sender.representedObject as? String
        if id == "quit" { MonitorActions.quit() }
        else { TipAction.open(moduleID: id) }
    }

    func applicationWillTerminate(_ notification: Notification) {
        DistributedNotificationCenter.default().removeObserver(self, name: ManagerTheme.changed, object: nil)
        status?.remove()
    }
}

@MainActor
private enum MonitorActions {
    static var tools: [SidebarItem] { SidebarSection.utilities.items + [.devControl] }

    static func openTrash(_ action: MenuStatusItem.TrashAction) {
        // Only the main app can present the confirmation and perform the operation.
        TipAction.open(moduleID: action == .empty ? "confirm-local-trash" : "trash-bins")
    }

    static func quit() {
        MenuBarKeepAlive.setUserQuit(true, defaults: SharedAppState.defaults)
        NSApplication.shared.terminate(nil)
    }
}

private struct MenuDashboard: View {
    let availableHeight: CGFloat
    private let model = MenuStatsModel.shared
    @ObservedObject private var interfaceLanguage = InterfaceLanguage.shared

    init(availableHeight: CGFloat) { self.availableHeight = availableHeight }

    var body: some View {
        let language = interfaceLanguage.resolved
        MenuContentView(
            availableHeight: availableHeight,
            stats: model.stats,
            networkSpeed: model.networkSpeed,
            devices: model.devices,
            protection: model.protection,
            tips: model.tips,
            onDismissTip: { model.dismissTip(id: $0) }
        )
        .environment(\.locale, Locale(identifier: language.localeIdentifier))
        .environment(\.layoutDirection, language.isRightToLeft ? .rightToLeft : .leftToRight)
        .id(language.rawValue)
    }
}

struct MenuContentView: View {
    @State private var editing = false
    @State private var shelfHeight: CGFloat = 155
    @State private var footerHeight: CGFloat = 37
    @State private var detailsHeight: CGFloat = 270
    let availableHeight: CGFloat
    let stats: SystemStatsCollector.SystemStats?
    let networkSpeed: NetworkSpeedMonitor.NetworkSpeed?
    let devices: ConnectedDevices?
    let protection: SharedAppState.ProtectionStatus?
    let tips: [TipsEngine.Tip]
    let onDismissTip: (String) -> Void

    var body: some View {
        let room = max(50, availableHeight - 32 - 3 * 11 - 1 - shelfHeight - footerHeight)
        VStack(spacing: 11) {
            if editing {
                MenuToolEditor { editing = false }.frame(height: min(462, availableHeight - 32))
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 11) {
                        MenuOverview(stats: stats, speed: networkSpeed) { TipAction.open(moduleID: $0) }
                        Divider()
                        LocalTrashRow { MonitorActions.openTrash($0) }
                            .onAppear { LocalTrashStatus.shared.beginObserving() }
                            .onDisappear { LocalTrashStatus.shared.endObserving() }
                        if stats != nil {
                            if !tips.isEmpty {
                                Divider()
                                recommendationsCard
                            }
                            if let protection {
                                Divider()
                                protectionCard(protection)
                            }
                            if let devices, devices.hasAny {
                                Divider()
                                devicesCard(devices)
                            }
                        }
                    }
                    .onGeometryChange(for: CGFloat.self) { ceil($0.size.height) } action: { detailsHeight = $0 }
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: min(detailsHeight, room, 385))
                Divider()
                MenuShortcutShelf(edit: { editing = true }, open: { TipAction.open(moduleID: $0) })
                    .onGeometryChange(for: CGFloat.self) { ceil($0.size.height) } action: { shelfHeight = $0 }
                footer
                    .onGeometryChange(for: CGFloat.self) { ceil($0.size.height) } action: { footerHeight = $0 }
            }
        }
        .font(.system(size: 12, weight: .medium)).monospacedDigit()
        .tint(MenuInk.accent)
        .padding(16).frame(width: 388)
        .background(MenuDashboardGlass())
    }

    // MARK: Recommendations

    private var recommendationsCard: some View {
        VStack(alignment: .leading, spacing: 9) {
            sectionHeader(icon: "sparkles", title: L10n.tr("建议", "Recommendations", "Рекомендации"), tint: Color.orange)
            ForEach(tips.prefix(3)) { tip in
                VStack(alignment: .leading, spacing: 7) {
                    HStack(alignment: .top, spacing: 8) {
                        ManagerSymbol(tip.symbol).font(.system(size: 12)).foregroundStyle(MenuInk.accent).frame(width: 16)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(tip.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(MenuInk.title)
                                .fixedSize(horizontal: false, vertical: true)
                            Text(tip.body).font(.system(size: 11)).foregroundStyle(Color.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 2)
                        Button { onDismissTip(tip.id) } label: {
                            ManagerSymbol("xmark").font(.system(size: 10, weight: .bold))
                                .foregroundStyle(ManagerTheme.current.muted).frame(width: 26, height: 26)
                                .background(Color.primary.opacity(0.07), in: Circle())
                        }.buttonStyle(MenuActionStyle(quiet: true))
                            .accessibilityLabel(L10n.tr("30 天内不再显示", "Dismiss for 30 days", "Скрыть на 30 дней"))
                            .help(L10n.tr("30 天内不再显示", "Dismiss for 30 days", "Скрыть на 30 дней"))
                    }
                    Button { TipAction.open(moduleID: MenuTipRouting.moduleID(forTipID: tip.id)) } label: {
                        Text(tipCTA(tip)).font(.system(size: 11, weight: .bold)).foregroundStyle(MenuInk.accent)
                            .frame(maxWidth: .infinity).padding(.vertical, 6)
                    }.buttonStyle(MenuActionStyle())
                }
            }
        }
    }

    private func tipCTA(_ tip: TipsEngine.Tip) -> String {
        switch tip.id {
        case "trash_large": return L10n.tr("清空废纸篓", "Empty Trash", "Очистить Корзину")
        case "caches_large": return L10n.tr("释放空间", "Free Up Space", "Освободить место")
        default: return L10n.format("打开 \(MCConstants.appName)", "Open \(MCConstants.appName)", "Открыть \(MCConstants.appName)")
        }
    }

    // MARK: Protection

    private func protectionCard(_ p: SharedAppState.ProtectionStatus) -> some View {
        let tint = p.threatsFound > 0 ? Color(red:0.98,green:0.42,blue:0.45) : (p.isStale ? Color.orange : MenuInk.accent)
        return HStack(spacing: 10) {
            ZStack {
                Circle().fill(tint.opacity(0.18)).frame(width: 30, height: 30)
                ManagerSymbol(p.threatsFound > 0 ? "exclamationmark.shield.fill" : "checkmark.shield.fill")
                    .font(.system(size: 14, weight: .semibold)).foregroundStyle(tint)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(p.threatsFound > 0 ? L10n.format("发现 \(p.threatsFound) 个威胁", "\(p.threatsFound) threat\(p.threatsFound == 1 ? "" : "s") found", "\(p.threatsFound) \(L10n.russianPlural(p.threatsFound, one: "угроза обнаружена", few: "угрозы обнаружены", many: "угроз обнаружено"))") : L10n.tr("已防护", "Protected", "Под защитой"))
                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(MenuInk.title)
                Text(L10n.format(
                    "上次扫描：\(relativeTime(p.lastScanDate)) · \(p.localizedScanDepth)",
                    "Scanned \(relativeTime(p.lastScanDate)) · \(p.localizedScanDepth)",
                    "Проверено \(relativeTime(p.lastScanDate)) · \(p.localizedScanDepth)"
                ))
                    .font(.system(size: 11)).foregroundStyle(Color.secondary)
            }
            Spacer()
        }
    }

    // MARK: Connected devices

    private func devicesCard(_ d: ConnectedDevices) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader(icon: "externaldrive.connected.to.line.below", title: L10n.tr("已连接", "Connected", "Подключено"), tint: MenuInk.accent)
            ForEach(d.externalVolumes) { v in
                HStack(spacing: 7) {
                    ManagerSymbol("externaldrive.fill").font(.system(size: 11)).foregroundStyle(MenuInk.accent.opacity(0.8))
                    Text(v.name).font(.system(size: 11)).foregroundStyle(MenuInk.title)
                        .fixedSize(horizontal: false, vertical: true).help(v.name)
                    Spacer(minLength: 6)
                    Text(L10n.format("\(FileSizeFormatter.format(v.freeBytes)) 可用", "\(FileSizeFormatter.format(v.freeBytes)) free", "Свободно: \(FileSizeFormatter.format(v.freeBytes))")).font(.system(size: 10, design: AppLanguage.current.isRightToLeft ? .default : .monospaced)).foregroundStyle(Color.secondary)
                }
            }
            if d.externalDisplays > 0 {
                HStack(spacing: 7) {
                    ManagerSymbol("display").font(.system(size: 11)).foregroundStyle(MenuInk.accent.opacity(0.8))
                    Text(L10n.format("\(d.externalDisplays) 台外接显示器", "\(d.externalDisplays) external display\(d.externalDisplays == 1 ? "" : "s")", "\(d.externalDisplays) \(L10n.russianPlural(d.externalDisplays, one: "внешний дисплей", few: "внешних дисплея", many: "внешних дисплеев"))")).font(.system(size: 11)).foregroundStyle(MenuInk.title)
                    Spacer()
                }
            }
        }
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 8) {
            Button { MonitorActions.quit() } label: {
                ManagerSymbol("power").font(.system(size: 13, weight: .semibold))
                    .frame(width: 35, height: 35)
            }
            .buttonStyle(MenuActionStyle())
            .accessibilityLabel(L10n.tr("退出监视器", "Quit Monitor", "Закрыть виджет"))
            .help(L10n.tr("退出监视器", "Quit Monitor", "Закрыть виджет"))
            MenuOpenButton { TipAction.open() }
        }
    }

    // MARK: Helpers

    private func sectionHeader(icon: String, title: String, tint: Color) -> some View {
        HStack(spacing: 7) {
            ManagerSymbol(icon).font(.system(size: 12, weight: .semibold)).foregroundStyle(tint)
            Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(MenuInk.title)
            Spacer()
        }
    }

    private func relativeTime(_ date: Date) -> String {
        let i = Date().timeIntervalSince(date)
        if i < 60 { return L10n.tr("刚刚", "just now", "только что") }
        if i < 3600 { return L10n.format("\(Int(i/60)) 分钟前", "\(Int(i/60)) min ago", "\(Int(i/60)) \(L10n.russianPlural(Int(i/60), one: "минуту", few: "минуты", many: "минут")) назад") }
        if i < 86400 { return L10n.format("\(Int(i/3600)) 小时前", "\(Int(i/3600)) hr ago", "\(Int(i/3600)) \(L10n.russianPlural(Int(i/3600), one: "час", few: "часа", many: "часов")) назад") }
        return L10n.format("\(Int(i/86400)) 天前", "\(Int(i/86400)) day\(Int(i/86400) == 1 ? "" : "s") ago", "\(Int(i/86400)) \(L10n.russianPlural(Int(i/86400), one: "день", few: "дня", many: "дней")) назад")
    }
}
