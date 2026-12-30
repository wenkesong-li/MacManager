import SwiftUI
import MacCleanKit

struct ContentView: View {
    @Environment(AppState.self) private var state

    private var direction: LayoutDirection {
        AppLanguage.current.isRightToLeft ? .rightToLeft : .leftToRight
    }

    @AppStorage(ManagerTheme.key) private var theme: ManagerTheme = .polar
    @AppStorage("sidebar.layout.v1") private var layout = SidebarLayout()
    @Environment(\.accessibilityReduceMotion) private var systemReduced
    @AppStorage(ManagerTheme.materialKey) private var glass = ManagerTheme.defaultMaterial
    @AppStorage("workspaceEffects") private var motion = true
    private var reduceMotion: Bool { systemReduced || !motion }

    var body: some View {
        @Bindable var state = state
        // Keep the same ToolDeck mounted while navigation moves to a new edge.
        // Recreating it would discard selections, drafts and in-flight scans.
        let stack = theme == .dawn ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
        stack {
            WorkspaceDock(layout: layout, drawer: $state.toolDrawerPresented)
                .frame(width: theme == .dawn ? nil : (theme == .glacier ? 185 : 90),
                       height: theme == .dawn ? 58 : nil)
                .background(WindowHandle())
            ZStack(alignment: .leading) {
                VStack(spacing: 0) {
                    commandBar
                    ToolDeck(workspace: state.workspace, layout: layout)
                }
                .disabled(state.toolDrawerPresented)
                .allowsHitTesting(!state.toolDrawerPresented)
                .accessibilityHidden(state.toolDrawerPresented)
                if state.toolDrawerPresented {
                    Color.black.opacity(0.19)
                        .onTapGesture { state.toolDrawerPresented = false }
                        .accessibilityHidden(true)
                    VStack(spacing: 0) {
                        HStack {
                            Text(L10n.tr("全部工具", "All tools")).font(.headline)
                            Spacer()
                            Button { state.toolDrawerPresented = false } label: { ManagerSymbol("xmark") }
                                .buttonStyle(ToolIconStyle(compact: true))
                                .keyboardShortcut(.cancelAction)
                                .accessibilityLabel(L10n.tr("关闭", "Close"))
                        }.padding(.horizontal, 16).frame(height: 44)
                        SidebarView(selection: Binding(get: { state.selectedSidebarItem }, set: {
                            state.selectedSidebarItem = $0
                            state.toolDrawerPresented = false
                        }))
                    }
                    .frame(width: 302)
                    .background(Color.managerPanel)
                    .clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 17, style: .continuous)
                            .strokeBorder(.primary.opacity(0.11)).allowsHitTesting(false)
                    }
                    .shadow(color: .black.opacity(0.19), radius: 20, x: 3, y: 9)
                    .padding(8)
                    .transition(reduceMotion ? .opacity : .move(edge: .leading).combined(with: .opacity))
                }
            }.clipped()
        }
        .background { GradientBackgroundView(theme: state.workspace.selected.theme) }
        .onChange(of: glass) { _, _ in AppearanceManager.publish(theme: theme) }
        .onChange(of: theme, initial: true) { _, value in
            AppearanceManager.publish(theme: value)
        }
        .ignoresSafeArea(.container, edges: .top)
        .animation(reduceMotion ? nil : .snappy(duration: 0.23), value: state.toolDrawerPresented)
        .onChange(of: state.findingTool) { _, showing in if showing { state.toolDrawerPresented = false } }
        .onChange(of: state.workspace.selected) { _, page in
            state.toolDrawerPresented = false
            if page == .smartScan { ManagerStatus.shared.scheduleUpdateCheck() }
            HomeToolSuggestions.shared.record(page)
        }
        .onDisappear { state.toolDrawerPresented = false }
        .environment(\.layoutDirection, direction)
        .navigationTitle(MCConstants.appName)
        .tint(theme.accent)
        .sheet(isPresented: $state.findingTool) {
            ToolFinder().environment(state).environment(\.layoutDirection, direction)
        }
        .background(MainWindowRegistration())
        .modifier(UpgradePresentation(direction: direction))
        .environment(\.workspaceEffects, motion)
    }

    private var commandBar: some View {
        let entry = state.workspace.selected
        let directory = WorkspaceDirectory(entry, layout: layout)
        return HStack(spacing: 8) {
            HStack(spacing: 1) {
                historyButton(-1)
                historyButton(1)
            }
            .labelStyle(.iconOnly).buttonStyle(ToolIconStyle(compact: true))
            .padding(2)
            .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            if !directory.available {
                if theme != .dawn {
                    Text(theme == .glacier ? entry.sidebarParent.sidebarTitle : MCConstants.appName)
                        .font(.system(size: 15, weight: .bold, design: .rounded)).lineLimit(1)
                        .padding(.leading, 6)
                }
            } else {
                ChapterButton(directory: directory)
            }
            Spacer(minLength: 0)
            if theme != .glacier {
                ViewThatFits(in: .horizontal) {
                    finderButton(compact: false).frame(width: directory.available ? 288 : 318)
                    finderButton(compact: false).frame(width: 218)
                    finderButton(compact: true)
                }
                Spacer(minLength: 0)
            }
            commands(for: entry)
                .fixedSize(horizontal: true, vertical: false)
                .layoutPriority(1)
        }
        .padding(.horizontal, 20)
        // AppKit keeps the traffic-light controls on the left when the rail moves right.
        .padding(.trailing, direction == .rightToLeft && theme != .dawn ? 72 : 0)
        .frame(height: theme == .dawn ? 42 : 54)
        .background(WindowHandle())
    }

    private func commands(for entry: SidebarItem) -> some View {
        HStack(spacing: 3) {
            if entry != .smartScan && entry != .settings {
                Button { ManagerStatus.shared.openTool(entry) } label: {
                    ManagerSymbol("arrow.up.right.square")
                }
                .buttonStyle(ToolIconStyle(compact: true))
                .accessibilityLabel(L10n.tr("在独立窗口打开", "Open in separate window"))
                .help(L10n.tr("在独立窗口打开", "Open in separate window"))
            }
            UpdateBadge()
            ThemeSwitcher()
            Divider().frame(height: 16).padding(.horizontal, 3)
            // Use the native menu label so AppKit resolves the template at
            // menu-control size instead of expanding an imported vector.
            recentMenu
                .labelStyle(.iconOnly).menuStyle(.borderlessButton).menuIndicator(.hidden)
                .fixedSize().frame(width: 30, height: 30)
                .modifier(ToolFeedback(radius: 8, tint: .managerAccent))
            CleanupPermissionsButton()
                .labelStyle(.iconOnly).buttonStyle(ToolIconStyle(compact: true))
                .help(L10n.tr("检查权限", "Check permissions"))
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
        .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }

    private func finderButton(compact: Bool) -> some View {
        Button { state.findingTool = true } label: {
            HStack(spacing: 9) {
                ManagerSymbol("magnifyingglass").fontWeight(.medium)
                if !compact {
                    ViewThatFits(in: .horizontal) {
                        Text(L10n.tr("搜索工具与功能", "Find tools and actions")).fixedSize()
                        Text(L10n.tr("搜索工具", "Find tools")).fixedSize()
                        Text(L10n.tr("搜索工具", "Find tools")).lineLimit(1).minimumScaleFactor(0.85)
                    }
                    Spacer(minLength: 4)
                    if let key = ShortcutCenter.shared.active(.toolFinder) {
                        Text(key.display).font(.system(size: 11, weight: .medium)).fixedSize()
                            .padding(.horizontal, 5).padding(.vertical, 2)
                            .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 5))
                    }
                }
            }
            .padding(.horizontal, compact ? 6 : 12)
            .frame(maxWidth: compact ? 32 : .infinity, minHeight: 32)
            .foregroundStyle(Color.managerMuted)
            .background(Color.managerPanel.opacity(0.68), in: RoundedRectangle(cornerRadius: 11))
            .overlay { RoundedRectangle(cornerRadius: 11).strokeBorder(.primary.opacity(0.09)) }
            .contentShape(Rectangle())
        }
        .buttonStyle(NavigationButtonStyle(tint: .managerAccent, radius: 11))
        .accessibilityLabel(DesktopShortcut.toolFinder.title)
        .help(DesktopShortcut.toolFinder.title)
    }

    private func historyButton(_ step: Int) -> some View {
        let back = step < 0
        let name = back ? L10n.tr("后退", "Back") : L10n.tr("前进", "Forward")
        let destination = back ? state.workspace.previous : state.workspace.next
        return Button { state.workspace.step(step) } label: {
            Label(name, managerSymbol: back ? "chevron.backward" : "chevron.forward")
        }
        .help(destination?.title ?? name)
        .disabled(destination == nil)
    }

    private var recentMenu: some View {
        let label = L10n.tr("最近使用的工具", "Recent tools")
        return Menu {
            ForEach(state.workspace.recent) { page in
                Button { state.workspace.show(page) } label: {
                    Label(page.title, systemImage: page.icon)
                }
            }
            if state.workspace.recent.isEmpty {
                Text(L10n.tr("暂无其他工具", "No other tools yet"))
            }
            Divider()
            Button(L10n.tr("清除导航历史", "Clear navigation history")) {
                state.workspace.clearHistory()
            }
            .disabled(state.workspace.previous == nil && state.workspace.next == nil)
        } label: { Label(label, systemImage: "clock.arrow.circlepath") }
        .accessibilityLabel(label)
        .help(label)
    }
}

