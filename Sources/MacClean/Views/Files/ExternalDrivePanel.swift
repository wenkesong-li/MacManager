import AppKit
import MacCleanKit
import ServiceManagement
import SwiftUI

struct ExternalDriveButton: View {
    let compact: Bool
    let analyze: ((URL) -> Void)?
    @State private var showing = false

    var body: some View {
        let title = L10n.tr("外接磁盘", "External drives")
        Button { showing = true } label: {
            if compact {
                ManagerSymbol("externaldrive.connected.to.line.below")
            } else {
                Label(title, managerSymbol: "externaldrive")
            }
        }
        .buttonStyle(ToolActionStyle(.secondary, compact: compact))
        .help(title + " · NTFS / exFAT / FAT32")
        .accessibilityLabel(title)
        .sheet(isPresented: $showing) { ExternalDrivePanel(analyze: analyze) }
    }
}

private struct ExternalDrivePanel: View {
    let analyze: ((URL) -> Void)?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.reduceWorkspaceMotion) private var reduceMotion
    @State private var monitor = ExternalDriveMonitor.shared
    @State private var ejecting: ExternalDrive?
    @State private var showGuide = false

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 10) {
                ManagerSymbol("externaldrive").font(.title2).foregroundStyle(Color.managerAccent)
                Text(L10n.tr("外接磁盘", "External drives")).font(.title2.bold())
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button { monitor.refresh() } label: {
                    if monitor.refreshing { ProgressView().controlSize(.small) }
                    else { ManagerSymbol("arrow.clockwise") }
                }
                .buttonStyle(ToolIconStyle()).disabled(monitor.refreshing || monitor.busy)
                .accessibilityLabel(L10n.tr("刷新", "Refresh")).help(L10n.tr("刷新", "Refresh"))
                Button { dismiss() } label: { ManagerSymbol("xmark") }
                    .buttonStyle(ToolIconStyle()).keyboardShortcut(.cancelAction)
                    .disabled(monitor.busy).accessibilityLabel(L10n.tr("关闭", "Close"))
            }
            ScrollViewReader { reader in
                ScrollView {
                    VStack(spacing: 12) {
                        if let message = monitor.error ?? monitor.notice {
                            Label(message, managerSymbol: monitor.error == nil ? "checkmark.circle" : "exclamationmark.triangle")
                                .foregroundStyle(monitor.error == nil ? Color.managerAccent : Color.toolDanger)
                                .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                        }
                        if monitor.volumes.isEmpty {
                            if monitor.refreshing {
                                ProgressView(L10n.tr("正在查找磁盘…", "Looking for drives…")).frame(height: 155)
                            } else if monitor.error == nil {
                                VStack(spacing: 10) {
                                    ManagerSymbol("externaldrive.connected.to.line.below")
                                        .font(.system(size: 36)).foregroundStyle(Color.managerAccent)
                                    Text(L10n.tr("未连接外接磁盘", "No external drives connected")).font(.headline)
                                    Text(L10n.tr("插入 U 盘后自动识别 NTFS、exFAT 和 FAT32。",
                                                 "Connect a USB drive to detect NTFS, exFAT and FAT32 automatically."))
                                        .foregroundStyle(Color.managerMuted).multilineTextAlignment(.center)
                                }
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(22).frame(maxWidth: .infinity, minHeight: 155).toolSurface()
                            }
                        }
                        ForEach(monitor.volumes) { drive in card(drive) }
                        pluginGuide.id("ntfs")
                    }
                    .padding(.horizontal, 2)
                }
                .onChange(of: showGuide) {
                    if showGuide { reader.scrollTo("ntfs", anchor: .bottom) }
                }
            }
            HStack {
                Button {
                    if !NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Disk Utility.app")) {
                        monitor.error = DriveError.open.localizedDescription
                    }
                } label: {
                    Label(L10n.tr("磁盘工具", "Disk Utility"), managerSymbol: "wrench.and.screwdriver")
                }.buttonStyle(ToolActionStyle(.secondary, compact: true))
                Spacer()
                Button(L10n.tr("完成", "Done")) { dismiss() }
                    .buttonStyle(ToolActionStyle(.primary)).disabled(monitor.busy)
            }
        }
        .padding(20).frame(width: 568, height: 456)
        .background(GradientBackgroundView(theme: SidebarItem.spaceLens.theme))
        .interactiveDismissDisabled(monitor.busy)
        .onAppear { monitor.start() }.onDisappear { monitor.stop() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            monitor.scheduleRefresh()
        }
        .alert(L10n.tr("安全推出", "Eject safely") + " · " + (ejecting?.name ?? ""),
               isPresented: Binding(get: { ejecting != nil }, set: { if !$0 { ejecting = nil } }),
               presenting: ejecting) { drive in
            Button(L10n.tr("取消", "Cancel"), role: .cancel) {}
            Button(L10n.tr("安全推出", "Eject safely")) {
                monitor.perform(drive) { selected in
                    try await ExternalDrives.eject(selected)
                    monitor.notice = L10n.tr("已安全推出", "Safely ejected") + " · " + selected.name
                }
            }
        } message: { _ in
            Text(L10n.tr("将推出此磁盘上的所有分区。请先保存文件并关闭相关窗口。",
                         "All partitions on this drive will be ejected. Save your files and close related windows first."))
        }
    }

    private func card(_ drive: ExternalDrive) -> some View {
        let access = drive.root == nil ? L10n.tr("未挂载", "Not mounted")
            : drive.writable ? L10n.tr("可读写", "Read & write") : L10n.tr("只读", "Read only")
        let bus = drive.bus == "Disk Image" ? L10n.tr("磁盘映像", "Disk image") : drive.bus
        let info = [drive.format ?? L10n.tr("未识别", "Unknown"), bus, drive.device]
        return VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 12) {
                ManagerSymbol(drive.bus == "USB" ? "externaldrive.connected.to.line.below" : "externaldrive")
                    .font(.system(size: 21)).foregroundStyle(Color.managerAccent)
                    .frame(width: 42, height: 42)
                    .background(Color.managerAccent.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: drive.name).font(.headline).lineLimit(1).truncationMode(.middle).help(drive.name)
                    Text(info.filter { !$0.isEmpty }.joined(separator: " · ")).font(.callout).foregroundStyle(Color.managerMuted)
                        .lineLimit(2)
                }
                Spacer(minLength: 2)
                if monitor.workingID == drive.id { ProgressView().controlSize(.small) }
                Label(access, managerSymbol: drive.root == nil ? "circle.dashed" : drive.writable ? "checkmark.circle" : "lock")
                    .font(.callout.weight(.medium)).foregroundStyle(drive.writable ? Color.managerAccent : .primary)
                    .padding(.horizontal, 9).padding(.vertical, 5).background(.primary.opacity(0.06), in: Capsule())
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let free = drive.free, drive.size > 0 {
                ProgressView(value: 1 - Double(min(free, drive.size)) / Double(drive.size))
                    .tint(Color.managerAccent).accessibilityLabel(SidebarItem.spaceLens.title)
                Text(FileSizeFormatter.format(free) + " " + L10n.tr("可用", "Available") + " / " + FileSizeFormatter.format(drive.size))
                    .font(.callout).monospacedDigit().foregroundStyle(Color.managerMuted)
            } else if drive.size > 0 {
                Text(FileSizeFormatter.format(drive.size)).font(.callout).foregroundStyle(Color.managerMuted)
            }
            if drive.isNTFS && !drive.writable {
                Text(drive.mediaWritable
                     ? L10n.tr("macOS 通常只能读取 NTFS。可将文件拷贝到 Mac。", "macOS usually reads NTFS without write access. You can copy files to your Mac.")
                     : L10n.tr("此磁盘受写保护。", "This drive is write-protected."))
                    .font(.callout).foregroundStyle(Color.managerMuted).fixedSize(horizontal: false, vertical: true)
            } else if drive.root == nil && drive.format == nil {
                Text(L10n.tr("未识别文件系统。请在磁盘工具中检查分区。", "Unknown file system. Inspect the partition in Disk Utility."))
                    .font(.callout).foregroundStyle(Color.managerMuted).fixedSize(horizontal: false, vertical: true)
            }
            ToolButtonFlow {
                if drive.root != nil {
                    Button { open(drive, finder: false) } label: {
                        Label(analyze == nil ? L10n.tr("打开", "Open") : L10n.tr("分析空间", "Analyze storage"),
                              managerSymbol: analyze == nil ? "folder" : "chart.pie")
                    }.buttonStyle(ToolActionStyle(.primary, compact: true))
                    Button(L10n.tr("在访达中打开", "Open in Finder")) { open(drive, finder: true) }
                        .buttonStyle(ToolActionStyle(.secondary, compact: true))
                } else if drive.format != nil {
                    let readOnly = drive.isNTFS && (!drive.mediaWritable || [.disabled, .missing, .unavailable].contains(monitor.plugin))
                    Button(readOnly ? L10n.tr("只读挂载", "Mount read-only") : L10n.tr("挂载", "Mount")) {
                        monitor.perform(drive) { try await ExternalDrives.mount($0, readOnly: readOnly) }
                    }.buttonStyle(ToolActionStyle(.primary, compact: true))
                }
                if drive.isNTFS && drive.root == nil && drive.mediaWritable && [.unknown, .enabled].contains(monitor.plugin) {
                    Button(L10n.tr("只读挂载", "Mount read-only")) {
                        monitor.perform(drive) { try await ExternalDrives.mount($0, readOnly: true) }
                    }.buttonStyle(ToolActionStyle(.secondary, compact: true))
                }
                if drive.isNTFS && !drive.writable && drive.mediaWritable && !showGuide && monitor.plugin != .enabled {
                    Button(L10n.tr("启用读写", "Enable writing")) { showGuide = true }
                        .buttonStyle(ToolActionStyle(.secondary, compact: true))
                }
                Button { ejecting = drive } label: {
                    Label(L10n.tr("安全推出", "Eject safely"), managerSymbol: "eject")
                }.buttonStyle(ToolActionStyle(.secondary, compact: true))
            }.disabled(monitor.busy)
        }
        .padding(16).toolSurface()
    }

    private func open(_ drive: ExternalDrive, finder: Bool) {
        monitor.perform(drive) { selected in
            let live = try await ExternalDrives.current(selected)
            guard let url = live.root, live.connected,
                  (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { throw DriveError.open }
            if finder {
                guard NSWorkspace.shared.open(url) else { throw DriveError.open }
            } else {
                dismiss()
                if let analyze { analyze(url) }
                else { FileWorkspace.shared.active.navigate(url, tab: true) }
            }
        }
    }

    private var pluginGuide: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.16)) { showGuide.toggle() }
            } label: {
                HStack(spacing: 10) {
                    ManagerSymbol("puzzlepiece.extension").foregroundStyle(Color.managerAccent)
                    Text(L10n.tr("NTFS 读写", "NTFS read & write")).font(.headline)
                    Spacer()
                    Text(pluginState).font(.callout).foregroundStyle(Color.managerMuted)
                    ManagerSymbol(showGuide ? "chevron.up" : "chevron.down").font(.caption)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityValue(pluginState)
            if showGuide {
                Divider()
                Text(instructions).fixedSize(horizontal: false, vertical: true)
                if monitor.plugin != .unavailable {
                    ToolButtonFlow {
                        if monitor.plugin == .missing {
                            Button {
                                if !NSWorkspace.shared.open(NTFSPlugin.storeURL) {
                                    monitor.error = L10n.tr("无法打开 App Store，请搜索 NTFSTool。", "Can’t open the App Store. Search for NTFSTool.")
                                }
                            } label: {
                                Label(L10n.tr("前往 App Store", "View in App Store"), managerSymbol: "arrow.up.right.square")
                            }.buttonStyle(ToolActionStyle(.primary, compact: true))
                        } else {
                            Button(L10n.tr("打开 NTFSTool", "Open NTFSTool")) {
                                guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: NTFSPlugin.appID),
                                      NSWorkspace.shared.open(app) else {
                                    monitor.error = DriveError.open.localizedDescription
                                    monitor.refresh()
                                    return
                                }
                            }.buttonStyle(ToolActionStyle(.secondary, compact: true))
                            if monitor.plugin != .enabled {
                                Button(L10n.tr("系统设置", "System Settings")) {
                                    SMAppService.openSystemSettingsLoginItems()
                                }.buttonStyle(ToolActionStyle(.secondary, compact: true))
                            }
                        }
                    }
                    Text(L10n.tr("读写模式仅适用于正常关闭且未加密的 NTFS 卷。",
                                 "Writing requires an unencrypted NTFS volume that was shut down cleanly."))
                        .font(.caption).foregroundStyle(Color.managerMuted).fixedSize(horizontal: false, vertical: true)
                }
            }
        }.padding(16).toolSurface()
    }

    private var pluginState: String {
        switch monitor.plugin {
        case .missing, .unavailable: L10n.tr("可选扩展", "Optional extension")
        case .unknown: "NTFSTool · " + L10n.tr("已安装", "Installed")
        case .disabled: "NTFSTool · " + L10n.tr("未启用", "Disabled")
        case .enabled: "NTFSTool · " + L10n.tr("已启用", "Enabled")
        }
    }

    private var instructions: String {
        switch monitor.plugin {
        case .missing:
            L10n.tr("获取免费版 NTFSTool 后，打开应用并在系统设置中启用文件系统扩展。仅查看和拷贝到 Mac 无需安装。",
                    "Get the free NTFSTool app, open it and enable its file system extension in System Settings. Reading and copying to your Mac requires no install.")
        case .disabled, .unknown:
            L10n.tr("在系统设置的「登录项与扩展」中打开「文件系统扩展」，启用 NTFSTool。",
                    "Turn on NTFSTool in System Settings under Login Items & Extensions → File System Extensions.")
        case .enabled:
            L10n.tr("已连接的只读磁盘请先安全推出再重新插入。请以磁盘显示的读写状态为准。",
                    "Safely eject and reconnect any read-only drive. Check the access mode shown for the drive.")
        case .unavailable:
            L10n.tr("此扩展需要 macOS 26 或更高版本才能写入 NTFS。", "This extension requires macOS 26 or later to write to NTFS.")
        }
    }
}
