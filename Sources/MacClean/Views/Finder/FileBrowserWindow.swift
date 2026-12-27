import AppKit
import MacCleanKit
import SwiftUI

/// One document-style window per session. Its panes and tabs live in the
/// workspace even while the window is closed and folder observers are stopped.
@MainActor
final class FileBrowserWindow: NSWindow {
    init(state: AppState) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 1080, height: 700),
                   styleMask: [.titled, .closable, .miniaturizable, .resizable],
                   backing: .buffered, defer: false)
        identifier = NSUserInterfaceItemIdentifier("MacManager.fileBrowser")
        isReleasedWhenClosed = false
        isRestorable = false
        tabbingMode = .disallowed
        title = SidebarItem.fileBrowser.title
        contentMinSize = NSSize(width: 740, height: 490)
        contentView = NSHostingView(rootView: BrowserContent().environment(state))
        center()
        setFrameAutosaveName("MacManager.FileBrowser")
    }

    func present() {
        title = SidebarItem.fileBrowser.title
        if !FileWorkspace.shared.visible { FileWorkspace.shared.visible = true }
        if isMiniaturized { deminiaturize(nil) }
        makeKeyAndOrderFront(nil)
    }

    override func close() {
        let workspace = FileWorkspace.shared
        workspace.preview = nil
        workspace.request = nil
        workspace.visible = false
        super.close()
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if isKeyWindow, attachedSheet == nil,
           event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command {
            let pane = FileWorkspace.shared.active
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "r": pane.reload()
            case "t": pane.navigate(pane.folder, tab: true)
            case "w" where pane.tabs.count > 1: pane.closeTab(pane.index)
            default: return super.performKeyEquivalent(with: event)
            }
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

private struct BrowserContent: View {
    @AppStorage(AppLanguage.defaultsKey, store: SharedAppState.defaults)
    private var language = AppLanguage.system.rawValue

    var body: some View {
        let selected = AppLanguage(rawValue: language) ?? .fallback
        FileBrowserView()
            .disabled(SelfUpdateController.shared.isPreparingInstallation)
            .background(GradientBackgroundView(theme: SidebarItem.fileBrowser.theme).ignoresSafeArea())
            .environment(\.locale, Locale(identifier: selected.localeIdentifier))
            .environment(\.layoutDirection, selected.isRightToLeft ? .rightToLeft : .leftToRight)
            .id(language)
    }
}