private struct UpdateBadge: View {
    @Environment(\.reduceWorkspaceMotion) private var reduced
    private let installer = SelfUpdateController.shared
    private let fallback = UpdateCoordinator.shared

    private var version: String? {
        installer.usesInAppUpdates ? installer.availableVersion : fallback.availableUpdate?.version
    }

    var body: some View {
        Group {
            if let version {
                let description = L10n.tr("发现新版本", "Update available", "Доступно обновление") + " · " + version
                Button {
                    if installer.usesInAppUpdates {
                        installer.checkForUpdates()
                    } else {
                        fallback.pendingUpdate = fallback.availableUpdate
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 15, weight: .semibold))
                        Text(verbatim: "v" + version)
                            .monospacedDigit().lineLimit(1).truncationMode(.tail)
                            .frame(maxWidth: 82)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }
                .buttonStyle(ToolActionStyle(.primary, compact: true))
                .disabled(installer.usesInAppUpdates && !installer.canCheckForUpdates)
                .accessibilityLabel(description)
                .accessibilityIdentifier("main.availableUpdate")
                .help(description)
                .padding(.trailing, 5)
                .transition(reduced ? .opacity : .scale(scale: 0.9).combined(with: .opacity))
            }
        }
        .animation(reduced ? nil : .snappy(duration: 0.22), value: version)
    }
}

