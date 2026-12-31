import SwiftUI
import AppKit
import ServiceManagement
import MacCleanKit

enum SettingsAnchor: Hashable {
    case launch, readout, health, alerts, appearance, language, exclusions, preserved, database
    case disk, recording, accessibility, microphone, clipboard, automation, login, widget, folder
    case updates, about, shortcuts(ShortcutCategory)
}

/// Reserve the full width of a localized control. When the label no longer
/// fits beside it, keep the same control on the next line so a resize won't
/// interrupt shortcut recording, typing, or keyboard focus.
struct SettingsPairLayout: Layout {
    var minimumLabelWidth: CGFloat = 232
    var spacing: CGFloat = 12

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let frames = frames(width: proposal.width, subviews: subviews)
        return frames.reduce(CGRect.null) { $0.union($1) }.size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (child, frame) in zip(subviews, frames(width: bounds.width, subviews: subviews)) {
            child.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                        anchor: .topLeading, proposal: ProposedViewSize(frame.size))
        }
    }

    private func frames(width: CGFloat?, subviews: Subviews) -> [CGRect] {
        guard subviews.count == 2 else { return [] }
        let control = subviews[1].sizeThatFits(.unspecified)
        let available: CGFloat
        if let width, width.isFinite {
            available = max(0, width)
        } else {
            available = max(minimumLabelWidth, subviews[0].sizeThatFits(.unspecified).width)
                + spacing + control.width
        }
        let stacked = available < minimumLabelWidth + spacing + control.width
        let labelWidth = stacked ? available : available - spacing - control.width
        let label = subviews[0].sizeThatFits(ProposedViewSize(width: labelWidth, height: nil))
        if stacked {
            let action = subviews[1].sizeThatFits(ProposedViewSize(width: available, height: nil))
            return [
                CGRect(x: 0, y: 0, width: available, height: label.height),
                CGRect(x: 0, y: label.height + 7, width: min(available, action.width), height: action.height)
            ]
        }
        let height = max(label.height, control.height)
        return [
            CGRect(x: 0, y: (height - label.height) / 2, width: labelWidth, height: label.height),
            CGRect(x: available - control.width, y: (height - control.height) / 2,
                   width: control.width, height: control.height)
        ]
    }
}

struct SettingsPageView: View {
    @Environment(AppState.self) private var state

    enum UpdateUIState: Equatable {
        case idle
        case checking
        case upToDate
        case available(version: String, url: URL)
        case failed(message: String)
    }

    @AppStorage(LoginPresentation.key) private var loginPresentation = LoginPresentation.background
    @AppStorage("showMenuBarWidget") private var showMenuBarWidget = false
    @AppStorage(MenuReadout.hoverKey, store: SharedAppState.defaults) private var hoverStatus = true
    @AppStorage("launchAtLogin") private var launchAtLogin = false
    @AppStorage("removeBackgroundColors") private var removeBackgroundColors = false
    @AppStorage("automaticUpdateChecks") private var automaticUpdateChecks = true
    @AppStorage("lastUpdateCheckDate") private var lastUpdateCheckTimestamp: Double = 0
    @AppStorage(AppLanguage.defaultsKey, store: SharedAppState.defaults) private var appLanguageRaw = AppLanguage.system.rawValue
    @AppStorage(HealthAlertSettings.memoryPressureAlertKey, store: SharedAppState.defaults) private var memoryPressureAlert = true
    @AppStorage(HealthAlertSettings.swapAlertThresholdKey, store: SharedAppState.defaults) private var swapAlertThresholdGB = 0
    @State private var selfUpdater = SelfUpdateController.shared
    @State private var launcher = MenuBarLauncher.shared
    @State private var loginLauncher = LaunchAtLoginManager.shared
    @State private var updateState: UpdateUIState = .idle
    @State private var keptLanguages: Set<String> = []
    @State private var selectable: [(name: String, lprojs: [String])] = []
    @State private var languageSearch: String = ""
    @State private var excludedFolders: [String] = FolderExclusionPreferences.paths
    @State private var exclusionError: String?
    @State private var malwareSignatures: MalwareSignatureSummary?
    @State private var bazaarKeyDraft = ""
    @State private var bazaarHasKey = false
    @State private var bazaarUpdating = false
    @State private var bazaarMessage: String?

    /// Selectable languages filtered by the search field (case-insensitive).
    private var filteredLanguages: [(name: String, lprojs: [String])] {
        guard !languageSearch.isEmpty else { return selectable }
        return selectable.filter { $0.name.localizedCaseInsensitiveContains(languageSearch) }
    }

    private enum Pane: CaseIterable {
        case general, interface, shortcuts, cleanup, protection, permissions, about

        var label: String {
            switch self {
            case .general: L10n.tr("通用", "General", "Основные")
            case .interface: L10n.tr("界面", "Interface", "Интерфейс")
            case .shortcuts: L10n.tr("快捷键", "Shortcuts")
            case .cleanup: L10n.tr("清理", "Cleanup", "Очистка")
            case .protection: L10n.tr("防护", "Protection", "Защита")
            case .permissions: L10n.tr("权限检查", "Permissions", "Доступ")
            case .about: L10n.tr("关于与更新", "About & updates", "О программе")
            }
        }

        var heading: String {
            switch self {
            case .general: L10n.tr("启动与菜单栏", "Startup & menu bar", "Запуск и строка меню")
            case .interface: L10n.tr("界面与动效", "Appearance & motion", "Оформление и анимация")
            case .shortcuts: L10n.tr("键盘操作", "Keyboard shortcuts", "Сочетания клавиш")
            case .cleanup: L10n.tr("清理规则", "Cleanup rules", "Правила очистки")
            case .protection: L10n.tr("威胁防护", "Threat protection", "Защита от угроз")
            case .permissions: L10n.tr("安全授权", "Access & permissions", "Разрешения")
            case .about: label
            }
        }

        var symbol: String {
            switch self {
            case .general: "power"
            case .interface: "paintpalette"
            case .shortcuts: "keyboard"
            case .cleanup: "tray.full"
            case .protection: "shield"
            case .permissions: "lock.shield"
            case .about: "info.circle"
            }
        }

