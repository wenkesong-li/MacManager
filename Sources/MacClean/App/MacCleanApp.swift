import SwiftUI
import AppKit
import Carbon.HIToolbox
import MacCleanKit

@main
enum MacManagerApp {
    @MainActor static func main() {
        if #available(macOS 15, *) {
            ManagedLaunchApp.main()
        } else {
            SonomaApp.main()
        }
    }
}

// SceneBuilder on macOS 14 cannot branch on availability. Keep a single
// window definition and apply newer scene policies only on supported systems.
@available(macOS 15, *)
private struct ManagedLaunchApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    var body: some Scene {
        MainScene().defaultLaunchBehavior(.suppressed).restorationBehavior(.disabled)
    }
}

private struct SonomaApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    var body: some Scene { MainScene() }
}

private struct MainScene: Scene {
    @Environment(\.openWindow) private var openWindow
    @State private var appState = AppState()
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding = false
    @AppStorage("showMenuBarWidget") private var showMenuBarWidget = false
    @AppStorage(AppLanguage.defaultsKey, store: SharedAppState.defaults) private var appLanguageRaw = AppLanguage.system.rawValue
    @State private var showOnboarding = false

    init() {
        Self.importPreferences()
        AppLanguage.registerDefault(.system)
    }

    private var appLanguage: AppLanguage {
        AppLanguage(rawValue: appLanguageRaw) ?? .fallback
    }

    var body: some Scene {
        let _ = configureWindow()
        mainScene
    }

    private func configureWindow() {
        let show = openWindow
        let state = appState
        ManagerStatus.shared.appState = state
        ManagerStatus.shared.chooseArchive = { extracting in
            guard NSApp.modalWindow == nil else { return }
            state.archivePickerRequest = extracting
            ManagerStatus.shared.open(.archives)
        }
        ManagerStatus.shared.presentWindow = { page in
            if let page { state.selectedSidebarItem = page }
            show(id: ManagerStatus.windowID)
        }
    }

    private var mainScene: some Scene {
        // The main window is a singleton. File browsing has its own AppKit
        // window and can be opened without creating this scene's content.
        Window(MCConstants.appName, id: ManagerStatus.windowID) {
            ContentView()
                .environment(appState)
                .environment(\.locale, Locale(identifier: appLanguage.localeIdentifier))
                .id(appLanguage.rawValue)
                .frame(minWidth: 800, minHeight: 550)
                .sheet(isPresented: $showOnboarding) {
                    OnboardingView(isPresented: $showOnboarding)
                        .environment(\.locale, Locale(identifier: appLanguage.localeIdentifier))
                        .environment(\.layoutDirection, appLanguage.isRightToLeft ? .rightToLeft : .leftToRight)
                        .id(appLanguage.rawValue)
                }
                .onAppear {
                    ManagerStatus.shared.foreground()
                    if !hasCompletedOnboarding {
                        showOnboarding = true
                        hasCompletedOnboarding = true
                    }
                }
                .onChange(of: showMenuBarWidget) { _, enabled in
                    Task {
                        await MenuBarLauncher.shared.setEnabled(enabled)
                        ManagerStatus.shared.refreshIcon()
                    }
                }
        }
        .windowStyle(.titleBar)
        .defaultSize(width: 1100, height: 740)
        // Keep the standard "Settings…" menu item + Cmd-comma, but route
        // them to the in-app page (the separate Settings window is gone).
        .commands {
            CommandGroup(after: .appInfo) {
                if SelfUpdateController.shared.usesInAppUpdates {
                    Button(L10n.tr("检查更新…", "Check for Updates…", "Проверить обновления…")) {
                        SelfUpdateController.shared.checkForUpdates()
                    }
                    .disabled(!SelfUpdateController.shared.canCheckForUpdates)
                }
            }
            CommandGroup(replacing: .appSettings) {
                Button(L10n.tr("设置…", "Settings…", "Настройки…")) {
                    ManagerStatus.shared.open(.settings)
                }
                .keyboardShortcut(ShortcutCenter.shared.localKey(.page(.settings)))
            }
            CommandGroup(after: .sidebar) {
                Button(L10n.tr("扫描", "Scan", "Сканировать")) {
                    guard ManagerStatus.shared.mainWindowIsKey else { return }
                    appState.requestScanShortcut()
                }
                .keyboardShortcut(ShortcutCenter.shared.localKey(.scan))

                Button(L10n.tr("清理所选项目", "Clean Selected", "Очистить выбранное")) {
                    guard ManagerStatus.shared.mainWindowIsKey else { return }
                    appState.requestCleanShortcut()
                }
                .keyboardShortcut(ShortcutCenter.shared.localKey(.clean))

                Divider()

                ForEach(SidebarItem.allCases.filter { $0 != .settings }) { item in
                    if let key = ShortcutCenter.shared.localKey(.page(item)) {
                        Button(item.title) { ManagerStatus.shared.open(item) }
                            .keyboardShortcut(key)
                    }
                }
            }
        }
    }

