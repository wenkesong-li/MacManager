import SwiftUI
import AppKit
import Carbon.HIToolbox
import MacCleanKit

@main
enum MacManagerApp {
    @MainActor static func main() {
        if RuntimeHealth.runObserverIfNeeded() { return }
        AppLanguage.registerDefault(.system)
        AppearanceManager.importTraySelection(applyNow: false)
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
    @ObservedObject private var interfaceLanguage = InterfaceLanguage.shared
    @State private var showOnboarding = false

    init() {
        Self.importPreferences()
    }

    private var appLanguage: AppLanguage {
        interfaceLanguage.resolved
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
            ManagerStatus.shared.openTool(.archives) { $0.archivePickerRequest = extracting }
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
        }
        .windowStyle(.hiddenTitleBar)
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
            CommandGroup(replacing: .help) {
                Button(ProjectStrings.guide) { NSWorkspace.shared.open(MCConstants.localizedGuideURL) }
                Button(L10n.tr("发行说明", "Release notes", "Примечания к выпуску")) {
                    NSWorkspace.shared.open(MCConstants.releasesURL)
                }
                Divider()
                Button(ProjectStrings.repository) { NSWorkspace.shared.open(MCConstants.repoURL) }
                Button(ProjectStrings.author) { NSWorkspace.shared.open(MCConstants.authorURL) }
            }
            CommandGroup(replacing: .appSettings) {
                Button(L10n.tr("设置…", "Settings…", "Настройки…")) {
                    ManagerStatus.shared.open(.settings)
                }
                .keyboardShortcut(ShortcutCenter.shared.localKey(.page(.settings)))
            }
            CommandGroup(after: .sidebar) {
                Button(DesktopShortcut.toolFinder.title) {
                    ManagerStatus.shared.focusedState?.findingTool = true
                }
                .keyboardShortcut(ShortcutCenter.shared.localKey(.toolFinder))
                Divider()
                Button(L10n.tr("扫描", "Scan", "Сканировать")) {
                    ManagerStatus.shared.focusedState?.requestScanShortcut()
                }
                .keyboardShortcut(ShortcutCenter.shared.localKey(.scan))

                Button(L10n.tr("清理所选项目", "Clean Selected", "Очистить выбранное")) {
                    ManagerStatus.shared.focusedState?.requestCleanShortcut()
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
        // SwiftUI otherwise creates its default Window during 'odoc', before
        // NSApplicationDelegate receives the URLs, even with launch suppressed.
        NSAppleEventManager.shared().setEventHandler(self,
            andSelector: #selector(openDocuments(_:reply:)),
            forEventClass: AEEventClass(kCoreEventClass), andEventID: AEEventID(kAEOpenDocuments))
    }

    @objc private func openDocuments(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
        guard let files = event.paramDescriptor(forKeyword: keyDirectObject) else { return }
        let urls: [URL]
        if files.numberOfItems > 0 {
            urls = (1...files.numberOfItems).compactMap { files.atIndex($0)?.fileURLValue }
        } else {
            urls = files.fileURLValue.map { [$0] } ?? []
        }
        guard !urls.isEmpty else { return }
        application(NSApp, open: urls)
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
        // Preserve selection order in both windows when Finder sends a mixed batch.
        var images: [URL] = []
        var files: [URL] = []
        for url in urls where url.isFileURL {
            if !url.hasDirectoryPath, ImageViewer.supports(url) { images.append(url) }
            else { files.append(url) }
        }
        let moduleIDs = urls.compactMap { url -> String? in
            guard url.scheme == "macmanager", url.host == "module",
                  url.pathComponents.count == 2 else { return nil }
            return url.pathComponents.last
        }
        let modules = moduleIDs.compactMap { SidebarItem(deepLinkID: $0) }
        let singleModule = urls.count == 1 ? moduleIDs.first : nil
        let confirmTrash = singleModule == "confirm-local-trash"
        let showMain = singleModule == "show-main"
        let monitor = singleModule.flatMap { MonitorRoute(moduleID: $0) }
        guard monitor != nil || showMain || confirmTrash || !files.isEmpty || !images.isEmpty || !modules.isEmpty || !requests.isEmpty else { return }
        receivedExternalOpen = true
        if !images.isEmpty, files.isEmpty, modules.isEmpty, requests.isEmpty {
            // Make the document key in this event, before another window can
            // be ordered front during the next turn of the run loop.
            ImageViewer.shared.open(images)
            return
        }
        DispatchQueue.main.async { [files, images] in
            let manager = ManagerStatus.shared
            if showMain { manager.open() }
            if let monitor { manager.openMonitor(monitor) }
            if !files.isEmpty {
                manager.openTool(.archives) { $0.incomingFiles.append(contentsOf: files) }
            }
            if !images.isEmpty { ImageViewer.shared.open(images) }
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
        let event = NSAppleEventManager.shared().currentAppleEvent?.eventID
        if event != AEEventID(kAEOpenDocuments) && event != AEEventID(kAEGetURL) {
            ManagerStatus.shared.open()
        }
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        HealthSampler.shared.suspendRecovery()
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
        guard ImageViewer.shared.canTerminate() else { return .terminateCancel }
        // Only a prepared installer needs update-specific Quit coordination;
        // ordinary Quit retains the application's existing behavior.
        return SelfUpdateController.shared.prepareForTermination(sender)
    }

    func applicationWillTerminate(_ notification: Notification) {
        HealthSampler.shared.stop()
        LocalDeveloperServices.shared.stopAll()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let initialEvent = NSAppleEventManager.shared().currentAppleEvent?.eventID
        let background = LoginPresentation.startHidden || initialEvent == AEEventID(kAEOpenDocuments)
            || initialEvent == AEEventID(kAEGetURL)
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
        RuntimeHealth.shared.start()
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
