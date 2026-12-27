import SwiftUI
import MacCleanKit

public enum SidebarItem: String, CaseIterable, Identifiable, Sendable {
    // Main
    case smartScan = "智能扫描"

    // Cleanup
    case systemJunk = "系统垃圾"
    case mailAttachments = "邮件附件"
    case trashBins = "废纸篓"

    // Protection
    case malwareRemoval = "恶意软件清理"
    case privacy = "隐私清理"
    case wifiNetworks = "已保存的 Wi-Fi"
    case appPermissions = "权限总览"

    // Performance
    case optimization = "优化"
    case maintenance = "维护"

    // Applications
    case uninstaller = "卸载器"
    case unusedApps = "未使用的应用"
    case extensions = "扩展"
    case updater = "应用更新"

    // Files
    case spaceLens = "空间透视"
    case largeOldFiles = "大文件与旧文件"
    case duplicates = "重复文件"
    case shredder = "文件粉碎"
    case browserExtensions = "浏览器扩展"

    // Cleanup, declared last so the ⌘1…⌘9 shortcuts above keep their digits
    case diskHogs = "开发者磁盘占用"
    // Listed under Cleanup (see `section`); declared last so it doesn't
    // shift the Cmd+1...9 shortcuts of the items above.
    case projectJunk = "项目垃圾"
    // Cleanup (declared last so the ⌘1-⌘9 shortcuts, which follow
    // declaration order, keep pointing at the same modules)
    case cleanHistory = "清理历史"

    case skills = "Skill 管理"

    case menuBar = "菜单栏与程序坞"
    case awake = "保持唤醒"
    case captures = "截图管理"
    case clips = "剪贴板管理"
    case archives = "压缩与解压"
    case fileBrowser = "访达增强"
    case finderActions = "右键管理"

