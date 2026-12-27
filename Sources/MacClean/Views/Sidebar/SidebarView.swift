import SwiftUI
import MacCleanKit

// Keep the app's public navigation types available to existing callers.
public typealias SidebarItem = MacCleanKit.SidebarItem
public typealias SidebarSection = MacCleanKit.SidebarSection

extension SidebarItem {
    public var theme: ModuleTheme {
        switch self {
        case .smartScan: .smartScan
        case .systemJunk, .mailAttachments, .trashBins, .projectJunk, .cleanHistory: .cleanup
        case .malwareRemoval, .privacy, .browserExtensions, .wifiNetworks, .appPermissions: .protection
        case .optimization, .maintenance: .performance
        case .uninstaller, .unusedApps, .extensions, .updater, .diskHogs, .skills, .aiBuilds, .devControl: .applications
        case .spaceLens, .largeOldFiles, .duplicates, .shredder: .files
        case .menuBar, .awake: .performance
        case .captures: .applications
        case .clips, .fileBrowser, .finderActions: .files
        case .archives: .cleanup
        case .settings: .settings
        }
    }
}

public struct SidebarView: View {
    @State private var query = ""
    @AppStorage(AppearanceManager.defaultsKey) private var appearanceRaw = AppearanceMode.dark.rawValue
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(MenuQuickTools.key, store: SharedAppState.defaults) private var menuTools = MenuQuickTools.defaults
    @AppStorage("homeTools") private var homeTools = HomeTools.defaults

    private var term: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var matches: [SidebarItem] {
        let text = term
        guard !text.isEmpty else { return SidebarSection.allCases.flatMap(\.items) }
        var direct: [SidebarItem] = []
        var related: [SidebarItem] = []
        for item in SidebarItem.allCases where item != .settings {
            // A search for “AI” should open AI builds before mail or maintenance.
            let names = [item.title, item.rawValue, item.deepLinkID]
            if names.contains(where: { $0.range(of: text, options: [.caseInsensitive, .anchored]) != nil }) {
                direct.append(item)
            } else {
                let aliases = [item.searchAliases, item.deepLinkID.replacingOccurrences(of: "-", with: " "), item.section.title]
                if (names + aliases).contains(where: { $0.localizedCaseInsensitiveContains(text) }) {
                    related.append(item)
                }
            }
        }
        return direct + related
    }

    private var visibleSelection: Binding<SidebarItem?> {
        Binding(
            get: { term.isEmpty ? selection?.sidebarParent : selection },
            set: { selection = $0 }
        )
    }

    @Binding var selection: SidebarItem?
    /// Sections the user has collapsed. Native `.sidebar` Sections only reveal
    /// a collapse chevron on hover and don't fold on a title click, so we render
    /// our own header rows with an always-visible chevron that fold on tap.
    @State private var collapsedSections: Set<SidebarSection> = []

    public init(selection: Binding<SidebarItem?>) {
        self._selection = selection
    }

