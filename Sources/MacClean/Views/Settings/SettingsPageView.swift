import SwiftUI
import AppKit
import ServiceManagement
import MacCleanKit

/// In-app Settings page rendered in the detail pane. Opened from the
/// pinned sidebar footer, the Cmd-comma "Settings…" menu item, or
/// macmanager://module/settings. Replaced the separate Settings window
/// (spec: docs/superpowers/specs/2026-06-05-settings-page-design.md).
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
    @AppStorage(AppearanceManager.defaultsKey) private var appearanceRaw = AppearanceMode.dark.rawValue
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

        var symbol: String {
            switch self {
            case .general: "slider.horizontal.3"
            case .interface: "paintpalette.fill"
            case .shortcuts: "keyboard"
            case .cleanup: "sparkles"
            case .protection: "shield.fill"
            case .permissions: "lock.open.fill"
            case .about: "info.circle.fill"
            }
        }

        var subtitle: String {
            switch self {
            case .general: L10n.tr("设置启动方式、菜单栏和系统提醒", "Manage startup, menu bar and health alerts", "Запуск, строка меню и уведомления")
            case .interface: L10n.tr("选择外观和界面语言", "Choose an appearance and language", "Оформление и язык приложения")
            case .shortcuts: L10n.tr("为常用操作和每个工具页面设置快捷键", "Assign shortcuts to actions and tool pages")
            case .cleanup: L10n.tr("指定清理时要保留的文件夹和语言", "Choose folders and languages to keep", "Папки и языки, сохраняемые при очистке")
            case .protection: L10n.tr("查看和更新恶意软件特征库", "Review and update malware signatures", "Просмотр и обновление баз сигнатур")
            case .permissions: L10n.tr("查看各项功能需要的系统权限", "Review system permissions for each tool", "Системные разрешения инструментов")
            case .about: L10n.tr("检查版本更新，查看发行说明和项目资料", "Check for updates, release notes and project links", "Обновления, история версий и ссылки")
            }
        }
    }

    @State private var pane: Pane = .general
    private let accent = Color(red: 0.32, green: 0.30, blue: 0.82)

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                ToolHeader(item: .settings, subtitle: pane.subtitle)
                Button { pane = .about } label: {
                    HStack(spacing: 6) {
                        Image(nsImage: NSApplication.shared.applicationIconImage)
                            .resizable().frame(width: 24, height: 24)
                        Text("v" + selfUpdater.installedVersion)
                            .font(.callout.weight(.medium)).monospacedDigit()
                        Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 36)
                    .toolSurface()
                    .contentShape(Rectangle())
                }
                .fixedSize()
                .buttonStyle(.plain)
                .help(Pane.about.label)
            }

            ViewThatFits(in: .horizontal) {
                navigation(compact: false)
                navigation(compact: true)
            }
            .padding(5)
            .toolSurface()

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    switch pane {
                    case .general:
                        generalSection
                        alertsSection
                    case .interface:
                        appearanceSection
                        interfaceLanguageSection
                    case .shortcuts:
                        ShortcutSettingsView()
                    case .cleanup:
                        excludedFoldersSection
                        languageSection
                    case .protection:
                        malwareDatabasesSection
                    case .permissions:
                        PermissionCheckView()
                    case .about:
                        headerSection
                        aboutSection
                    }
                }
                .padding(.bottom, 24)
            }
            .id(pane)
        }
        .padding(.horizontal, 24)
        .padding(.top, 20)
        .frame(maxWidth: 930)
        .frame(maxWidth: .infinity)
        .onChange(of: state.shortcutSource, initial: true) { _, source in
            if source != nil { pane = .shortcuts }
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

    private func navigation(compact: Bool) -> some View {
        let layout = compact ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 6))
        return HStack(spacing: 3) {
            ForEach(Pane.allCases, id: \.self) { section in
                let selected = section == pane
                Button { pane = section } label: {
                    layout {
                        Image(systemName: section.symbol)
                            .font(.system(size: 14, weight: .medium))
                            .accessibilityHidden(true)
                        Text(section.label)
                            .font(compact ? .callout.weight(.medium) : .body.weight(.medium))
                            .lineLimit(compact ? 2 : 1)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: !compact, vertical: true)
                    }
                    .padding(.horizontal, compact ? 2 : 9)
                    .frame(maxWidth: .infinity, minHeight: compact ? 58 : 36)
                    .foregroundStyle(selected ? Color.white : Color.primary)
                    .background {
                        if selected {
                            RoundedRectangle(cornerRadius: 12, style: .continuous).fill(accent.gradient)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    private func card<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.title3.bold())
                .accessibilityAddTraits(.isHeader)
            content()
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .toolSurface()
    }

    private func rowLabel(_ symbol: String, _ tint: Color, _ title: String, _ detail: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(tint.gradient, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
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
                if busy { ProgressView().controlSize(.small) }
                Toggle("", isOn: .constant(isOn.wrappedValue))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .tint(accent)
                    .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
            HStack(spacing: 12) {
                rowLabel(symbol, tint, title, detail)
                HStack(spacing: 8) {
                    Text(label(selection.wrappedValue)).font(.body.weight(.medium))
                    Image(systemName: "chevron.up.chevron.down").font(.caption.bold())
                }
                .padding(.horizontal, 12)
                .frame(minHeight: 34)
                .background(.primary.opacity(0.065), in: RoundedRectangle(cornerRadius: 10))
                .fixedSize()
            }
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .accessibilityLabel(Text(title))
        .accessibilityValue(Text(label(selection.wrappedValue)))
        .accessibilityHint(Text(detail))
    }

    // MARK: - Header (version + update check)

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Image(nsImage: NSApplication.shared.applicationIconImage)
                    .resizable().frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 2) {
                    Text(MCConstants.appName)
                        .font(.title2.weight(.semibold))
                    Text(L10n.tr("版本", "Version", "Версия") + " " + selfUpdater.installedVersion)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                updateControl
            }
            if !selfUpdater.usesInAppUpdates, case .failed(let message) = updateState {
                Label(message, systemImage: "exclamationmark.triangle.fill")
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
                    let size = ByteCountFormatter.string(fromByteCount: bytes.int64Value, countStyle: .file)
                    Label(L10n.tr("本次更新", "This update", "Это обновление") + " · " + kind + " · " + size,
                          systemImage: "arrow.down.circle")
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
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .toolSurface()
    }

    private var lastCheckedDescription: String {
        let date = Date(timeIntervalSinceReferenceDate: lastUpdateCheckTimestamp)
        return date.formatted(date: .abbreviated, time: .shortened)
    }

    @ViewBuilder
    private var updateControl: some View {
        if selfUpdater.usesInAppUpdates {
            Button(L10n.tr("检查更新", "Check for Updates", "Проверить обновления")) {
                selfUpdater.checkForUpdates()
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
                    ProgressView().controlSize(.small)
                    Text(L10n.tr("正在检查…", "Checking…", "Проверка…")).foregroundStyle(.secondary)
                }
            case .upToDate:
                HStack(spacing: 4) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    Text(L10n.tr("已是最新", "Up to date", "Установлена последняя версия"))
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
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.tr("发现版本 \(version)。请使用 Homebrew 更新：", "Version \(version) is available. Update with Homebrew:", "Доступна версия \(version). Обновите через Homebrew:"))
                    Text(Self.brewUpgradeCommand)
                        .font(.system(.body, design: .monospaced))
                        .textSelection(.enabled)
                }
                Spacer()
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(Self.brewUpgradeCommand, forType: .string)
                } label: {
                    Label(L10n.tr("复制", "Copy", "Скопировать"), systemImage: "doc.on.doc")
                }
                .buttonStyle(ToolActionStyle(.secondary))
            }
        } else {
            HStack {
                Text(L10n.tr("发现版本 \(version)。", "Version \(version) is available.", "Доступна версия \(version)."))
                Spacer()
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
        card(L10n.tr("启动与菜单栏", "Startup & menu bar", "Запуск и строка меню")) {
            switchRow("power", .blue, L10n.tr("登录时启动", "Launch at login", "Запускать при входе"),
                      L10n.tr("登录 macOS 时自动打开 \(MCConstants.appName)。", "Open \(MCConstants.appName) when you sign in to macOS.", "Открывать \(MCConstants.appName) при входе в macOS."),
                      isOn: launchAtLoginBinding, busy: loginLauncher.isBusy)
            HStack(spacing: 12) {
                rowLabel("macwindow", .indigo, L10n.tr("登录后的行为", "At login"),
                         loginPresentation == .background
                         ? L10n.tr("只显示菜单栏图标，点图标可打开主窗口。", "Start in the menu bar. Click the icon to open the window.")
                         : L10n.tr("登录后显示主窗口，同时保留菜单栏图标。", "Show the main window and keep the menu bar icon."))
                Picker(L10n.tr("登录后的行为", "At login"), selection: $loginPresentation) {
                    ForEach(LoginPresentation.allCases) { mode in Text(mode.title).tag(mode) }
                }
                .labelsHidden().pickerStyle(.segmented).frame(width: 194)
            }
            .disabled(loginLauncher.isBusy)
            if loginLauncher.status == .requiresApproval {
                Label(L10n.tr("需要在“系统设置 → 通用 → 登录项”中批准", "Needs approval in System Settings → General → Login Items", "Требуется разрешение в разделе «Системные настройки» → «Основные» → «Объекты входа и расширения»"),
                      systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }
            if let err = loginLauncher.lastError {
                Label(err.localizedDescription, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }
            Divider().padding(.leading, 42)
            MenuReadoutControls()
            Divider().padding(.leading, 42)
            switchRow("cursorarrow.motionlines", .blue, L10n.tr("悬停预览", "Hover preview"),
                      L10n.tr("悬停 M 查看 CPU、内存、磁盘、网速和废纸篓占用。移入面板可清理废纸篓。", "Hover over M to see CPU, memory, disk, network speed and Trash size. Move into the panel to empty Trash."),
                      isOn: $hoverStatus)
            Divider().padding(.leading, 42)
            switchRow("menubar.rectangle", .indigo, L10n.tr("独立监控小组件", "Standalone monitor"),
                      L10n.tr("单击 M 查看状态，双击打开主窗口，右键查看功能列表。开启小组件后随登录启动，单击显示详细面板。", "Click M for stats, double-click for the main window, right-click for tools. The standalone monitor starts at login and shows a detailed dashboard."),
                      isOn: $showMenuBarWidget, busy: launcher.isBusy)
            if showMenuBarWidget { widgetStatusRow.padding(.leading, 42) }
            if let err = launcher.lastError {
                Label(err.localizedDescription, systemImage: "exclamationmark.triangle.fill")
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
                Label(HealthAlertStrings.widgetRequired, systemImage: "info.circle")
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
                    selection: $appLanguageRaw, choices: AppLanguage.allCases.map(\.rawValue)) {
                (AppLanguage(rawValue: $0) ?? .fallback).pickerLabel
            }
            .onChange(of: appLanguageRaw) { _, newValue in
                AppLanguage.current = AppLanguage(rawValue: newValue) ?? .fallback
                selectable = LanguagePreferences.selectableLanguages()
            }
        }
    }

    private var appearanceSection: some View {
        card(L10n.tr("外观", "Appearance", "Оформление")) {
            HStack(spacing: 12) {
                ForEach(AppearanceMode.allCases) { mode in
                    appearanceChoice(mode)
                }
            }
            .onChange(of: appearanceRaw) { _, newValue in
                AppearanceManager.apply(AppearanceMode(rawValue: newValue) ?? .system)
            }
            Divider()
            switchRow("paintbrush.fill", .purple,
                      L10n.tr("移除背景颜色", "Remove background colors", "Убрать цветной фон"),
                      L10n.tr("使用中性背景，减少渐变色对阅读的干扰。", "Use neutral backgrounds for better readability.", "Заменяет градиенты нейтральным фоном для удобства чтения."),
                      isOn: $removeBackgroundColors)
        }
    }

    private func appearanceChoice(_ mode: AppearanceMode) -> some View {
        let selected = appearanceRaw == mode.rawValue
        let light = Color(red: 0.87, green: 0.91, blue: 1)
        let dark = Color(red: 0.15, green: 0.16, blue: 0.27)
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return Button { appearanceRaw = mode.rawValue } label: {
            VStack(spacing: 8) {
                HStack(spacing: 0) {
                    (mode == .dark ? dark : light)
                    (mode == .light ? light : dark)
                }
                .overlay {
                    HStack(spacing: 10) {
                        VStack(spacing: 9) {
                            HStack(spacing: 4) {
                                Circle().fill(.red)
                                Circle().fill(.orange)
                                Circle().fill(.green)
                            }.frame(width: 26, height: 6)
                            Capsule().fill(accent.opacity(0.7)).frame(width: 30, height: 6)
                        }
                        .padding(8)
                        .frame(maxHeight: .infinity)
                        .background(.white.opacity(0.25))
                        VStack(alignment: .leading, spacing: 7) {
                            Capsule().fill(.indigo).frame(width: 32, height: 6)
                            Capsule().fill(.gray.opacity(0.44)).frame(height: 5)
                        }
                        .padding(.trailing, 10)
                    }
                }
                .frame(height: 58)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                HStack(spacing: 6) {
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(selected ? Color.indigo : .secondary)
                    Text(mode.label).font(.body.weight(.medium))
                }
                .frame(minHeight: 22)
            }
            .padding(8)
            .frame(maxWidth: .infinity)
            .background(selected ? accent.opacity(0.10) : .primary.opacity(0.04), in: shape)
            .overlay { shape.strokeBorder(selected ? Color.indigo : .primary.opacity(0.08), lineWidth: selected ? 2 : 1) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(mode.label))
        .accessibilityAddTraits(selected ? .isSelected : [])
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
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField(L10n.tr("搜索语言", "Search languages", "Поиск языков"), text: $languageSearch)
                        .textFieldStyle(.plain)
                    if !languageSearch.isEmpty {
                        Button { languageSearch = "" } label: { Image(systemName: "xmark") }
                            .buttonStyle(ToolIconStyle())
                            .accessibilityLabel(Text(L10n.tr("清除搜索", "Clear search", "Очистить поиск")))
                    }
                }
                .padding(.horizontal, 10)
                .frame(height: 36)
                .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))

                if filteredLanguages.isEmpty {
                    Text(L10n.tr("没有语言匹配“\(languageSearch)”。", "No languages match “\(languageSearch)”.", "Языки по запросу «\(languageSearch)» не найдены."))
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
            Text(L10n.tr(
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
                    HStack(spacing: 12) {
                        Button {
                            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "folder.fill").font(.title2).foregroundStyle(.blue)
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
                        .help(path)
                        .accessibilityHint(Text(L10n.tr("在访达中显示", "Reveal in Finder", "Показать в Finder")))
                        Button(L10n.tr("移除", "Remove", "Удалить"), role: .destructive) {
                            FolderExclusionPreferences.remove(path)
                            excludedFolders = FolderExclusionPreferences.paths
                            exclusionError = nil
                        }
                        .buttonStyle(ToolActionStyle(.destructive))
                    }
                }
            }

            Button(action: addExcludedFolder) {
                Label(L10n.tr("添加文件夹…", "Add Folder…", "Добавить папку…"), systemImage: "folder.badge.plus")
            }
            .buttonStyle(ToolActionStyle(.primary))

            if let exclusionError {
                Label(exclusionError, systemImage: "exclamationmark.triangle.fill")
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
            return L10n.tr(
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
                HStack {
                    Button(MalwareStrings.updateNow) { updateMalwareBazaar() }
                        .buttonStyle(ToolActionStyle(.primary))
                        .disabled(bazaarUpdating)
                    if bazaarUpdating { ProgressView().controlSize(.small) }
                    Spacer()
                    Button(MalwareStrings.removeKey, role: .destructive) { removeMalwareBazaarKey() }
                        .buttonStyle(ToolActionStyle(.destructive))
                        .disabled(bazaarUpdating)
                }
            } else {
                HStack {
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

    private var aboutSection: some View {
        card(L10n.tr("关于", "About", "О программе")) {
            aboutRow(icon: "chevron.left.forwardslash.chevron.right", tint: .orange,
                     title: L10n.tr("源代码", "Source code", "Исходный код"), caption: L10n.tr("在 GitHub 上浏览代码库", "Browse the codebase on GitHub", "Открыть репозиторий на GitHub"),
                     url: MCConstants.repoURL)
            Divider().padding(.leading, 42)
            aboutRow(icon: "exclamationmark.bubble", tint: .blue,
                     title: L10n.tr("报告问题", "Report an issue", "Сообщить о проблеме"), caption: L10n.tr("提交错误报告和功能请求", "Bug reports and feature requests", "Отчёты об ошибках и предложения"),
                     url: MCConstants.issuesURL)
            Divider().padding(.leading, 42)
            aboutRow(icon: "tag", tint: .green,
                     title: L10n.tr("发行说明", "Release notes", "Примечания к выпуску"), caption: L10n.tr("更新日志和历史版本", "Changelog and previous versions", "История изменений и предыдущие версии"),
                     url: MCConstants.releasesURL)
            Divider().padding(.leading, 42)
            aboutRow(icon: "cup.and.saucer.fill", tint: .yellow,
                     title: L10n.tr("支持上游项目 Mac Sai", "Support the upstream Mac Sai project"), caption: SupporterStrings.supportCaption,
                     url: MCConstants.supportURL)
            Divider().padding(.leading, 42)
            aboutRow(icon: "heart.fill", tint: .pink,
                     title: SupporterStrings.title, caption: SupporterStrings.caption(for: Supporters.names),
                     url: MCConstants.membershipURL)
        }
    }

    private func aboutRow(icon: String, tint: Color, title: String, caption: String, url: URL) -> some View {
        Button {
            NSWorkspace.shared.open(url)
        } label: {
            HStack(spacing: 12) {
                rowLabel(icon, tint, title, caption)
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isLink)
    }

    // MARK: - Widget status (carried over from the old Settings window)

    @ViewBuilder
    private var widgetStatusRow: some View {
        HStack {
            Image(systemName: statusGlyph)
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