    // Footer (pinned below the list, not rendered in any section)
    case settings = "设置"

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .skills: L10n.tr(rawValue, "Skills")
        case .menuBar: L10n.tr(rawValue, "Menu Bar & Dock")
        case .awake: L10n.tr(rawValue, "Keep Awake")
        case .captures: L10n.tr("截图和录屏", "Capture & Record")
        case .clips: L10n.tr(rawValue, "Clipboard")
        case .archives: L10n.tr(rawValue, "Archives")
        case .fileBrowser: L10n.tr(rawValue, "File Browser")
        case .finderActions: L10n.tr(rawValue, "Finder Actions")
        default: L10n.tr(rawValue)
        }
    }

    /// Stable slug used in `macmanager://module/<id>` deep links.
    public var deepLinkID: String {
        switch self {
        case .smartScan: "smart-scan"
        case .systemJunk: "system-junk"
        case .mailAttachments: "mail-attachments"
        case .trashBins: "trash-bins"
        case .malwareRemoval: "malware"
        case .privacy: "privacy"
        case .wifiNetworks: "wifi-networks"
        case .appPermissions: "app-permissions"
        case .optimization: "optimization"
        case .maintenance: "maintenance"
        case .uninstaller: "uninstaller"
        case .extensions: "extensions"
        case .updater: "updater"
        case .spaceLens: "space-lens"
        case .largeOldFiles: "large-old-files"
        case .duplicates: "duplicates"
        case .shredder: "shredder"
        case .browserExtensions: "browser-extensions"
        case .diskHogs: "disk-hogs"
        case .projectJunk: "project-junk"
        case .cleanHistory: "clean-history"
        case .unusedApps: "unused-apps"
        case .skills: "skills"
        case .menuBar: "menu-bar"
        case .awake: "keep-awake"
        case .captures: "captures"
        case .clips: "clips"
        case .archives: "archives"
        case .fileBrowser: "file-browser"
        case .finderActions: "finder-actions"
        case .settings: "settings"
        }
    }

    public init?(deepLinkID: String) {
        guard let match = Self.allCases.first(where: { $0.deepLinkID == deepLinkID }) else { return nil }
        self = match
    }

    var searchAliases: String {
        switch self {
        case .menuBar: "任务栏管理 菜单栏管理 聚合浮窗 图标搜索 Dock 状态栏 快捷键 taskbar shortcuts"
        case .clips: "剪切板 复制 粘贴 clipboard paste"
        case .awake: "防睡眠 常亮 防休眠 咖啡因 caffeine caffeinated keep awake"
        case .captures: "屏幕快照 截屏 截图管理 屏幕录制 GIF 录屏 screenshot recording"
        case .archives: "压缩 解压 zip rar tar 7z"
        case .fileBrowser: "访达 文件管理 双栏 四栏 标签页 finder qspace file browser"
        case .finderActions: "访达 上下文菜单 快速操作 服务 finder right click context menu"
        default: ""
        }
    }

    public var icon: String {
        switch self {
        case .smartScan: "sparkle.magnifyingglass"
        case .systemJunk: "trash.circle"
        case .mailAttachments: "paperclip.circle"
        case .trashBins: "trash"
        case .malwareRemoval: "shield.lefthalf.filled"
        case .privacy: "hand.raised.fill"
        case .wifiNetworks: "wifi"
        case .appPermissions: "lock.shield"
        case .optimization: "gauge.with.dots.needle.67percent"
        case .maintenance: "wrench.and.screwdriver"
        case .uninstaller: "xmark.app"
        case .extensions: "puzzlepiece.extension"
        case .updater: "arrow.triangle.2.circlepath"
        case .spaceLens: "chart.pie"
        case .largeOldFiles: "doc.richtext"
        case .duplicates: "plus.square.on.square"
        case .shredder: "scissors"
        case .browserExtensions: "puzzlepiece"
        case .diskHogs: "externaldrive.badge.xmark"
        case .projectJunk: "shippingbox"
        case .cleanHistory: "arrow.uturn.backward.circle"
        case .unusedApps: "app.badge.checkmark"
        case .skills: "sparkles.rectangle.stack.fill"
        case .menuBar: "menubar.rectangle"
        case .awake: "cup.and.saucer.fill"
        case .captures: "camera.viewfinder"
        case .clips: "doc.on.clipboard"
        case .archives: "archivebox.fill"
        case .fileBrowser: "rectangle.split.2x1"
        case .finderActions: "cursorarrow.click.2"
        case .settings: "gearshape"
        }
    }

    public var theme: ModuleTheme {
        switch self {
        case .smartScan: .smartScan
        case .systemJunk, .mailAttachments, .trashBins, .projectJunk, .diskHogs, .cleanHistory: .cleanup
        case .malwareRemoval, .privacy, .browserExtensions, .wifiNetworks, .appPermissions: .protection
        case .optimization, .maintenance: .performance
        case .uninstaller, .unusedApps, .extensions, .updater, .skills: .applications
        case .spaceLens, .largeOldFiles, .duplicates, .shredder: .files
        case .menuBar, .awake: .performance
        case .captures: .applications
        case .clips, .fileBrowser, .finderActions: .files
        case .archives: .cleanup
        case .settings: .settings
        }
    }

    public var section: SidebarSection {
        switch self {
        case .smartScan, .skills: .main
        case .systemJunk, .mailAttachments, .trashBins, .projectJunk, .diskHogs, .cleanHistory: .cleanup
        case .malwareRemoval, .privacy, .browserExtensions, .wifiNetworks, .appPermissions: .protection
        case .optimization, .maintenance: .performance
        case .uninstaller, .unusedApps, .extensions, .updater: .applications
        case .spaceLens, .largeOldFiles, .duplicates, .shredder: .files
        case .menuBar, .awake, .captures, .clips, .archives, .fileBrowser, .finderActions: .utilities
        case .settings: .main
        }
    }

    /// Modules jumpable via ⌘1…⌘9 (Settings excluded). Order matches
    /// `CaseIterable` / sidebar listing.
    public static var keyboardShortcutItems: [SidebarItem] {
        Array(allCases.filter { $0 != .settings }.prefix(9))
    }

    /// 1-based digit → sidebar item for ⌘1…⌘9. Returns nil out of range.
    public static func item(forShortcutDigit digit: Int) -> SidebarItem? {
        let items = keyboardShortcutItems
        guard digit >= 1, digit <= items.count else { return nil }
        return items[digit - 1]
    }
}

public enum SidebarSection: String, CaseIterable, Identifiable {
    case main = ""
    case utilities = "效率工具"
    case cleanup = "清理"
    case protection = "防护"
    case performance = "性能"
    case applications = "应用"
    case files = "文件"

    public var id: String { rawValue }
    public var title: String { self == .utilities ? L10n.tr(rawValue, "Utilities") : L10n.tr(rawValue) }

    public var items: [SidebarItem] {
        // .settings is pinned to the footer; it never renders inside a section.
        SidebarItem.allCases.filter { $0.section == self && $0 != .settings }
    }
}

public struct SidebarView: View {
    @State private var query = ""
    @AppStorage(AppearanceManager.defaultsKey) private var appearanceRaw = AppearanceMode.dark.rawValue
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("homeTools") private var homeTools = HomeTools.defaults

    private var matches: [SidebarItem] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return SidebarItem.allCases.filter { item in
            item != .settings && (term.isEmpty ||
                [item.title, item.rawValue, item.searchAliases, item.deepLinkID.replacingOccurrences(of: "-", with: " "), item.section.title]
                    .contains { $0.localizedCaseInsensitiveContains(term) })
        }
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
                            selection = first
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

            List(selection: $selection) {
                if query.isEmpty {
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

    private func sidebarRow(_ item: SidebarItem) -> some View {
        Label {
            Text(item.title)
                .fontWeight(item == .smartScan ? .semibold : .regular)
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
            if item != .smartScan {
                Button(HomeTools.toggleTitle(item, homeTools)) {
                    HomeTools.toggle(item, in: &homeTools)
                }
            }
        }
        .tag(item)
    }
}