    public var body: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(L10n.tr("搜索工具", "Search tools", "Поиск инструментов"), text: $query)
                    .textFieldStyle(.plain)
                    .onSubmit {
                        if let first = matches.first {
                            if first == .fileBrowser { ManagerStatus.shared.open(first) }
                            else { selection = first }
                            query = ""
                        }
                    }
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text(L10n.tr("清空", "Clear", "Очистить")))
                }
            }
            .padding(8)
            .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 9))
            .padding(.horizontal, 12).padding(.vertical, 8)

            List(selection: visibleSelection) {
                if term.isEmpty {
                    ForEach(SidebarSection.allCases) { section in
                        if section != .main { sectionHeader(section) }
                        if !collapsedSections.contains(section) {
                            ForEach(section.items) { item in sidebarRow(item) }
                        }
                    }
                } else {
                    ForEach(matches) { item in sidebarRow(item) }
                    if matches.isEmpty {
                        Text(L10n.tr("没有匹配的工具", "No matching tools", "Нет совпадений"))
                            .foregroundStyle(.secondary).selectionDisabled()
                    }
                }
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)

            Divider().opacity(0.4)

            settingsFooter
        }
        .background {
            Color(light: Color(red: 0.915, green: 0.94, blue: 0.975),
                  dark: Color(red: 0.098, green: 0.12, blue: 0.185))
                .ignoresSafeArea()
        }
        .frame(
            minWidth: AppLanguage.current.resolved == .de ? 250 : 210,
            idealWidth: AppLanguage.current.resolved == .de ? 260 : 225
        )
    }

    /// A collapsible section header: always-visible leading chevron + title;
    /// the whole row folds/unfolds the section on tap. Not selectable (it isn't
    /// a module), so clicking it never changes the detail pane.
    private func sectionHeader(_ section: SidebarSection) -> some View {
        let isCollapsed = collapsedSections.contains(section)
        return HStack(spacing: 6) {
            Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.secondary)
                .frame(width: 14)
            Text(section.title.uppercased())
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(.top, 6)
        .contentShape(Rectangle())
        .onTapGesture {
            withAnimation(.easeInOut(duration: 0.18)) {
                if isCollapsed { collapsedSections.remove(section) }
                else { collapsedSections.insert(section) }
            }
        }
        .selectionDisabled()
        .listRowSeparator(.hidden)
    }

    private func setAppearance(_ mode: AppearanceMode) {
        appearanceRaw = mode.rawValue
        AppearanceManager.apply(mode)
    }

    private var settingsFooter: some View {
        let target: AppearanceMode = colorScheme == .dark ? .light : .dark
        let hint = L10n.tr("切换至" + target.label + "，右键选择跟随系统", "Switch to " + target.label + ". Right-click for System.")
        return HStack(spacing: 4) {
            Button { selection = .settings } label: {
                HStack(spacing: 7) {
                    Image(systemName: "gearshape")
                        .foregroundStyle(selection == .settings ? Color.accentColor : Color.secondary)
                    Text(L10n.tr("设置", "Settings", "Настройки")).font(.system(size: 13, weight: .medium))
                    Spacer(minLength: 0)
                    Text("v\(SelfUpdateController.shared.installedVersion)")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                }
                .padding(.horizontal, 9).frame(height: 33)
                .background(selection == .settings ? Color.primary.opacity(0.09) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 8))
                .contentShape(Rectangle())
            }.buttonStyle(.plain)
            Button { setAppearance(target) } label: {
                Image(systemName: target == .light ? "sun.max.fill" : "moon.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(target == .light ? Color.orange : Color.indigo)
                    .frame(width: 30, height: 30)
                    .background(.primary.opacity(0.065), in: Circle())
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain).help(hint).accessibilityLabel(hint)
            .contextMenu {
                ForEach(AppearanceMode.allCases) { mode in
                    Button { setAppearance(mode) } label: {
                        if appearanceRaw == mode.rawValue {
                            Label(mode.label, systemImage: "checkmark")
                        } else { Text(mode.label) }
                    }
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
    }

    @ViewBuilder
    private func sidebarRow(_ item: SidebarItem) -> some View {
        if item == .fileBrowser {
            Button { ManagerStatus.shared.open(item) } label: {
                rowLabel(item)
            }
            .buttonStyle(.plain)
            .selectionDisabled()
            .help(L10n.tr("在独立窗口打开访达增强", "Open File Browser in its own window"))
        } else {
            rowLabel(item).tag(item)
        }
    }

    private func rowLabel(_ item: SidebarItem) -> some View {
        Label {
            HStack(spacing: 5) {
                Text(item.title)
                    .fontWeight(item == .smartScan ? .semibold : .regular)
                if item == .fileBrowser {
                    Image(systemName: "arrow.up.right.square").font(.caption).foregroundStyle(.secondary)
                }
            }
        } icon: {
            ToolGlyph(item: item, size: 21)
        }
        .padding(.vertical, 3)
        .help(item.title)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(item.title)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.trailing, 14)
        .overlay(alignment: .trailing) {
            if HomeTools.items(homeTools).contains(item) {
                Image(systemName: "pin.fill").font(.caption2).foregroundStyle(.secondary).allowsHitTesting(false)
            }
        }
        .contentShape(Rectangle())
        .contextMenu {
            Button(MenuQuickTools.items(menuTools).contains(item)
                   ? L10n.tr("从 M 面板移除", "Remove from M panel")
                   : L10n.tr("添加到 M 面板", "Add to M panel")) {
                menuTools = MenuQuickTools.toggling(item, in: menuTools)
            }
            if item != .smartScan {
                Button(HomeTools.toggleTitle(item, homeTools)) {
                    HomeTools.toggle(item, in: &homeTools)
                }
            }
        }
    }
}