    // Preserve appearance, navigation, cleanup exclusions and Skill locations.
    // Login items, permissions and clipboard recording always require a new opt-in.
    private static func importPreferences() {
        let prefs = UserDefaults.standard
        guard Bundle.main.bundleIdentifier == MCConstants.bundleIdentifier,
              !prefs.bool(forKey: "importedMacSaiPreferencesV2") else { return }
        let keys = ["appearanceMode", "homeTools", "removeBackgroundColors", "hasCompletedOnboarding",
                    FolderExclusionPreferences.defaultsKey, "keptLanguages"]
        for app in ["com.wenkesongli.MacSaiPreview", "com.macclean.app"] {
            for (key, value) in prefs.persistentDomain(forName: app) ?? [:] {
                guard keys.contains(key) || key.hasPrefix("skillSource:") || key.hasPrefix("skillBackup:"),
                      prefs.object(forKey: key) == nil else { continue }
                prefs.set(value, forKey: key)
            }
        }
        prefs.set(true, forKey: "importedMacSaiPreferencesV2")
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var receivedExternalOpen = false

    // The SwiftUI Window otherwise handles Get URL before forwarding to
    // the delegate, bringing the main window up even for the Dock helper.
    func applicationWillFinishLaunching(_ notification: Notification) {
        NSAppleEventManager.shared().setEventHandler(self,
            andSelector: #selector(openURL(_:reply:)),
            forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL))
    }

    @objc private func openURL(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
        guard let value = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue,
              let url = URL(string: value), url.scheme == "macmanager" else { return }
        application(NSApp, open: [url])
    }

    // Finder Quick Actions still pass files through Open Documents.
    func application(_ application: NSApplication, open urls: [URL]) {
        let requests = urls.compactMap { url -> UUID? in
            guard url.scheme == "macmanager", url.host == "finder", url.pathComponents.count == 2 else { return nil }
            return UUID(uuidString: url.lastPathComponent)
        }
        let files = urls.filter(\.isFileURL)
        let modules = urls.compactMap { url -> SidebarItem? in
            guard url.scheme == "macmanager", url.host == "module",
                  url.pathComponents.count == 2, let id = url.pathComponents.last else { return nil }
            return SidebarItem(deepLinkID: id)
        }
        let confirmTrash = urls.count == 1 && urls[0].scheme == "macmanager"
            && urls[0].host == "module" && urls[0].path == "/confirm-local-trash"
        let showMain = urls.count == 1 && urls[0].scheme == "macmanager"
            && urls[0].host == "module" && urls[0].path == "/show-main"
        guard showMain || confirmTrash || !files.isEmpty || !modules.isEmpty || !requests.isEmpty else { return }
        receivedExternalOpen = true
        DispatchQueue.main.async {
            let manager = ManagerStatus.shared
            if showMain { manager.open() }
            if !files.isEmpty {
                manager.appState?.incomingFiles.append(contentsOf: files)
                manager.open(.archives)
            }
            if confirmTrash { manager.handleTrashAction(.empty) }
            for item in modules {
                if item == .trashBins { manager.handleTrashAction(.review) }
                else { manager.open(item) }
            }
            for token in requests { FinderMenuBridge.consume(token) }
        }
    }

    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        ManagerStatus.shared.open()
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if FileWorkspace.shared.busy || LocalTrashStatus.shared.busy {
            let alert = NSAlert()
            alert.messageText = L10n.tr("文件操作尚未完成", "File operation in progress")
            alert.informativeText = L10n.tr("请等文件操作完成后再退出。", "Wait for the file operation to finish before quitting.")
            alert.runModal()
            return .terminateCancel
        }
        // A file still being written must be finalized before termination.
        let recorder = ScreenRecorder.shared
        if recorder.phase != .idle {
            let alert = NSAlert()
            alert.messageText = L10n.tr("录屏尚未保存", "Recording in progress")
            if recorder.active {
                alert.addButton(withTitle: L10n.tr("继续录制", "Keep recording"))
                alert.addButton(withTitle: L10n.tr("停止并保存后退出", "Save and quit"))
                if alert.runModal() == .alertSecondButtonReturn {
                    recorder.stop()
                    Task {
                        while recorder.phase != .idle { try? await Task.sleep(for: .milliseconds(100)) }
                        if recorder.lastSaved != nil { sender.terminate(nil) }
                    }
                }
            } else {
                alert.informativeText = L10n.tr("请等待录屏准备或保存完成。", "Wait until the recorder is ready or finished.")
                alert.runModal()
            }
            return .terminateCancel
        }
        // Only a prepared installer needs update-specific Quit coordination;
        // ordinary Quit retains the application's existing behavior.
        return SelfUpdateController.shared.prepareForTermination(sender)
    }

    func applicationWillTerminate(_ notification: Notification) {
        LocalDeveloperServices.shared.stopAll()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let background = LoginPresentation.startHidden
        NSApp.servicesProvider = FileWorkspace.shared
        FinderActionStore().refresh()
        ManagerStatus.shared.start()
        DeveloperLaunchers.shared.startAtLogin()
        DeveloperStatusItem.shared.start()
        ClipHistory.shared.start()
        KeepAwake.shared.start()
        DesktopTools.shared.start()
        FinderDock.shared.start()
        AppearanceManager.applyStored()
        SelfUpdateController.shared.start()
        MenuBarLauncher.shared.startWatchingHelperTermination()
        if UserDefaults.standard.bool(forKey: MenuBarKeepAlive.preferenceKey) {
            Task {
                await MenuBarLauncher.shared.setEnabled(true)
                ManagerStatus.shared.refreshIcon()
            }
        }
        if !background {
            DispatchQueue.main.async {
                if !self.receivedExternalOpen { ManagerStatus.shared.open() }
            }
        }
    }
}
