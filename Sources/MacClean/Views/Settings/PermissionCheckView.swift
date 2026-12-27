import AppKit
import CoreGraphics
import Darwin
import MacCleanKit
import ServiceManagement
import SwiftUI

/// Does not request access, read clipboard contents, or enumerate folders.
struct PermissionCheckView: View {
    @Environment(AppState.self) private var state
    @Environment(\.moduleIsSelected) private var visible
    @AppStorage("showMenuBarWidget") private var widgetEnabled = false
    @AppStorage("clips.history.enabled") private var clipsEnabled = false
    @AppStorage(CaptureManager.saveKey) private var savesScreenshots = true

    @State private var refreshID = 0
    @State private var lastCheck: Date?
    @State private var checking = false
    @State private var disk: Check = .pending
    @State private var screen: Check = .pending
    @State private var automation: Check = .pending
    @State private var clipboard: Check = .pending
    @State private var login: Check = .pending
    @State private var widget: Check = .pending
    @State private var folder: URL?
    @State private var folderAccess: Check = .pending
    @State private var failedToOpen = false

    private enum Check: Sendable {
        case pending, passed, denied, unknown, ask, firstUse, off, notRunning, missing, unregistered

        var label: String {
            switch self {
            case .pending: L10n.tr("待检查", "Unchecked")
            case .passed: L10n.tr("检测通过", "Passed")
            case .denied: L10n.tr("访问受限", "Restricted")
            case .unknown: L10n.tr("无法确认", "Unknown")
            case .ask: L10n.tr("按需询问", "Ask on use")
            case .firstUse: L10n.tr("按需确认", "On first use")
            case .off: L10n.tr("未启用", "Off")
            case .notRunning: L10n.tr("未运行", "Not running")
            case .missing: L10n.tr("未找到", "Missing")
            case .unregistered: L10n.tr("未注册", "Unregistered")
            }
        }

        var requiresAttention: Bool {
            self == .denied || self == .missing || self == .unregistered || self == .notRunning
        }

        var color: Color {
            if self == .passed { return .green }
            return requiresAttention ? .orange : .secondary
        }

