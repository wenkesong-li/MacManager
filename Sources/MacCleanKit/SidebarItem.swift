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

    // Append new routes to preserve existing hot-key registration IDs.
    case aiBuilds = "AI 缓存与构建"
    case devControl = "环境控制"

    /// Nested pages have independent shortcuts and deep links but share one sidebar row.
    public var sidebarParent: SidebarItem {
        switch self {
        case .skills, .aiBuilds, .devControl: .diskHogs
        default: self
        }
    }

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .diskHogs: DiskHogsText.title
        case .skills: L10n.tr(rawValue, "Skills")
        case .aiBuilds: L10n.tr(rawValue, "AI Cache & Builds")
        case .devControl: L10n.tr(rawValue, "Environment Control")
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
        case .aiBuilds: "ai-builds"
        case .devControl: "dev-control"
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

    package var searchAliases: String {
        switch self {
        case .diskHogs: "开发者数据管理 开发者磁盘占用 开发工具 安装包 安装程序 工具链 缓存 版本 SDK Xcode Docker Homebrew Node Node.js MySQL Redis Nginx Python Go JDK Java Maven PostgreSQL 运行环境 developer data disk hogs"
        case .skills: "Skill管理 技能 技能管理 本机技能 社区推荐"
        case .devControl: "软件自启动 开机自启 登录启动 快捷启动 运行服务 环境管理 服务管理 FlyEnv launch apps services"
        case .aiBuilds: "AI缓存与构建 AI编译 AI 编译 AI构建 AI 构建 缓存清理 构建产物 编译产物 旧版本 旧包 Codex Claude Cursor DerivedData SwiftPM build artifacts"
        case .menuBar: "任务栏管理 菜单栏管理 聚合浮窗 图标搜索 Dock 状态栏 快捷键 taskbar shortcuts"
        case .clips: "剪切板 复制 粘贴 clipboard paste"
        case .awake: "合盖 盒盖 息屏 锁屏 后台运行 防睡眠 常亮 防休眠 咖啡因 lid sleep caffeine caffeinated keep awake"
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
        case .diskHogs: "chevron.left.forwardslash.chevron.right"
        case .aiBuilds: "shippingbox.fill"
        case .devControl: "switch.2"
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

    public var section: SidebarSection {
        switch self {
        case .smartScan, .diskHogs, .skills, .aiBuilds, .devControl: .main
        case .systemJunk, .mailAttachments, .trashBins, .projectJunk, .cleanHistory: .cleanup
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

public enum SidebarSection: String, CaseIterable, Identifiable, Sendable {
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
        shortcutItems.filter { $0.sidebarParent == $0 }
    }

    /// Home can also pin a specific developer tab. Settings has its own footer.
    package var shortcutItems: [SidebarItem] {
        SidebarItem.allCases.filter { $0.section == self && $0 != .settings }
    }
}