        var subtitle: String {
            switch self {
            case .general: L10n.tr("设置启动方式、菜单栏和系统提醒", "Manage startup, menu bar and health alerts", "Запуск, строка меню и уведомления")
            case .interface: L10n.tr("设置主题、透明度、动态效果和界面语言", "Adjust the theme, transparency, motion and language", "Оформление, анимация и язык приложения")
            case .shortcuts: L10n.tr("为常用操作和每个工具页面设置快捷键", "Assign shortcuts to actions and tool pages")
            case .cleanup: L10n.tr("指定清理时要保留的文件夹和语言", "Choose folders and languages to keep", "Папки и языки, сохраняемые при очистке")
            case .protection: L10n.tr("查看和更新恶意软件特征库", "Review and update malware signatures", "Просмотр и обновление баз сигнатур")
            case .permissions: L10n.tr("查看各项功能需要的系统权限", "Review system permissions for each tool", "Системные разрешения инструментов")
            case .about: L10n.tr("检查版本更新，查看发行说明和项目资料", "Check for updates, release notes and project links", "Обновления, история версий и ссылки")
            }
        }
    }

    private enum Chapter: CaseIterable {
        case workspace, safety, application

        var title: String {
            switch self {
            case .workspace: L10n.tr("工作区", "Workspace", "Рабочее пространство")
            case .safety: L10n.tr("系统管理", "System", "Система")
            case .application: L10n.tr("应用信息", "Application", "Приложение")
            }
        }

        var panes: [Pane] {
            switch self {
            case .workspace: [.general, .interface, .shortcuts]
            case .safety: [.cleanup, .permissions, .protection]
            case .application: [.about]
            }
        }
    }

    @Namespace private var selectedTrack
    @Environment(\.reduceWorkspaceMotion) private var reduced
    @State private var pane: Pane = .general
    private var accent: Color { .managerAccent }

    @State private var search = ""
    @State private var destination: SettingsAnchor?
    @State private var focusedGroup: ShortcutCategory?

    private struct Match: Identifiable {
        let pane: Pane
        let title: String
        let id: SettingsAnchor
        let keywords: String

        init(_ pane: Pane, _ title: String, _ id: SettingsAnchor, _ keywords: String) {
            self.pane = pane
            self.title = title
            self.id = id
            self.keywords = keywords
        }
    }

