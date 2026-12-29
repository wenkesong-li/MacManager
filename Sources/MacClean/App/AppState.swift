import SwiftUI
import MacCleanKit

@Observable
public final class AppState {
    var workspace = ToolWorkspace()
    var launchRelatedTool: ((SidebarItem) -> Void)?
    var findingTool = false
    var toolDrawerPresented = false
    var acceptsModuleShortcuts: Bool { !toolDrawerPresented && !findingTool }
    var selectedSidebarItem: SidebarItem? {
        get { workspace.selected }
        set {
            guard let newValue else { return }
            if let launchRelatedTool { launchRelatedTool(newValue) }
            else { workspace.show(newValue) }
        }
    }
    var scanCoordinator = ScanCoordinator()
    let cleaningEngine = CleaningEngine()
    let scanResultsStore = ScanResultsStore()

    /// Path of an app the Unused Apps module asked Uninstaller to open.
    var pendingUninstallerAppPath: String?
    var archivePickerRequest: Bool?
    var reviewTrashRequested = false
    var requestedResourceSort: ResourceHogsPolicy.SortKey?
    // File removals invalidate all windows, while selections remain local.
    @MainActor var localTrashRevision: UInt64 {
        get { TrashChanges.shared.revision }
        set { TrashChanges.shared.revision = newValue }
    }
    var shortcutSource: SidebarItem?
    var incomingFiles: [URL] = []

    /// Bumped by the global ⌘R command; selected module views observe and scan.
    private(set) var scanShortcutNonce: UInt64 = 0
    /// Bumped by the global ⌘K command; selected module views observe and clean.
    private(set) var cleanShortcutNonce: UInt64 = 0

    // A page change can occur before SwiftUI delivers the nonce. Never
    // redirect the operation to a different tool in that interval.
    private(set) var scanShortcutPage: SidebarItem?
    private(set) var cleanShortcutPage: SidebarItem?

    func requestScanShortcut() {
        guard acceptsModuleShortcuts else { return }
        scanShortcutPage = workspace.selected
        scanShortcutNonce &+= 1
    }

    func requestCleanShortcut() {
        guard acceptsModuleShortcuts else { return }
        cleanShortcutPage = workspace.selected
        cleanShortcutNonce &+= 1
    }

    func openUninstaller(forAppPath path: String) {
        pendingUninstallerAppPath = path
        selectedSidebarItem = .uninstaller
    }

    init(standalone: Bool = false) {
        scanCoordinator.registerModules(SidebarItem.allCases.compactMap(\.scanProvider))
        guard !standalone else { return }
        // 30-day log retention. Runs once at app launch. Best-effort —
        // a failure here doesn't surface to the user; the unpruned log
        // is still queryable and we'll retry on the next launch.
        // Async so a slow filesystem doesn't delay window appearance.
        Task.detached(priority: .background) {
            CleanLogManager.pruneOldEntries()
        }
        // Discover installed languages off the main thread so Settings shows
        // the user's actual languages; refreshed on every launch so newly
        // added languages appear.
        Task.detached(priority: .background) {
            let found = LanguageScanner().discoverLproj(in: LanguageScanner.defaultRoots)
            await MainActor.run { LanguagePreferences.discoveredLproj = found }
        }
    }
}

@MainActor @Observable
private final class TrashChanges {
    static let shared = TrashChanges()
    var revision: UInt64 = 0
}
