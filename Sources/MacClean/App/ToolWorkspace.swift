import SwiftUI
import MacCleanKit

/// A visit is a position on one timeline. Revisiting a page does not create a
/// second instance of its scan, editor or result list.
struct ToolWorkspace {
    private var visits: [SidebarItem] = [.smartScan]
    private var position = 0
    private(set) var pages: [SidebarItem] = [.smartScan]

    var selected: SidebarItem { visits[position] }
    var previous: SidebarItem? { position > 0 ? visits[position - 1] : nil }
    var next: SidebarItem? { position + 1 < visits.count ? visits[position + 1] : nil }

    var recent: [SidebarItem] {
        var seen: Set<SidebarItem> = [selected]
        return Array(visits.prefix(position).reversed().filter { seen.insert($0).inserted }.prefix(8))
    }

    mutating func show(_ page: SidebarItem) {
        guard page != selected, !page.opensInOwnWindow else { return }
        if !pages.contains(page) { pages.append(page) }
        visits.removeSubrange((position + 1)..<visits.endIndex)
        visits.append(page)
        if visits.count > 51 { visits.removeFirst() }
        position = visits.count - 1
    }

    mutating func step(_ direction: Int) {
        if direction == -1 && previous != nil { position -= 1 }
        if direction == 1 && next != nil { position += 1 }
    }

    mutating func clearHistory() {
        visits = [selected]
        position = 0
    }
}

/// A single binding for the sidebar, URL handler, global shortcuts and menu.
/// Detached tools are launched by ManagerStatus and don't create main-window history.
extension SidebarItem {
    var opensInOwnWindow: Bool { self == .fileBrowser || self == .imageViewer }

    var launchHelp: String {
        opensInOwnWindow ? L10n.tr("在独立窗口打开" + title, "Open " + title + " in its own window") : title
    }

    var scanProvider: (any ScanModule)? {
        switch self {
        case .systemJunk: SystemJunkModule()
        case .mailAttachments: MailAttachmentsModule()
        case .trashBins: TrashBinsModule()
        case .malwareRemoval: MalwareModule(hashesApplications: false)
        case .privacy: PrivacyModule()
        case .optimization: OptimizationModule()
        case .maintenance: MaintenanceModule()
        case .uninstaller: UninstallerModule()
        case .updater: UpdaterModule()
        case .spaceLens: SpaceLensModule()
        case .largeOldFiles: LargeOldFilesModule()
        case .duplicates: DuplicatesModule()
        case .shredder: ShredderModule()
        default: nil
        }
    }

    @MainActor @ViewBuilder var toolContent: some View {
        switch self {
        case .smartScan: SmartScanView()
        case .settings: SettingsPageView()
        case .projectJunk: ProjectJunkView()
        case .diskHogs: DeveloperDataView()
        case .devControl: DeveloperControlView()
        case .aiBuilds: AIBuildsView()
        case .skills: SkillsView()
        case .clips: ClipsView()
        case .archives: ArchivesView()
        case .captures: CapturesView()
        case .menuBar: MenuBarManagementView()
        case .awake: KeepAwakeView()
        case .finderActions: FinderActionsView()
        case .fileBrowser, .imageViewer: EmptyView()
        case .systemJunk: SystemJunkView()
        case .malwareRemoval: MalwareView()
        case .cleanHistory: CleanHistoryView()
        case .mailAttachments: MailAttachmentsView()
        case .trashBins: TrashBinsView()
        case .privacy: PrivacyView()
        case .appPermissions: AppPermissionsView()
        case .wifiNetworks: WiFiNetworksView()
        case .maintenance: MaintenanceView()
        case .optimization: OptimizationView()
        case .updater: UpdaterView()
        case .uninstaller: UninstallerView()
        case .extensions: ExtensionsView()
        case .browserExtensions: BrowserExtensionsView()
        case .unusedApps: UnusedAppsView()
        case .largeOldFiles: LargeOldFilesView()
        case .spaceLens: SpaceLensView()
        case .duplicates: DuplicatesView()
        case .shredder: ShredderView()
        }
    }
}

struct ToolDeck: View {
    @Environment(\.reduceWorkspaceMotion) private var reduced
    let workspace: ToolWorkspace
    let layout: SidebarLayout
    @AppStorage("workspace.showDirectory") private var showDirectory = true

    var body: some View {
        let directory = WorkspaceDirectory(workspace.selected, layout: layout)
        GeometryReader { bounds in
            let side: CGFloat = directory.available && showDirectory && bounds.size.width >= 865
                ? min(185, max(159, bounds.size.width * 0.175)) : 0
            HStack(spacing: 0) {
                if side > 0 {
                    ToolDirectory(directory: directory)
                        .background(Color.managerPanel.opacity(0.42), in: RoundedRectangle(cornerRadius: 16))
                        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.primary.opacity(0.065)))
                        .padding(.leading, 12).padding(.top, 8).padding(.bottom, 17)
                        .frame(width: side)
                }
                ZStack {
                    ForEach(workspace.pages) { page in
                        let visible = workspace.selected == page
                        page.toolContent
                            .frame(width: max(0, bounds.size.width - side), height: bounds.size.height)
                            .environment(\.moduleIsSelected, visible)
                            .disabled(!visible)
                            .allowsHitTesting(visible)
                            .accessibilityElement(children: .contain)
                            .accessibilityHidden(!visible)
                            .animation(reduced ? nil : .easeOut(duration: 0.18)) { layer in
                                layer.opacity(visible ? 1 : 0).offset(y: visible || reduced ? 0 : 5)
                            }
                            .zIndex(visible ? 1 : 0)
                    }
                }.clipped()
            }
        }
    }
}