    private var term: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var matches: [Match] {
        guard !term.isEmpty else { return [] }
        var items: [Match] = [
            Match(.general, L10n.tr("登录与启动", "Login and startup"), .launch, "开机 自启动 后台启动 登录时启动 主窗口 login startup background"),
            Match(.general, L10n.tr("菜单栏与悬停预览", "Menu bar and hover preview"), .readout, "任务栏 小组件 内存 磁盘 网速 指标 RAM CPU GPU menu widget"),
            Match(.general, L10n.tr("运行诊断", "App health"), .health, "卡死 卡顿 进程 监控 重启 性能浮窗 hang crash restart CPU"),
            Match(.general, HealthAlertStrings.sectionTitle, .alerts, "内存 交换空间 提醒 通知 pressure swap notifications"),
            Match(.interface, L10n.tr("外观与主题", "Appearance"), .appearance, "昵称 名字 我的 Mac 名称 nickname rename 动效 动画 动态效果 配色 毛玻璃 不透明度 透明 背景 深色 浅色 白天 黑夜 夜间 自动 跟随系统 主题 极夜 冰川 晨曦 appearance motion animations dark light theme polar night dawn glacier glass"),
            Match(.interface, L10n.tr("界面语言", "Interface language"), .language, "中文 英文 language"),
            Match(.cleanup, L10n.tr("排除文件夹", "Excluded folders"), .exclusions, "白名单 忽略目录 排除路径 保护 ignore excluded folders"),
            Match(.cleanup, L10n.tr("保留语言文件", "Preserved languages"), .preserved, "语言清理 lproj languages"),
            Match(.protection, L10n.tr("恶意软件特征库", "Malware signatures"), .database, "安全 病毒 更新 密钥 MalwareBazaar XProtect"),
            Match(.permissions, L10n.tr("完全磁盘访问权限", "Full Disk Access"), .disk, "清理 访达 full disk"),
            Match(.permissions, L10n.tr("屏幕录制", "Screen recording"), .recording, "截图 截屏 录屏 识字 OCR 翻译 录屏权限 screenshot capture recording"),
            Match(.permissions, MenuShelf.permissionName, .accessibility, "辅助功能 菜单栏 图标 accessibility"),
            Match(.permissions, L10n.tr("剪贴板历史", "Clipboard history"), .clipboard, "剪切板 粘贴 paste clipboard"),
            Match(.permissions, L10n.tr("自动化", "Automation"), .automation, "登录项 系统事件 automation"),
            Match(.permissions, L10n.tr("登录时启动", "Launch at login"), .login, "开机自启 登录项 login"),
            Match(.permissions, L10n.tr("菜单栏小组件", "Menu bar widget"), .widget, "监控 status widget"),
            Match(.permissions, L10n.tr("文件夹读写", "Folder access"), .folder, "保存位置 截图 归档 压缩 解压 folder access"),
            Match(.about, L10n.tr("软件更新", "Software updates"), .updates, "版本 检查更新 自动更新 在线更新 升级 version updates Sparkle \(L10n.tr("检查更新", "Check for Updates"))"),
            Match(.about, L10n.tr("项目资料与许可声明", "Project and licenses"), .about, "授权 声明 版权 开源协议 源代码 发行说明 GitHub License OCR 文可颂 wenkesong-li author repositories \(ProjectStrings.author) \(ProjectStrings.authorProjects) \(ProjectStrings.repository) \(ProjectStrings.guide)")
        ]
        if #available(macOS 15, *) {
            items.append(Match(.permissions, L10n.tr("麦克风", "Microphone"), .microphone, "录屏 录音 声音 audio microphone"))
        }
        for group in ShortcutCategory.groups(for: DesktopShortcut.all) {
            let terms = group.actions.map { $0.title + " " + $0.id }.joined(separator: " ")
            items.append(Match(.shortcuts, group.category.title, .shortcuts(group.category), terms))
        }
        let words = term.split(whereSeparator: { $0.isWhitespace })
        return items.filter { item in
            let text = [item.title, item.pane.label, item.pane.heading, item.keywords].joined(separator: " ")
            return words.allSatisfy { text.localizedCaseInsensitiveContains(String($0)) }
        }
    }

    private func open(_ section: Pane, at anchor: SettingsAnchor? = nil) {
        search = ""
        destination = anchor
        if case .shortcuts(let category) = anchor { focusedGroup = category }
        else { focusedGroup = nil }
        pane = section
    }

    private func directoryWidth(available: CGFloat) -> CGFloat {
        let font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        let longest = Pane.allCases.map {
            ceil(($0.heading as NSString).size(withAttributes: [.font: font]).width)
        }.max() ?? 0
        // Account for shelf insets, row padding, icon, spacing and a visible scrollbar.
        let scroller = NSScroller.preferredScrollerStyle == .legacy
            ? NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy) : 0
        let preferred = longest + 24 + 18 + 21 + 8 + 5 + scroller
        return min(max(186, preferred), 268, available - 572)
    }

    var body: some View {
        GeometryReader { area in
            let compact = area.size.width < 758
            let inset: CGFloat = compact ? 14 : 20
            HStack(alignment: .top, spacing: 20) {
                if !compact {
                    directory
                        .frame(width: directoryWidth(available: area.size.width))
                }
                // This column stays mounted across width changes so an editor
                // or shortcut recorder keeps its active selection.
                VStack(alignment: .leading, spacing: 12) {
                    if compact { compactHeader }
                    if term.isEmpty {
                        paneHeader(compact: compact)
                        settingsContent
                    } else {
                        HStack(spacing: 8) {
                            Text(L10n.tr("搜索结果", "Search results"))
                                .font(.title3.bold()).accessibilityAddTraits(.isHeader)
                            Text("\(matches.count)").font(.callout.monospacedDigit())
                                .foregroundStyle(Color.managerMuted)
                            Spacer()
                            Button(L10n.tr("返回设置", "Back to settings")) { search = "" }
                                .buttonStyle(ToolActionStyle(.secondary, compact: true))
                        }
                        searchResults
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .padding(.horizontal, inset).padding(.top, compact ? 10 : 16).padding(.bottom, 12)
            .frame(maxWidth: 1120)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .tint(accent)
        .onChange(of: state.shortcutSource, initial: true) { _, source in
            if source != nil { open(.shortcuts) }
        }
        .onAppear {
            launchAtLogin = loginLauncher.refreshStatus()
            keptLanguages = LanguagePreferences.userKept
            selectable = LanguagePreferences.selectableLanguages()
            excludedFolders = FolderExclusionPreferences.paths
            refreshMalwareSignatures()
            Task.detached(priority: .userInitiated) {
                let found = LanguageScanner().discoverLproj(in: LanguageScanner.defaultRoots)
                await MainActor.run {
                    LanguagePreferences.discoveredLproj = found
                    selectable = LanguagePreferences.selectableLanguages()
                }
            }
        }
    }

    private var settingsContent: some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    switch pane {
                    case .general:
                        generalSection.id(SettingsAnchor.launch)
                        menuBarSection.id(SettingsAnchor.readout)
                        card(L10n.tr("运行诊断", "App health")) {
                            HealthSettings()
                        }.id(SettingsAnchor.health)
                        alertsSection.id(SettingsAnchor.alerts)
                    case .interface:
                        appearanceSection.id(SettingsAnchor.appearance)
                        interfaceLanguageSection.id(SettingsAnchor.language)
                    case .shortcuts:
                        ShortcutSettingsView(initialCategory: focusedGroup).id(focusedGroup)
                    case .cleanup:
                        excludedFoldersSection.id(SettingsAnchor.exclusions)
                        languageSection.id(SettingsAnchor.preserved)
                    case .protection:
                        malwareDatabasesSection.id(SettingsAnchor.database)
                    case .permissions:
                        PermissionCheckView()
                    case .about:
                        headerSection.id(SettingsAnchor.updates)
                        aboutSection.id(SettingsAnchor.about)
                    }
                }
                .padding(.bottom, 24)
            }
            .id(pane)
            .task(id: destination) {
                guard let target = destination else { return }
                await Task.yield()
                guard !Task.isCancelled else { return }
                reader.scrollTo(target, anchor: .top)
                destination = nil
            }
        }
    }

    private var searchResults: some View {
        let results = matches
        return ScrollView {
            if results.isEmpty {
                CatalogNoMatches { search = "" }.padding(24)
            } else {
                VStack(spacing: 4) {
                    ForEach(results) { item in
                        Button { open(item.pane, at: item.id) } label: {
                            HStack(spacing: 12) {
                                ManagerSymbol(item.pane.symbol)
                                    .frame(width: 22).foregroundStyle(accent)
                                SettingsPairLayout(minimumLabelWidth: 214) {
                                    Text(item.title).font(.body.weight(.medium))
                                    Text(item.pane.heading).foregroundStyle(Color.managerMuted).font(.callout)
                                }
                                .fixedSize(horizontal: false, vertical: true)
                                .multilineTextAlignment(.leading)
                                ManagerSymbol("chevron.forward").font(.caption).foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 12).frame(minHeight: 42)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).modifier(ToolFeedback(radius: 8, tint: accent))
                    }
                }.padding(6).toolSurface()
            }
        }
        .id(term)
    }

    private var settingsTitle: some View {
        Label(SidebarItem.settings.title, managerSymbol: "gearshape")
            .font(.system(size: 20, weight: .semibold))
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityLabel(SidebarItem.settings.title)
            .accessibilityAddTraits(.isHeader)
    }

    private var searchField: some View {
        ToolSearchField(L10n.tr("搜索设置项", "Search settings"), text: $search)
            .onSubmit {
                if let match = matches.first { open(match.pane, at: match.id) }
            }
    }

    private var versionButton: some View {
        Button { open(.about, at: .updates) } label: {
            HStack(spacing: 5) {
                Text("v" + selfUpdater.installedVersion).monospacedDigit()
                ManagerSymbol("chevron.forward").font(.caption2.bold())
            }
        }
        .buttonStyle(ToolActionStyle(.secondary, compact: true))
        .fixedSize().help(Pane.about.label)
        .accessibilityLabel(Pane.about.label + " · " + selfUpdater.installedVersion)
    }

    private var directory: some View {
        VStack(alignment: .leading, spacing: 12) {
            settingsTitle.padding(.leading, 5)
            searchField
            ScrollViewReader { reader in
                ScrollView {
                    VStack(alignment: .leading, spacing: 15) {
                        ForEach(Chapter.allCases, id: \.self) { chapter in
                            VStack(alignment: .leading, spacing: 3) {
                                Text(chapter.title)
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(Color.managerMuted)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .padding(.leading, 9).padding(.bottom, 3)
                                    .accessibilityAddTraits(.isHeader)
                                ForEach(chapter.panes, id: \.self) { section in
                                    indexEntry(section).id(section)
                                }
                            }
                        }
                    }
                    .padding(.vertical, 3)
                    .animation(reduced ? nil : .spring(duration: 0.26, bounce: 0.05), value: pane)
                }
                .scrollBounceBehavior(.basedOnSize)
                .onChange(of: pane, initial: true) { _, selected in reader.scrollTo(selected) }
            }
        }
        .padding(12)
        .toolSurface()
    }

    private func indexEntry(_ section: Pane) -> some View {
        let selected = section == pane && term.isEmpty
        return Button { open(section) } label: {
            HStack(spacing: 8) {
                ManagerSymbol(section.symbol)
                    .font(.system(size: 15, weight: selected ? .semibold : .regular))
                    .frame(width: 21)
                    .foregroundStyle(selected ? accent : Color.managerMuted)
                    .accessibilityHidden(true)
                Text(section.heading)
                    .font(.system(size: 13, weight: selected ? .semibold : .medium))
                    .multilineTextAlignment(.leading).allowsTightening(true)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 9).padding(.vertical, 4)
            .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
            .background {
                if selected {
                    let mark = RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(accent.opacity(0.12))
                    if reduced { mark }
                    else { mark.matchedGeometryEffect(id: "section", in: selectedTrack).transition(.identity) }
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .modifier(ToolFeedback(radius: 10, tint: accent))
        .accessibilityLabel(section.label)
        .accessibilityHint(Text(section.heading + " · " + section.subtitle))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help(section.subtitle)
    }

    private var compactHeader: some View {
        HStack(spacing: 10) {
            settingsTitle
            Spacer(minLength: 0)
            searchField.frame(maxWidth: 254)
            versionButton
        }
    }

    private func paneHeader(compact: Bool) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                if compact {
                    Menu {
                        ForEach(Chapter.allCases, id: \.self) { chapter in
                            Section(chapter.title) {
                                ForEach(chapter.panes, id: \.self) { section in
                                    Button { open(section) } label: {
                                        Label(section.heading, systemImage: pane == section ? "checkmark" : section.symbol)
                                    }
                                    .accessibilityLabel(section.label)
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 7) {
                            Image(systemName: pane.symbol).foregroundStyle(accent)
                            Text(pane.heading).font(.headline)
                                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                            Image(systemName: "chevron.up.chevron.down").font(.caption.bold())
                        }
                        .padding(.horizontal, 11).frame(minHeight: 32)
                        .background(accent.opacity(0.105), in: RoundedRectangle(cornerRadius: 10))
                        .contentShape(Rectangle())
                    }
                    .menuStyle(.button).menuIndicator(.hidden).buttonStyle(.plain)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(L10n.tr("设置分类", "Settings category"))
                    .accessibilityValue(pane.label)
                    .help(L10n.tr("切换设置分类", "Switch settings category"))
                } else {
                    Text(pane.heading).font(.system(size: 22, weight: .bold))
                        .accessibilityAddTraits(.isHeader)
                }
                Text(pane.subtitle).font(.callout).foregroundStyle(Color.managerMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if !compact { versionButton }
        }
        .padding(.top, compact ? 0 : 4)
    }

    private func card<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            content()
        }
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .toolSurface()
    }

    private func rowLabel(_ symbol: String, _ tint: Color, _ title: String, _ detail: String) -> some View {
        HStack(spacing: 12) {
            ManagerSymbol(symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(accent)
                .frame(width: 30, height: 30)
                .background(accent.opacity(0.095), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.body.weight(.medium))
                if !detail.isEmpty {
                    Text(detail).font(.callout).foregroundStyle(.secondary)
                }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
    }

    private func switchRow(
        _ symbol: String, _ tint: Color, _ title: String, _ detail: String = "",
        isOn: Binding<Bool>, busy: Bool = false
    ) -> some View {
        Button { isOn.wrappedValue.toggle() } label: {
            HStack(spacing: 12) {
                rowLabel(symbol, tint, title, detail)
                if busy { TaskSpinner(size: 14) }
                Toggle("", isOn: .constant(isOn.wrappedValue))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .tint(accent)
                    .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .modifier(ToolFeedback(radius: 8, tint: accent))
        .accessibilityRepresentation {
            Toggle(title, isOn: isOn).toggleStyle(.switch).accessibilityHint(Text(detail))
        }
        .disabled(busy)
    }

    private func menuRow<Choice: Hashable>(
        _ symbol: String, _ tint: Color, _ title: String, _ detail: String,
        selection: Binding<Choice>, choices: [Choice], label: @escaping (Choice) -> String
    ) -> some View {
        Menu {
            Picker(title, selection: selection) {
                ForEach(choices, id: \.self) { choice in
                    Text(label(choice)).tag(choice)
                }
            }
            .pickerStyle(.inline)
        } label: {
            SettingsPairLayout() {
                rowLabel(symbol, tint, title, detail)
                HStack(spacing: 8) {
                    Text(label(selection.wrappedValue)).font(.body.weight(.medium))
                    Image(systemName: "chevron.up.chevron.down").font(.caption.bold())
                }
                .padding(.horizontal, 12)
                .frame(minHeight: 34)
                .background(.primary.opacity(0.065), in: RoundedRectangle(cornerRadius: 10))
                .fixedSize(horizontal: false, vertical: true)
            }
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .modifier(ToolFeedback(radius: 8, tint: accent))
        .accessibilityLabel(Text(title))
        .accessibilityValue(Text(label(selection.wrappedValue)))
        .accessibilityHint(Text(detail))
    }

    // MARK: - Header (version + update check)

    private var installedProduct: some View {
        HStack(spacing: 12) {
            ManagerMark(size: 46).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(MCConstants.appName).font(.title2.weight(.semibold))
                Text(L10n.tr("版本", "Version", "Версия") + " " + selfUpdater.installedVersion)
                    .font(.callout.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    installedProduct
                    Spacer(minLength: 8)
                    updateControl
                }
                VStack(alignment: .leading, spacing: 12) {
                    installedProduct
                    updateControl
                }
            }
            if !selfUpdater.usesInAppUpdates, case .failed(let message) = updateState {
                Label(message, managerSymbol: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            if !selfUpdater.usesInAppUpdates, case .available(let version, let url) = updateState {
                updateAvailableRow(version: version, url: url)
            }
            Divider()
            if selfUpdater.usesInAppUpdates {
                switchRow("arrow.triangle.2.circlepath", .indigo, L10n.tr("自动检查更新", "Automatically check for updates", "Автоматически проверять обновления"),
                       isOn: Binding(get: { selfUpdater.automaticChecks }, set: { selfUpdater.setAutomaticChecks($0) }))
                Divider().padding(.leading, 42)
                switchRow("arrow.down.circle.fill", .blue, L10n.tr("自动下载并安装更新", "Automatically download and install updates", "Автоматически загружать и устанавливать обновления"),
                       isOn: Binding(get: { selfUpdater.automaticDownloads }, set: { selfUpdater.setAutomaticDownloads($0) }))
                    .disabled(!selfUpdater.automaticChecks)
                Text(L10n.tr("点击安装后将自动重启并清空临时剪贴板历史。优先下载增量包，必要时改用完整包。", "Installing restarts the app and clears temporary clipboard history. Delta updates are preferred with a full download as fallback.", "Обновления устанавливаются при выходе. Можно также выбрать немедленный перезапуск приложения."))
                    .font(.callout).foregroundStyle(.secondary)
                if let channel = Bundle.main.object(forInfoDictionaryKey: "MacManagerUpdateChannelName") as? String {
                    Text(L10n.tr("更新频道：", "Update channel: ", "Канал обновлений: ") + channel)
                        .font(.callout).foregroundStyle(.secondary)
                }
                if let receipt = UserDefaults.standard.dictionary(forKey: "signedUpdateDownload"),
                   let build = receipt["build"] as? String,
                   build == Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String,
                   let delta = receipt["delta"] as? Bool, let bytes = receipt["bytes"] as? NSNumber,
                   bytes.int64Value > 0 {
                    let kind = delta ? L10n.tr("增量包", "Delta", "Дельта") : L10n.tr("完整包", "Full", "Полный пакет")
                    let size = FileSizeFormatter.format(bytes.int64Value)
                    Label(L10n.tr("本次更新", "This update", "Это обновление") + " · " + kind + " · " + size,
                          managerSymbol: "arrow.down.circle")
                        .font(.callout).foregroundStyle(.secondary)
                }
                if let message = selfUpdater.lastError {
                    Text(message).font(.callout).foregroundStyle(.secondary)
                }
                if selfUpdater.canRetryInstallation {
                    Button(L10n.tr("重试安装", "Retry Installation", "Повторить установку")) {
                        selfUpdater.retryInstallation()
                    }
                    .buttonStyle(ToolActionStyle(.primary))
                }
            } else {
                switchRow("arrow.triangle.2.circlepath", .indigo, L10n.tr("自动检查更新", "Automatically check for updates", "Автоматически проверять обновления"),
                       isOn: $automaticUpdateChecks)
                if !selfUpdater.isHomebrew {
                    Text(L10n.tr("当前版本通过 GitHub 检查新版。未配置签名更新源，需从发布页下载并安装。", "This build checks GitHub. A signed feed is not configured. Download and install from Releases.", "В этой сборке установка обновлений внутри приложения ещё не настроена."))
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            if let checked = selfUpdater.lastCheckDate, selfUpdater.usesInAppUpdates {
                Text(L10n.tr("上次检查：", "Last checked: ", "Последняя проверка: ") + checked.formatted())
                    .font(.callout).foregroundStyle(.secondary)
            } else if lastUpdateCheckTimestamp > 0 {
                Text(L10n.tr("上次检查：", "Last checked: ", "Последняя проверка: ") + lastCheckedDescription)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .toolSurface()
    }

    private var lastCheckedDescription: String {
        let date = Date(timeIntervalSinceReferenceDate: lastUpdateCheckTimestamp)
        return date.displayString(date: .abbreviated, time: .shortened)
    }

    @ViewBuilder
    private var updateControl: some View {
        if selfUpdater.usesInAppUpdates {
            Button {
                selfUpdater.checkForUpdates()
            } label: {
                Label(L10n.tr("检查更新", "Check for Updates", "Проверить обновления"),
                      managerSymbol: "arrow.triangle.2.circlepath")
            }
            .buttonStyle(ToolActionStyle(.primary))
            .disabled(!selfUpdater.canCheckForUpdates || selfUpdater.isPreparingInstallation)
        } else {
            switch updateState {
            case .idle:
                Button(L10n.tr("检查更新", "Check for Updates", "Проверить обновления")) { startUpdateCheck() }
                    .buttonStyle(ToolActionStyle(.primary))
            case .checking:
                HStack(spacing: 6) {
                    TaskSpinner(size: 14)
                    Text(L10n.tr("正在检查…", "Checking…", "Проверка…")).foregroundStyle(.secondary)
                }
            case .upToDate:
                HStack(spacing: 4) {
                    ManagerSymbol("checkmark.circle.fill").foregroundStyle(.green)
                    Text(L10n.tr("已是最新", "Up to date", "Установлена последняя версия"))
                    Button(action: startUpdateCheck) {
                        Label(L10n.tr("检查更新", "Check for Updates", "Проверить обновления"),
                              managerSymbol: "arrow.clockwise").labelStyle(.iconOnly)
                    }
                    .buttonStyle(ToolIconStyle(compact: true))
                    .help(L10n.tr("检查更新", "Check for Updates", "Проверить обновления"))
                }
            case .available:
                EmptyView()   // detail rendered by updateAvailableRow
            case .failed:
                Button(L10n.tr("重试", "Retry", "Повторить")) { startUpdateCheck() }
                    .buttonStyle(ToolActionStyle(.secondary))
            }
        }
    }

    @ViewBuilder
    private func updateAvailableRow(version: String, url: URL) -> some View {
        if UpdateChecker.isHomebrewInstall() {
            ToolHeadingLayout {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.format("发现版本 \(version)。请使用 Homebrew 更新：", "Version \(version) is available. Update with Homebrew:", "Доступна версия \(version). Обновите через Homebrew:"))
                    Text(Self.brewUpgradeCommand)
                        .font(.system(.body, design: .monospaced))
                        .textSelection(.enabled)
                }
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(Self.brewUpgradeCommand, forType: .string)
                } label: {
                    Label(L10n.tr("复制", "Copy", "Скопировать"), managerSymbol: "doc.on.doc")
                }
                .buttonStyle(ToolActionStyle(.secondary))
            }
        } else {
            ToolHeadingLayout {
                Text(L10n.format("发现版本 \(version)。", "Version \(version) is available.", "Доступна версия \(version)."))
                Button(L10n.tr("查看发布页", "View Release", "Открыть страницу релиза")) { NSWorkspace.shared.open(url) }
                    .buttonStyle(ToolActionStyle(.primary))
            }
        }
    }

    static let brewUpgradeCommand = "brew upgrade --cask mac-manager"

    @MainActor
    private func startUpdateCheck() {
        updateState = .checking
        Task {
            let result = await UpdateChecker.check()
            switch result {
            case .upToDate:
                updateState = .upToDate
            case .updateAvailable(let version, let url):
                updateState = .available(version: version, url: url)
            case .failed(let message):
                updateState = .failed(message: message)
            }
        }
    }

    // MARK: - General

    private var launchAtLoginBinding: Binding<Bool> {
        Binding(
            get: { launchAtLogin },
            set: { requestedValue in
                launchAtLogin = requestedValue
                Task {
                    launchAtLogin = await loginLauncher.setEnabled(requestedValue)
                }
            }
        )
    }

    private var generalSection: some View {
        card(L10n.tr("登录与启动", "Login & startup", "Запуск")) {
            switchRow("power", .blue, L10n.tr("登录时启动", "Launch at login", "Запускать при входе"),
                      L10n.format("登录 macOS 时自动打开 \(MCConstants.appName)。", "Open \(MCConstants.appName) when you sign in to macOS.", "Открывать \(MCConstants.appName) при входе в macOS."),
                      isOn: launchAtLoginBinding, busy: loginLauncher.isBusy)
            SettingsPairLayout() {
                rowLabel("macwindow", .indigo, L10n.tr("登录后的行为", "At login"),
                         loginPresentation == .background
                         ? L10n.tr("只显示菜单栏图标，点图标可打开主窗口。", "Start in the menu bar. Click the icon to open the window.")
                         : L10n.tr("登录后显示主窗口，同时保留菜单栏图标。", "Show the main window and keep the menu bar icon."))
                ToolFilter(title: L10n.tr("登录后的行为", "At login"), selection: $loginPresentation,
                           options: LoginPresentation.allCases.map {
                    .init($0, $0.title, $0 == .background ? "menubar.rectangle" : "macwindow")
                })
            }
            .disabled(loginLauncher.isBusy || !launchAtLogin)
            if loginLauncher.status == .requiresApproval {
                Label(L10n.tr("需要在“系统设置 → 通用 → 登录项”中批准", "Needs approval in System Settings → General → Login Items", "Требуется разрешение в разделе «Системные настройки» → «Основные» → «Объекты входа и расширения»"),
                      managerSymbol: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }
            if let err = loginLauncher.lastError {
                Label(err.localizedDescription, managerSymbol: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }
        }
    }

    private var menuBarSection: some View {
        card(L10n.tr("菜单栏", "Menu bar", "Строка меню")) {
            MenuReadoutControls()
            Divider().padding(.leading, 42)
            switchRow("cursorarrow.motionlines", .blue, L10n.tr("悬停预览", "Hover preview"),
                      L10n.tr("悬停 M 查看 CPU、内存、磁盘、网速和废纸篓占用。移入面板可清理废纸篓。", "Hover over M to see CPU, memory, disk, network speed and Trash size. Move into the panel to empty Trash."),
                      isOn: $hoverStatus)
            Divider().padding(.leading, 42)
            switchRow("menubar.rectangle", .indigo, L10n.tr("独立监控小组件", "Standalone monitor"),
                      L10n.tr("单击 M 查看状态，双击打开主窗口，右键查看功能列表。开启小组件后随登录启动，单击显示详细面板。", "Click M for stats, double-click for the main window, right-click for tools. The standalone monitor starts at login and shows a detailed dashboard."),
                      isOn: launcher.toggle($showMenuBarWidget), busy: launcher.isBusy)
            if showMenuBarWidget { widgetStatusRow.padding(.leading, 42) }
            if let err = launcher.lastError {
                Label(err.localizedDescription, managerSymbol: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }
        }
    }

    private var alertsSection: some View {
        card(HealthAlertStrings.sectionTitle) {
            switchRow("memorychip.fill", .orange, HealthAlertStrings.memoryPressureToggle,
                      HealthAlertStrings.memoryPressureCaption, isOn: $memoryPressureAlert)
                .disabled(!showMenuBarWidget)
            Divider().padding(.leading, 42)
            menuRow("internaldrive.fill", .purple, HealthAlertStrings.swapPicker, HealthAlertStrings.swapCaption,
                    selection: $swapAlertThresholdGB, choices: HealthAlertSettings.swapThresholdChoices) {
                $0 == 0 ? HealthAlertStrings.swapOff : FileSizeFormatter.format(HealthAlertSettings.bytes(forGB: $0))
            }
            .disabled(!showMenuBarWidget)
            if !showMenuBarWidget {
                Label(HealthAlertStrings.widgetRequired, managerSymbol: "info.circle")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Interface

    private var interfaceLanguageSection: some View {
        card(L10n.tr("界面语言", "Interface language", "Язык интерфейса")) {
            menuRow("globe", .blue, L10n.tr("语言", "Language", "Язык"),
                    L10n.tr("切换后会立即应用到主界面和菜单栏小组件。", "Changes apply immediately to the main window and menu-bar widget.", "Язык сразу меняется в главном окне и виджете в строке меню."),
                    selection: Binding(get: { AppLanguage(rawValue: appLanguageRaw) ?? .system }, set: { choice in
                        InterfaceLanguage.shared.select(choice)
                        FinderActionStore().refresh()
                        selectable = LanguagePreferences.selectableLanguages()
                    }), choices: AppLanguage.allCases) { choice in
                choice == .system ? choice.pickerLabel + " · " + choice.resolved.pickerLabel : choice.pickerLabel
            }
        }
    }

    private var appearanceSection: some View {
        card(L10n.tr("主题与外观", "Theme and appearance", "Тема и оформление")) {
            SettingsPairLayout(minimumLabelWidth: 170) {
                Label(L10n.tr("显示昵称", "Display nickname", "Отображаемое имя"), managerSymbol: "person.crop.circle")
                    .font(.headline).fixedSize(horizontal: false, vertical: true)
                WorkspaceNameButton(font: .body.weight(.medium), settings: true)
            }
            Divider()
            ThemeControls()
            Divider()
            switchRow("paintbrush.fill", .purple,
                      L10n.tr("移除背景颜色", "Remove background colors", "Убрать цветной фон"),
                      L10n.tr("使用中性背景，减少渐变色对阅读的干扰。", "Use neutral backgrounds for better readability.", "Заменяет градиенты нейтральным фоном для удобства чтения."),
                      isOn: $removeBackgroundColors)
        }
    }

    // MARK: - Language Cleanup (carried over from the old Settings window)

    private var languageSection: some View {
        card(L10n.tr("语言清理", "Language Cleanup", "Очистка языковых файлов")) {
            Text(L10n.tr(
                "Base 资源、Mac Manager 的界面语言以及你的 Mac 在“语言与地区”中设置的语言会始终保留。已勾选的语言会保留；未勾选的语言文件可由“系统垃圾”移除。",
                "Base resources, Mac Manager's interface languages, and the languages in your Mac's Language & Region settings are always kept. Checked languages are preserved; unchecked language files can be removed by System Junk.",
                "Базовые ресурсы, языки интерфейса Mac Manager и языки из настроек «Язык и регион» вашего Mac сохраняются всегда. Отмеченные языки сохраняются; файлы неотмеченных языков можно удалить в разделе «Системный мусор»."
            ))
                .font(.callout)
                .foregroundStyle(.secondary)

            if selectable.isEmpty {
                Text(L10n.tr("正在检测已安装语言…", "Detecting installed languages…", "Поиск установленных языков…"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                ToolSearchField(L10n.tr("搜索语言", "Search languages", "Поиск языков"), text: $languageSearch)

                if filteredLanguages.isEmpty {
                    Text(L10n.format("没有语言匹配“\(languageSearch)”。", "No languages match “\(languageSearch)”.", "Языки по запросу «\(languageSearch)» не найдены."))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 175), spacing: 10)], spacing: 6) {
                        ForEach(filteredLanguages, id: \.name) { lang in
                            // One toggle covers every folder variant of the
                            // language (e.g. "fr.lproj" + legacy "French.lproj").
                            Toggle(lang.name, isOn: Binding(
                                get: { lang.lprojs.allSatisfy { keptLanguages.contains($0) } },
                                set: { on in
                                    if on { keptLanguages.formUnion(lang.lprojs) }
                                    else { lang.lprojs.forEach { keptLanguages.remove($0) } }
                                    LanguagePreferences.userKept = keptLanguages
                                }
                            ))
                            .toggleStyle(ToolRowToggleStyle())
                        }
                    }
                }
            }
        }
    }

    // MARK: - Excluded Folders (issue #141)

    private var excludedFoldersSection: some View {
        card(L10n.tr("排除文件夹", "Excluded Folders", "Исключённые папки")) {
            Text(L10n.format(
                "这些文件夹及其子项不会出现在清理扫描结果中，也无法被 \(MCConstants.appName) 删除（包括粉碎器）。仅限主目录或 /Volumes 下的路径。",
                "These folders and their contents are hidden from cleanup scans and cannot be deleted by \(MCConstants.appName) (including Shredder). Only paths under your home folder or /Volumes.",
                "Эти папки и их содержимое не показываются в сканах очистки и не могут быть удалены \(MCConstants.appName) (включая Шредер). Только пути в домашней папке или /Volumes."
            ))
            .font(.callout)
            .foregroundStyle(.secondary)

            if excludedFolders.isEmpty {
                Text(L10n.tr("尚未排除任何文件夹。", "No folders excluded yet.", "Пока нет исключённых папок."))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(excludedFolders, id: \.self) { path in
                    Divider()
                    ToolHeadingLayout(minimumTitleWidth: 190) {
                        Button {
                            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                        } label: {
                            HStack(spacing: 10) {
                                ManagerSymbol("folder.fill").font(.title2).foregroundStyle(.blue)
                                Text(path)
                                    .font(.system(.body, design: .monospaced))
                                    .lineLimit(2)
                                    .truncationMode(.middle)
                                    .multilineTextAlignment(.leading)
                            }
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .modifier(ToolFeedback(radius: 8, tint: .managerAccent))
                        .help(path)
                        .accessibilityHint(Text(L10n.tr("在访达中显示", "Reveal in Finder", "Показать в Finder")))
                        Button(L10n.tr("移除", "Remove", "Удалить"), role: .destructive) {
                            FolderExclusionPreferences.remove(path)
                            excludedFolders = FolderExclusionPreferences.paths
                            exclusionError = nil
                        }
                        .buttonStyle(ToolActionStyle(.destructive, compact: true))
                        .accessibilityLabel(L10n.tr("移除", "Remove", "Удалить") + " · " + path)
                    }
                }
            }

            Button(action: addExcludedFolder) {
                Label(L10n.tr("添加文件夹…", "Add Folder…", "Добавить папку…"), managerSymbol: "folder.badge.plus")
            }
            .buttonStyle(ToolActionStyle(.primary))

            if let exclusionError {
                Label(exclusionError, managerSymbol: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .font(.callout)
            }
        }
    }

    private func addExcludedFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = L10n.tr("排除", "Exclude", "Исключить")
        panel.message = L10n.tr(
            "选择要从清理中排除的文件夹。",
            "Choose a folder to exclude from cleanup.",
            "Выберите папку, которую нужно исключить из очистки."
        )
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let path = url.path(percentEncoded: false)
        if FolderExclusionPreferences.add(path) {
            excludedFolders = FolderExclusionPreferences.paths
            exclusionError = nil
        } else {
            exclusionError = rejectionMessage(for: path)
        }
    }

    private func rejectionMessage(for path: String) -> String {
        switch PathExclusion.candidateDecision(
            for: path,
            home: NSHomeDirectory(),
            maxCount: FolderExclusionPreferences.defaultMaxCount,
            existing: FolderExclusionPreferences.paths
        ) {
        case .allow:
            return L10n.tr("无法添加该文件夹。", "Couldn't add that folder.", "Не удалось добавить эту папку.")
        case .reject(.notAbsolute):
            return L10n.tr("请选择绝对路径。", "Choose an absolute path.", "Выберите абсолютный путь.")
        case .reject(.entireHome):
            return L10n.tr("不能排除整个主目录。", "You can't exclude your entire home folder.", "Нельзя исключить всю домашнюю папку.")
        case .reject(.entireVolumesRoot):
            return L10n.tr("不能排除整个 /Volumes。", "You can't exclude all of /Volumes.", "Нельзя исключить весь /Volumes.")
        case .reject(.outsideAllowedRoots):
            return L10n.tr("只能排除主目录或 /Volumes 下的文件夹。", "Only folders under your home directory or /Volumes can be excluded.", "Можно исключать только папки в домашнем каталоге или /Volumes.")
        case .reject(.atCapacity):
            return L10n.format(
                "最多可排除 \(FolderExclusionPreferences.defaultMaxCount) 个文件夹。",
                "You can exclude at most \(FolderExclusionPreferences.defaultMaxCount) folders.",
                "Можно исключить не больше \(FolderExclusionPreferences.defaultMaxCount) папок."
            )
        case .reject(.alreadyCovered):
            return L10n.tr("该路径已被现有排除项覆盖。", "That path is already covered by an existing exclusion.", "Этот путь уже покрыт существующим исключением.")
        }
    }

    // MARK: - Malware Databases

    private var malwareDatabasesSection: some View {
        card(MalwareStrings.settingsSection) {
            rowLabel("checkmark.shield.fill", .green, "Apple XProtect",
                     malwareSignatures.map(MalwareStrings.xprotectRow) ?? MalwareStrings.updating)
            Divider().padding(.leading, 42)
            rowLabel("shield.lefthalf.filled", .indigo, "MalwareBazaar (abuse.ch)", MalwareStrings.bazaarExplanation)

            if bazaarHasKey {
                ToolButtonFlow {
                    Button(MalwareStrings.updateNow) { updateMalwareBazaar() }
                        .buttonStyle(ToolActionStyle(.primary))
                        .disabled(bazaarUpdating)
                    if bazaarUpdating { TaskSpinner(size: 14) }
                    Button(MalwareStrings.removeKey, role: .destructive) { removeMalwareBazaarKey() }
                        .buttonStyle(ToolActionStyle(.destructive))
                        .disabled(bazaarUpdating)
                }
            } else {
                ToolHeadingLayout(minimumTitleWidth: 210) {
                    SecureField(MalwareStrings.authKeyPlaceholder, text: $bazaarKeyDraft)
                        .textFieldStyle(.plain)
                        .padding(.horizontal, 12)
                        .frame(height: 36)
                        .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
                    Button(MalwareStrings.saveKey) {
                        if MalwareBazaarKeychain().save(bazaarKeyDraft) {
                            bazaarKeyDraft = ""
                            bazaarHasKey = true
                            bazaarMessage = MalwareStrings.keySaved
                        } else {
                            bazaarMessage = MalwareStrings.keySaveFailed
                        }
                    }
                    .buttonStyle(ToolActionStyle(.primary))
                    .disabled(bazaarKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                if let signup = MalwareBazaarFeed.authKeySignupURL {
                    Button(MalwareStrings.getKey) { NSWorkspace.shared.open(signup) }
                        .buttonStyle(ToolActionStyle(.secondary))
                }
            }

            Text(bazaarStatusLine)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var bazaarStatusLine: String {
        if let bazaarMessage { return bazaarMessage }
        guard let summary = malwareSignatures, summary.bazaarHashCount > 0,
              let updated = summary.bazaarUpdatedAt else { return MalwareStrings.neverUpdated }
        return MalwareStrings.bazaarStatus(count: summary.bazaarHashCount, updatedAt: updated)
    }

    /// Loads the signature summary and the key's presence off the main
    /// thread; neither touches the network or decrypts the key.
    private func refreshMalwareSignatures() {
        Task.detached(priority: .utility) {
            let summary = MalwareDatabase.loadCurrent().summary
            let hasKey = MalwareBazaarKeychain().hasKey
            await MainActor.run {
                malwareSignatures = summary
                bazaarHasKey = hasKey
            }
        }
    }

    private func updateMalwareBazaar() {
        bazaarUpdating = true
        bazaarMessage = MalwareStrings.updating
        Task {
            let outcome = await MalwareBazaarStore.updateNow()
            bazaarUpdating = false
            bazaarMessage = MalwareStrings.outcomeMessage(outcome)
            refreshMalwareSignatures()
        }
    }

    private func removeMalwareBazaarKey() {
        if MalwareBazaarStore.removeKeyAndHashes() {
            bazaarHasKey = false
            bazaarMessage = nil
        } else {
            bazaarMessage = MalwareStrings.keyRemoveFailed
        }
        refreshMalwareSignatures()
    }

    // MARK: - About

    @State private var viewingLicenses = false

    private var aboutSection: some View {
        card(L10n.tr("关于", "About", "О программе")) {
            aboutRow(icon: "person.crop.circle", tint: accent,
                     title: ProjectStrings.author, caption: ProjectStrings.authorProjects + " · @wenkesong-li",
                     url: MCConstants.authorURL.appending(queryItems: [URLQueryItem(name: "tab", value: "repositories")]))
            Divider().padding(.leading, 42)
            aboutRow(icon: "chevron.left.forwardslash.chevron.right", tint: .orange,
                     title: ProjectStrings.repository, caption: "github.com/wenkesong-li/MacManager",
                     url: MCConstants.repoURL)
            Divider().padding(.leading, 42)
            aboutRow(icon: "book", tint: .blue,
                     title: ProjectStrings.guide, caption: ProjectStrings.guideCaption,
                     url: MCConstants.localizedGuideURL)
            Divider().padding(.leading, 42)
            aboutRow(icon: "tag", tint: .green,
                     title: L10n.tr("发行说明", "Release notes", "Примечания к выпуску"), caption: L10n.tr("更新日志和历史版本", "Changelog and previous versions", "История изменений и предыдущие версии"),
                     url: MCConstants.releasesURL)
            Divider().padding(.leading, 42)
            Button { viewingLicenses = true } label: {
                HStack(spacing: 12) {
                    rowLabel("doc.text", .indigo, ProjectStrings.license,
                             L10n.tr("3.0 新增自有内容仅限非商业使用。查看项目和第三方声明", "New original 3.0 materials are for noncommercial use. View terms and third-party notices."))
                    ManagerSymbol("chevron.forward").font(.caption).foregroundStyle(.secondary).accessibilityHidden(true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 4).contentShape(Rectangle())
            }
            .buttonStyle(.plain).modifier(ToolFeedback(radius: 8, tint: accent))
            .sheet(isPresented: $viewingLicenses) { LicenseReader() }
        }
    }

    private func aboutRow(icon: String, tint: Color, title: String, caption: String, url: URL) -> some View {
        Link(destination: url) {
            HStack(spacing: 12) {
                rowLabel(icon, tint, title, caption)
                ManagerSymbol("arrow.up.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).modifier(ToolFeedback(radius: 8, tint: accent))
        .help(url.absoluteString)
        .accessibilityLabel(title + " · " + caption)
    }

    // MARK: - Widget status (carried over from the old Settings window)

    @ViewBuilder
    private var widgetStatusRow: some View {
        HStack {
            ManagerSymbol(statusGlyph)
                .foregroundStyle(statusColor)
            Text(L10n.tr("组件状态：", "Widget status:", "Состояние виджета:"))
                .foregroundStyle(.secondary)
            Text(statusText)
                .font(.system(.body, design: .monospacedUnlessRightToLeft))
            Spacer()
        }
        .font(.callout)
    }

    private var statusGlyph: String {
        switch launcher.statusSnapshot {
        case .enabled: return "checkmark.circle.fill"
        case .notRegistered: return "minus.circle"
        case .notFound: return "questionmark.circle"
        case .requiresApproval: return "exclamationmark.triangle.fill"
        @unknown default: return "questionmark.circle"
        }
    }

    private var statusColor: Color {
        switch launcher.statusSnapshot {
        case .enabled: return .green
        case .requiresApproval: return .orange
        default: return .secondary
        }
    }

    private var statusText: String {
        switch launcher.statusSnapshot {
        case .enabled: return L10n.tr("已注册", "Registered")
        case .notRegistered: return L10n.tr("未注册", "not registered", "не зарегистрирован")
        case .notFound:
            return launcher.helperAppURL() == nil
                ? L10n.tr("未在应用包中找到辅助组件", "Helper missing from app bundle")
                : L10n.tr("尚未注册，请将应用放入“应用程序”后重试", "Not registered. Move the app to Applications and try again.")
        case .requiresApproval: return L10n.tr("需要在“系统设置 → 登录项”中批准", "needs approval in System Settings → Login Items", "требуется разрешение в разделе «Системные настройки» → «Основные» → «Объекты входа и расширения»")
        @unknown default: return L10n.tr("未知")
        }
    }
}