private struct MainWindowRegistration: NSViewRepresentable {
    final class Anchor: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            register()
        }

        func register() {
            guard let window else { return }
            ManagerStatus.shared.track(window)
            if window.title != MCConstants.appName { window.title = MCConstants.appName }
            window.titleVisibility = .hidden
        }
    }

    func makeNSView(context: Context) -> Anchor { Anchor() }

    func updateNSView(_ view: Anchor, context: Context) {
        DispatchQueue.main.async { [weak view] in view?.register() }
    }
}

private struct UpgradePresentation: ViewModifier {
    let direction: LayoutDirection
    @Environment(\.scenePhase) private var phase
    @State private var updates = UpdateCoordinator.shared
    @State private var installer = SelfUpdateController.shared

    func body(content: Content) -> some View {
        content
            .disabled(installer.isPreparingInstallation)
            .overlay {
                if installer.isPreparingInstallation {
                    SelfUpdatePreparationOverlay(
                        canCancel: installer.canCancelPreparation,
                        onCancel: installer.cancelPreparation
                    )
                    .environment(\.layoutDirection, direction)
                }
            }
            .task(id: phase) {
                guard phase == .active, !installer.usesInAppUpdates else { return }
                do { try await Task.sleep(for: .seconds(3)) } catch { return }
                await updates.runCheckIfDue()
            }
            .alert(
                L10n.tr("发现新版本", "Update available", "Доступно обновление"),
                isPresented: Binding(get: { updates.pendingUpdate != nil },
                                     set: { if !$0 { updates.dismiss() } }),
                presenting: updates.pendingUpdate
            ) { update in
                Button(actionLabel(update.action)) { updates.performPrimaryAction() }
                Button(L10n.tr("跳过此版本", "Skip This Version", "Пропустить эту версию")) {
                    updates.skip(update.version)
                }
                Button(L10n.tr("稍后", "Later", "Позже"), role: .cancel) { updates.dismiss() }
            } message: { update in
                Text(message(update))
            }
    }

    private func actionLabel(_ action: UpdateAction) -> String {
        switch action {
        case .brewCommand: L10n.tr("复制升级命令", "Copy Upgrade Command", "Скопировать команду обновления")
        case .openRelease: L10n.tr("下载", "Download", "Загрузить")
        }
    }

    private func message(_ update: UpdateCoordinator.PendingUpdate) -> String {
        let version = update.version
        let title = L10n.format("Mac Manager \(version) 已发布。", "Mac Manager \(version) is available.",
                            "Доступна версия Mac Manager \(version).")
        guard case let .brewCommand(command) = update.action else { return title }
        return [title, L10n.tr("使用 Homebrew 升级", "Upgrade with Homebrew", "Обновить через Homebrew"), command]
            .joined(separator: "\n")
    }
}

private struct WindowHandle: NSViewRepresentable {
    final class Handle: NSView {
        override var mouseDownCanMoveWindow: Bool { true }
        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 { window?.performZoom(nil) }
            else { window?.performDrag(with: event) }
        }
    }
    func makeNSView(context: Context) -> NSView { Handle() }
    func updateNSView(_ view: NSView, context: Context) {}
}
