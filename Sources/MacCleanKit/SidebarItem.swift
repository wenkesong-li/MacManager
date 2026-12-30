import Foundation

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

    // Grouped with the main pages without shifting existing ⌘1…⌘9 shortcuts.
    case diskHogs = "开发者管理"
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

    // Append new routes to preserve existing hot-key registration IDs.
    case aiBuilds = "AI 缓存与构建"
    case devControl = "环境控制"
    case imageViewer = "图片预览"

    // Presentation only. Keep route identifiers and registration order stable.
    private static let pageGroups: [[SidebarItem]] = [
        [.diskHogs, .devControl, .skills, .aiBuilds, .projectJunk],
        [.systemJunk, .mailAttachments, .trashBins, .malwareRemoval, .cleanHistory],
        [.privacy, .wifiNetworks, .appPermissions],
        [.optimization, .maintenance],
        [.uninstaller, .unusedApps, .updater, .extensions, .browserExtensions],
        [.spaceLens, .largeOldFiles, .duplicates, .shredder],
    ]

    public var sidebarPages: [SidebarItem] {
        Self.pageGroups.first { $0.contains(self) } ?? [self]
    }

    public var sidebarParent: SidebarItem { sidebarPages.first ?? self }

    public var sidebarTitle: String {
        switch self {
        case .systemJunk: L10n.tr("清理与维护", "Care")
        case .privacy: L10n.tr("隐私安全", "Privacy")
        case .optimization: L10n.tr("性能与维护", "Performance")
        case .uninstaller: L10n.tr("应用中心", "Apps")
        case .spaceLens: L10n.tr("文件空间", "Files")
        case .smartScan: L10n.tr("概览", "Overview")
        case .diskHogs: L10n.tr("开发空间", "Developer")
        default: title
        }
    }

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .systemJunk: L10n.tr("缓存与日志", "Caches & logs")
        case .uninstaller: L10n.tr("已装应用", "Installed apps")
        case .unusedApps: L10n.tr("闲置应用", "Inactive apps")
        case .updater: L10n.tr("版本更新", "Updates")
        case .privacy: L10n.tr("使用痕迹", "Activity history")
        case .appPermissions: L10n.tr("应用授权", "App access")
        case .largeOldFiles: L10n.tr("大文件与旧文件", "Large & old files")
        case .duplicates: L10n.tr("查找副本", "Find duplicates")
        case .shredder: L10n.tr("安全抹除", "Secure erase")
        case .spaceLens: L10n.tr("空间分布", "Disk usage")
        case .malwareRemoval: L10n.tr("恶意软件检查", "Malware check")
        case .optimization: L10n.tr("进程与启动项", "Processes & login")
        case .maintenance: L10n.tr("维护任务", "Maintenance")
        case .projectJunk: L10n.tr("项目清理", "Project cleanup")
        case .cleanHistory: L10n.tr("操作记录", "Cleanup log")
        case .extensions: L10n.tr("系统扩展", "System extensions", "Системные расширения")
        case .diskHogs: L10n.tr("开发资源", "Developer resources")
        case .skills: L10n.tr("Skill 管理", "Skills")
        case .aiBuilds: L10n.tr("AI 缓存与构建", "AI Cache & Builds")
        case .devControl: L10n.tr("环境与部署", "Environments")
        case .menuBar: L10n.tr("菜单栏与程序坞", "Menu Bar & Dock")
        case .awake: L10n.tr("保持唤醒", "Keep Awake")
        case .captures: L10n.tr("截图与录屏", "Capture & Record")
        case .clips: L10n.tr("剪贴板", "Clipboard")
        case .archives: L10n.tr("压缩与解压", "Archives")
        case .fileBrowser: L10n.tr("访达增强", "File Browser")
        case .imageViewer: L10n.tr("图片预览", "Image Viewer")
        case .finderActions: L10n.tr("右键管理", "Finder Actions")
        default: L10n.tr(rawValue)
        }
    }

    // A single definition for links, menu icons, section membership and search.
    private struct Definition {
        let slug: String
        let symbol: String
        let group: SidebarSection
        let aliases: String

        init(_ slug: String, _ symbol: String, _ group: SidebarSection, _ aliases: String) {
            self.slug = slug
            self.symbol = symbol
            self.group = group
            self.aliases = aliases
        }
    }

    private var definition: Definition {
        switch self {
        case .smartScan: Definition("smart-scan", "macwindow", .main,
            "首页 总览 CPU 内存 磁盘 电池 状态 home overview system memory")
        case .systemJunk: Definition("system-junk", "sparkles", .cleanup,
            "系统缓存 日志 清理垃圾 cache logs cleanup")
        case .mailAttachments: Definition("mail-attachments", "paperclip", .cleanup,
            "邮件 下载附件 mail attachments")
        case .trashBins: Definition("trash-bins", "trash", .cleanup,
            "垃圾桶 清空 trash bin")
        case .malwareRemoval: Definition("malware", "shield.lefthalf.filled", .protection,
            "安全扫描 病毒 木马 malware security")
        case .privacy: Definition("privacy", "hand.raised", .protection,
            "历史记录 浏览器 隐私数据 privacy cookies")
        case .wifiNetworks: Definition("wifi-networks", "wifi", .protection,
            "无线网络 热点 WiFi wifi")
        case .appPermissions: Definition("app-permissions", "lock.shield", .protection,
            "系统授权 完全磁盘访问权限 录屏权限 permission privacy")
        case .optimization: Definition("optimization", "waveform.path.ecg", .performance,
            "进程 默认应用 登录项 启动项 CPU memory processes login items")
        case .maintenance: Definition("maintenance", "wrench.and.screwdriver", .performance,
            "维护任务 DNS maintenance")
        case .uninstaller: Definition("uninstaller", "square.grid.2x2", .applications,
            "移除应用 卸载 清除残留 remove uninstall")
        case .extensions: Definition("extensions", "puzzlepiece.extension", .applications,
            "扩展管理 拓展管理 系统拓展 偏好设置面板 插件 Internet plug-ins preference panes")
        case .updater: Definition("updater", "arrow.down.app", .applications,
            "升级 软件更新 应用内更新 update upgrade")
        case .spaceLens: Definition("space-lens", "internaldrive", .files,
            "空间分析 存储分析 磁盘占用 占用变化 目录 大小 disk treemap storage changes growth 外接磁盘 U盘 U 盘 移动硬盘 Windows USB NTFS exFAT FAT32 NTFSTool external drives")
        case .largeOldFiles: Definition("large-old-files", "doc.text.magnifyingglass", .files,
            "大文件 旧文件 下载文件 下载整理 安装包 压缩包 downloads installers archives large files")
        case .duplicates: Definition("duplicates", "square.on.square", .files,
            "去重 重复照片 相同文件 duplicates")
        case .shredder: Definition("shredder", "scissors", .files,
            "彻底删除 安全擦除 shred erase")
        case .browserExtensions: Definition("browser-extensions", "globe", .applications,
            "扩展管理 拓展管理 浏览器拓展 浏览器插件 Safari Chrome Firefox Edge")
        case .diskHogs: Definition("disk-hogs", "terminal", .main,
            "开发者数据管理 开发者磁盘占用 开发工具 安装包 安装程序 工具链 缓存 版本 SDK Xcode Docker Homebrew Node Node.js MySQL Redis Nginx Python Go JDK Java Maven PostgreSQL 运行环境 developer data disk hogs")
        case .projectJunk: Definition("project-junk", "shippingbox", .main,
            "项目编译 缓存 node_modules build project")
        case .cleanHistory: Definition("clean-history", "clock.arrow.circlepath", .cleanup,
            "恢复 撤销 还原 restore undo history")
        case .unusedApps: Definition("unused-apps", "app.dashed", .applications,
            "闲置应用 unused apps")
        case .skills: Definition("skills", "sparkles.rectangle.stack", .main,
            "Skill管理 技能 技能管理 本机技能 社区推荐")
        case .aiBuilds: Definition("ai-builds", "cpu", .main,
            "全量扫描 AI缓存 项目缓存 AI缓存与构建 AI编译 AI 编译 AI构建 AI 构建 缓存清理 构建产物 编译产物 旧版本 旧包 Codex Claude Cursor DerivedData SwiftPM build artifacts")
        case .devControl: Definition("dev-control", "server.rack", .main,
            "软件自启动 开机自启 登录启动 快捷启动 运行服务 环境管理 服务管理 FlyEnv launch apps services MinIO Nacos Redis MySQL Nginx 管理服务 重启")
        case .menuBar: Definition("menu-bar", "menubar.rectangle", .utilities,
            "任务栏管理 菜单栏管理 聚合浮窗 图标搜索 Dock 状态栏 快捷键 taskbar shortcuts")
        case .awake: Definition("keep-awake", "cup.and.saucer", .utilities,
            "合盖 盒盖 息屏 锁屏 后台运行 防睡眠 常亮 防休眠 咖啡因 lid sleep caffeine caffeinated keep awake")
        case .captures: Definition("captures", "camera.viewfinder", .utilities,
            "屏幕快照 截屏 截图管理 屏幕录制 GIF 录屏 screenshot recording OCR 马赛克 标注 翻译 贴图 取色 配色 识别文字 translate pin capture")
        case .clips: Definition("clips", "doc.on.clipboard", .utilities,
            "剪切板 复制 粘贴 clipboard paste")
        case .archives: Definition("archives", "doc.zipper", .utilities,
            "压缩 解压 zip rar tar 7z")
        case .fileBrowser: Definition("file-browser", "rectangle.split.2x1", .utilities,
            "访达 文件管理 双栏 四栏 标签页 finder qspace file browser 外接磁盘 U盘 U 盘 移动硬盘 USB NTFS exFAT FAT32 external drives")
        case .imageViewer: Definition("image-viewer", "photo.on.rectangle", .utilities,
            "看图 图片查看器 照片 浏览 相册 预览 JPG JPEG PNG HEIC WebP GIF TIFF BMP photos picture preview image viewer")
        case .finderActions: Definition("finder-actions", "cursorarrow.click.2", .utilities,
            "访达 上下文菜单 快速操作 服务 finder right click context menu")
        case .settings: Definition("settings", "gearshape", .main,
            "主题 外观 快捷键 键盘 自启动 开机 更新 许可设置 licenses about shortcuts settings theme")
        }
    }

    public var deepLinkID: String { definition.slug }
    public var icon: String { definition.symbol }
    public var section: SidebarSection { definition.group }

    private static let links = Dictionary(uniqueKeysWithValues: allCases.map { ($0.deepLinkID, $0) })

    public init?(deepLinkID: String) {
        guard let item = Self.links[deepLinkID] else { return nil }
        self = item
    }

    package func matchesTool(_ term: String) -> Bool {
        ToolQuery(term).rank(self) != nil
    }

    /// Titles follow the current app language. Stable slugs and aliases work
    /// even when the UI language differs from the user's query.
    package struct ToolQuery {
        private let tokens: [String]
        private let phrase: String

        package init(_ text: String) {
            tokens = Self.normalize(text).split(whereSeparator: \.isWhitespace).map(String.init)
            phrase = tokens.joined()
        }

        private static func normalize(_ value: String) -> String {
            value.folding(options: [.diacriticInsensitive, .widthInsensitive], locale: .current)
                .lowercased().replacingOccurrences(of: "-", with: " ")
        }

        fileprivate func rank(_ item: SidebarItem) -> Int? {
            guard !phrase.isEmpty else { return 0 }
            let d = item.definition
            let names = [item.title, item.rawValue, item.sidebarTitle, d.slug]
                .map { Self.normalize($0).filter { !$0.isWhitespace } }
            if names.contains(phrase) { return 0 }
            if names.contains(where: { $0.hasPrefix(phrase) }) { return 1 }
            if names.contains(where: { $0.contains(phrase) }) { return 2 }
            let aliases = Self.normalize(d.aliases)
            if aliases.contains(phrase) { return 3 }
            let words = names + [aliases, Self.normalize(item.sidebarParent.sidebarTitle),
                                 Self.normalize(d.group.title)]
            guard tokens.allSatisfy({ token in words.contains(where: { $0.contains(token) }) }) else { return nil }
            return 4
        }

        package var results: [SidebarItem] {
            guard !phrase.isEmpty else { return [] }
            return SidebarItem.allCases.compactMap { item in
                rank(item).map { ($0, item) }
            }.sorted { $0.0 < $1.0 }.map(\.1)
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

public enum SidebarSection: String, CaseIterable, Identifiable, Sendable {
    case main = ""
    case utilities = "效率工具"
    case cleanup = "清理"
    case protection = "防护"
    case performance = "性能"
    case applications = "应用"
    case files = "文件"

    public var id: String { rawValue }
    public var title: String { self == .utilities ? L10n.tr("效率工具", "Utilities") : L10n.tr(rawValue) }

    public var items: [SidebarItem] {
        shortcutItems.filter { $0.sidebarParent == $0 }
    }

    /// Home can also pin a specific developer tab. Settings has its own footer.
    package var shortcutItems: [SidebarItem] {
        SidebarItem.allCases.filter { $0.section == self && $0 != .settings }
    }
}
