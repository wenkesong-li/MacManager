import AppKit
import SwiftUI
import MacCleanKit

/// A tool's inputs, sheets, selection and keyboard commands belong to its
/// window. Long-lived services (recording, wake assertions, etc.) stay shared.
@MainActor
final class ToolWindow: NSWindow {
    let state: AppState

    init(page: SidebarItem) {
        state = AppState(standalone: true)
        state.workspace.show(page)
        super.init(contentRect: NSRect(x: 0, y: 0, width: 955, height: 675),
                   styleMask: [.titled, .closable, .miniaturizable, .resizable],
                   backing: .buffered, defer: false)
        title = page.title
        identifier = .init("MacManager.tool." + page.deepLinkID)
        isReleasedWhenClosed = false
        isRestorable = false
        tabbingMode = .disallowed
        let host = NSHostingView(rootView: ToolWindowContent().environment(state))
        host.sizingOptions = []
        contentView = host
        setContentSize(NSSize(width: 955, height: 675))
        contentMinSize = NSSize(width: 720, height: 520)
        center()
        setFrameAutosaveName("MacManager.Tool." + page.deepLinkID)
    }

    /// Never switch the activation policy just to open a document. Creating a
    /// Dock application before its window exists can bring the dashboard forward.
    static func present(_ window: NSWindow) {
        if !window.isOnActiveSpace && !window.styleMask.contains(.fullScreen) &&
            !window.collectionBehavior.contains(.canJoinAllSpaces) {
            window.collectionBehavior.insert(.moveToActiveSpace)
        }
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        if !NSApp.isActive { NSApp.activate(ignoringOtherApps: true) }
    }
}

private struct ToolWindowContent: View {
    @Environment(AppState.self) private var state
    @AppStorage(AppLanguage.defaultsKey, store: SharedAppState.defaults)
    private var language = AppLanguage.system.rawValue
    @AppStorage(ManagerTheme.key) private var theme: ManagerTheme = .polar
    @AppStorage("workspaceEffects") private var effects = true

    var body: some View {
        let selected = AppLanguage(rawValue: language) ?? .fallback
        let page = state.workspace.selected
        @Bindable var state = state
        page.toolContent
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(GradientBackgroundView(theme: page.theme).ignoresSafeArea())
            .tint(theme.accent)
            .disabled(SelfUpdateController.shared.isPreparingInstallation)
            .environment(\.moduleIsSelected, true)
            .environment(\.workspaceEffects, effects)
            .environment(\.locale, Locale(identifier: selected.localeIdentifier))
            .environment(\.layoutDirection, selected.isRightToLeft ? .rightToLeft : .leftToRight)
            .sheet(isPresented: $state.findingTool) { ToolFinder().environment(state) }
            .navigationTitle(page.title)
            .id(language)
    }
}