        var symbol: String {
            if self == .passed { return "checkmark.circle.fill" }
            return requiresAttention ? "exclamationmark.circle.fill" : "minus.circle"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.tr("权限检查", "Permission checks"))
                        .font(.headline).accessibilityAddTraits(.isHeader)
                    Text(summary)
                        .font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Button { refreshID += 1 } label: {
                    HStack(spacing: 6) {
                        if checking {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "arrow.clockwise")
                        }
                        Text(L10n.tr("重新检查", "Recheck"))
                    }
                }
                .buttonStyle(ToolActionStyle(.primary, compact: true))
                .fixedSize()
                .disabled(checking)
            }

            VStack(spacing: 0) {
                row("internaldrive.fill", .indigo, L10n.tr("完全磁盘访问权限", "Full Disk Access"),
                    disk == .passed
                        ? L10n.tr("清理与权限总览可访问检测用的受保护文件，其他目录仍可能受限。", "Cleanup and permission tools can open the protected test file. Other folders may still be restricted.")
                        : L10n.tr("深度清理与权限总览需要访问受保护的文件。允许后请重新启动应用。", "Deep cleanup and permission listings need access to protected files. Restart the app after granting access."),
                    disk) { openSettings(.fullDiskAccess) }
                Divider()
                row("camera.viewfinder", .cyan, L10n.tr("屏幕录制", "Screen recording"),
                    screen == .passed
                        ? L10n.tr("可使用全屏、窗口与选区截图。", "Used for full screen, window and selection captures.")
                        : L10n.tr("截图前需允许录制屏幕。首次使用时可在截图管理中发起授权，允许后请重新启动应用。", "Allow screen recording to capture screenshots. Start a capture to request access, then restart the app."),
                    screen) { openSettings(.screenRecording) }
                Divider()
                row("doc.on.clipboard.fill", .blue, L10n.tr("剪贴板历史", "Clipboard history"),
                    clipboardHint, clipboard, actionTitle: clipsEnabled && (clipboard == .denied || clipboard == .ask) ? nil : manage) {
                    if clipsEnabled && (clipboard == .denied || clipboard == .ask) {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security") {
                            openURL(url)
                        }
                    } else {
                        state.selectedSidebarItem = .clips
                    }
                }
                Divider()
                row("gearshape.2.fill", .purple, L10n.tr("自动化", "Automation"),
                    automation == .unknown
                        ? L10n.tr("仅在“系统事件”运行时可检测。首次在优化中管理登录项时，按系统提示授权。", "Checks require System Events to be running. Follow the prompt when managing login items in Optimization.")
                        : L10n.tr("优化工具通过“系统事件”查看和管理登录项。", "Optimization uses System Events to view and manage login items."),
                    automation) { openSettings(.automation) }
            }
            .padding(.horizontal, 18).padding(.vertical, 8).toolSurface()

            VStack(spacing: 0) {
                row("power", .teal, L10n.tr("登录时启动", "Launch at login"),
                    L10n.tr("在通用设置中启用。如被系统阻止，请在“登录项与扩展”中允许。", "Enable in General. If blocked, allow the app in Login Items & Extensions."),
                    login) { SMAppService.openSystemSettingsLoginItems() }
                Divider()
                row("menubar.rectangle", .blue, L10n.tr("菜单栏小组件", "Menu bar widget"),
                    widgetHint, widget, actionTitle: widget == .denied ? nil : manage) {
                    if widget == .denied {
                        SMAppService.openSystemSettingsLoginItems()
                    } else {
                        state.selectedSidebarItem = .menuBar
                    }
                }
            }
            .padding(.horizontal, 18).padding(.vertical, 8).toolSurface()

            row("folder.fill", .orange, L10n.tr("文件夹读写", "Folder access"),
                folderHint, folderAccess, actionTitle: L10n.tr("选择文件夹", "Choose folder")) {
                chooseFolder()
            }
            .padding(.horizontal, 18).padding(.vertical, 8).toolSurface()

            if let lastCheck {
                HStack(spacing: 4) {
                    Text(L10n.tr("上次检查", "Last checked"))
                    Text(lastCheck.formatted(date: .omitted, time: .standard)).monospacedDigit()
                }
                .font(.caption).foregroundStyle(.secondary)
            }
        }
        .task(id: visible ? refreshID : nil) {
            if visible { await refresh() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if visible { refreshID += 1 }
        }
        .onChange(of: MenuBarLauncher.shared.isBusy) { _, busy in
            if !busy && visible { refreshID += 1 }
        }
        .onChange(of: savesScreenshots) { _, _ in
            folder = nil
            folderAccess = .pending
            refreshID += 1
        }
        .alert(L10n.tr("无法打开系统设置", "Couldn’t open System Settings"), isPresented: $failedToOpen) {
            Button(L10n.tr("好", "OK"), role: .cancel) {}
        } message: {
            Text(L10n.tr("请手动前往“系统设置”中的“隐私与安全性”。", "Go to Privacy & Security in System Settings."))
        }
    }

    private var manage: String { L10n.tr("管理", "Manage") }

    private var summary: String {
        let count = [disk, screen, automation, clipboard, login, widget, folderAccess]
            .filter(\.requiresAttention).count
        if count > 0 {
            return L10n.tr("有 \(count) 项需要留意，仅开启所需的权限。", "Items needing attention: \(count). Enable only the access you need.")
        }
        return L10n.tr("仅检查当前状态，按需开启对应权限。", "Enable only the access you need. Checks never request permission.")
    }

    private var clipboardHint: String {
        switch clipboard {
        case .firstUse:
            L10n.tr("首次记录时按系统提示确认是否允许从其他 App 粘贴。", "Follow the system prompt on first use to allow pasting from other apps.")
        case .denied, .ask:
            L10n.tr("在系统设置中搜索“粘贴”，允许从其他 App 粘贴以记录历史。", "Search for “Paste” in System Settings and allow pasting from other apps to keep history.")
        case .unknown:
            L10n.tr("此系统无法查询粘贴权限，请在剪贴板管理中确认是否有新记录。", "Paste access cannot be checked on this system. Check for new entries in Clipboard.")
        default:
            L10n.tr("在剪贴板管理中启用历史记录。检查不会读取剪贴板内容。", "Enable history in Clipboard. This check never reads clipboard contents.")
        }
    }

    private var widgetHint: String {
        switch widget {
        case .missing:
            L10n.tr("应用中缺少小组件，请重新安装完整的应用。", "The widget is missing. Reinstall the complete app bundle.")
        case .notRunning, .unregistered:
            L10n.tr("请在菜单栏管理中关闭再开启小组件，重新注册并启动。", "Turn the widget off and on in Menu Bar to register and start it again.")
        case .denied:
            L10n.tr("请在“登录项与扩展”中允许小组件在后台运行。", "Allow the widget to run in the background in Login Items & Extensions.")
        default:
            L10n.tr("小组件启用后会在登录时启动，显示系统状态。", "When enabled, the widget launches at login to show system status.")
        }
    }

    private var folderHint: String {
        if let folder {
            let path = (folder.path as NSString).abbreviatingWithTildeInPath
            return path + "\n" + (folderAccess == .denied
                ? L10n.tr("请改用可读写目录，或检查“隐私与安全性”中的“文件与文件夹”。", "Choose a writable folder or check Files & Folders in Privacy & Security.")
                : L10n.tr("仅检查此目录的读写权限，不创建文件。", "Checks permissions for this folder only. No files are created."))
        }
        return savesScreenshots
            ? L10n.tr("选择截图、压缩或解压要用的文件夹。只检查所选目录，不修改保存位置。", "Choose a screenshot or archive folder to check. This won’t change your save location.")
            : L10n.tr("截图仅复制到剪贴板，无需保存目录。可选择要检查的压缩或解压目录。", "Clipboard-only captures need no folder. You can still check an archive destination.")
    }

    private func row(_ icon: String, _ tint: Color, _ title: String, _ detail: String,
                     _ result: Check, actionTitle: String? = nil, action: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(tint.gradient, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) { heading(title, result) }.fixedSize()
                    VStack(alignment: .leading, spacing: 3) { heading(title, result) }
                }
                Text(detail)
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(actionTitle ?? L10n.tr("系统设置", "System Settings"), action: action)
                .buttonStyle(ToolActionStyle(.secondary, compact: true))
                .fixedSize().accessibilityHint(title)
        }
        .frame(minHeight: 54)
        .padding(.vertical, 7)
    }

    @ViewBuilder private func heading(_ title: String, _ result: Check) -> some View {
        Text(title).font(.body.weight(.medium))
        Label(result.label, systemImage: result.symbol)
            .font(.caption.weight(.medium)).foregroundStyle(result.color)
    }

    private func openSettings(_ permission: PrivacyPermission) {
        openURL(AppPermissionsSettings.url(for: permission))
    }

    private func openURL(_ url: URL) {
        failedToOpen = !NSWorkspace.shared.open(url)
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = L10n.tr("检查此文件夹", "Check folder")
        if let folder {
            panel.directoryURL = folder
        } else if savesScreenshots {
            panel.directoryURL = CaptureManager.shared.directory
        }
        if panel.runModal() == .OK, let selected = panel.url {
            folder = selected
            folderAccess = .pending
            refreshID += 1
        }
    }

    private func refresh() async {
        checking = true
        defer { if !Task.isCancelled { checking = false } }
        let database = AppPermissionsClient.live().systemDatabaseURL
        let destination = folder
        screen = CGPreflightScreenCaptureAccess() ? .passed : .denied
        clipboard = clipboardCheck()
        login = serviceCheck(SMAppService.mainApp.status)
        let launcher = MenuBarLauncher.shared
        if !widgetEnabled {
            widget = .off
        } else if launcher.isBusy {
            widget = .pending
        } else if launcher.helperAppURL() == nil {
            widget = .missing
        } else {
            widget = serviceCheck(launcher.status, requested: true)
            if widget == .passed,
               !NSRunningApplication.runningApplications(withBundleIdentifier: MCConstants.menuBundleIdentifier)
                .contains(where: { !$0.isTerminated }) {
                widget = .notRunning
            }
        }

        let results = await Task.detached(priority: .utility) {
            (Self.protectedFileCheck(database), Self.automationCheck(), Self.directoryCheck(destination))
        }.value
        guard !Task.isCancelled else { return }
        (disk, automation, folderAccess) = results
        lastCheck = Date()
    }

    private func clipboardCheck() -> Check {
        guard clipsEnabled else { return .off }
        guard #available(macOS 15.4, *) else { return .unknown }
        switch NSPasteboard.general.accessBehavior {
        case .alwaysDeny: return .denied
        case .alwaysAllow: return .passed
        case .ask: return .ask
        case .default: return .firstUse
        @unknown default: return .unknown
        }
    }

    private func serviceCheck(_ status: SMAppService.Status, requested: Bool = false) -> Check {
        switch status {
        case .enabled: .passed
        case .requiresApproval: .denied
        case .notRegistered: requested ? .unregistered : .off
        case .notFound: requested ? .unregistered : .unknown
        @unknown default: .unknown
        }
    }

    // macOS has no public Full Disk Access status API. Probe the same protected
    // system file used by Permissions Overview, without reading its contents.
    nonisolated private static func protectedFileCheck(_ url: URL) -> Check {
        let fd = Darwin.open(url.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        guard fd >= 0 else { return fileError(errno) }
        Darwin.close(fd)
        return .passed
    }

    nonisolated private static func directoryCheck(_ url: URL?) -> Check {
        guard let url else { return .pending }
        let fd = Darwin.open(url.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        guard fd >= 0 else { return fileError(errno) }
        defer { Darwin.close(fd) }
        return Darwin.faccessat(fd, ".", R_OK | W_OK | X_OK, 0) == 0 ? .passed : fileError(errno)
    }

    nonisolated private static func fileError(_ code: Int32) -> Check {
        switch code {
        case EPERM, EACCES, EROFS: .denied
        default: .unknown
        }
    }

    nonisolated private static func automationCheck() -> Check {
        let target = NSAppleEventDescriptor(bundleIdentifier: "com.apple.systemevents")
        guard let address = target.aeDesc else { return .unknown }
        let result = AEDeterminePermissionToAutomateTarget(address, typeWildCard, typeWildCard, false)
        switch Int(result) {
        case Int(noErr): return .passed
        case errAEEventNotPermitted: return .denied
        case errAEEventWouldRequireUserConsent: return .ask
        default: return .unknown
        }
    }
}
