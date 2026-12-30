import AppKit
import SwiftUI
import UniformTypeIdentifiers
import MacCleanKit

struct AppPermissionsView: View {
    @State private var permissionFilter: PrivacyPermission?
    @State private var snapshot = AppPermissionsSnapshot(grants: [], listing: .loaded)
    @State private var isLoading = true
    private let client = AppPermissionsClient.live()

    private var apps: [AppPermissionApp] {
        guard let permissionFilter else { return AppPermissionOverview.apps(from: snapshot.grants) }
        return AppPermissionOverview.apps(from: snapshot.grants.filter { $0.permission == permissionFilter })
    }

    var body: some View {
        VStack(spacing: 0) {
            ToolHeadingLayout {
                ToolHeader(item: .appPermissions, subtitle: L10n.tr(
                    "查看每个应用的权限。更改权限请前往系统设置。",
                    "Review each app’s permissions. Make changes in System Settings.",
                    "Просматривайте разрешения приложений. Изменения доступны в Системных настройках."
                ))
                Button {
                    Task { await reload() }
                } label: {
                    Label(L10n.tr("刷新", "Refresh", "Обновить"), managerSymbol: "arrow.clockwise")
                }
                .buttonStyle(ToolActionStyle(.secondary))
                .disabled(isLoading)
                .help(L10n.tr("重新读取权限列表", "Reload the permission list", "Заново прочитать список разрешений"))
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)

            VStack(spacing: 0) {
                if isLoading {
                    ProtectionMessage(symbol: "lock.shield", text: L10n.tr("正在读取权限…", "Reading permissions…", "Чтение разрешений…"), loading: true)
                } else {
                    if snapshot.listing == .loaded {
                        ToolHeadingLayout(spacing: 8, minimumTitleWidth: 142) {
                            Text(grantCountLabel(apps.reduce(0) { $0 + $1.grants.count }))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                            Picker(L10n.tr("筛选权限", "Filter permissions", "Фильтр разрешений"), selection: $permissionFilter) {
                                Text(L10n.tr("全部权限", "All permissions", "Все разрешения")).tag(nil as PrivacyPermission?)
                                ForEach(PrivacyPermission.allCases) { permission in
                                    Text(permissionTitle(permission)).tag(Optional(permission))
                                }
                            }
                            .labelsHidden()
                            .frame(minWidth: 125, maxWidth: 280)
                        }
                        .padding(14)
                        Divider()
                    }
                    list
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 17))
            .toolSurface()
            .padding(.horizontal, 24)
            .padding(.bottom, 20)
        }
        .task { await reload() }
        .respondsToModuleShortcuts(onScan: { Task { await reload() } }, canScan: !isLoading)
    }

    private var list: some View {
        List {
            if snapshot.listing != .loaded {
                listingBanner
            }

            if snapshot.listing == .loaded {
                if apps.isEmpty {
                    Text(L10n.tr(
                        "未列出任何应用。",
                        "No apps listed.",
                        "Приложения не показаны."
                    ))
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .listRowSeparator(.hidden)
                } else {
                    ForEach(apps) { app in
                        appSection(app)
                    }
                }
            }

            settingsJumpSection
        }
        .listStyle(.inset)
        .scrollContentBackground(.hidden)
    }

    private func appSection(_ app: AppPermissionApp) -> some View {
        Section {
            ForEach(app.grants) { grant in
                grantRow(grant)
            }
        } header: {
            HStack(spacing: 8) {
                Image(nsImage: icon(for: app))
                    .resizable()
                    .frame(width: 26, height: 26)
                Text(displayName(for: app))
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Text(grantCountLabel(app.grants.count))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func grantRow(_ grant: AppPermissionGrant) -> some View {
        ToolHeadingLayout(spacing: 8, minimumTitleWidth: 224) {
            HStack(spacing: 10) {
                ManagerSymbol(permissionIcon(grant.permission))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 30, height: 30)
                    .background(Color.accentColor.opacity(0.1), in: RoundedRectangle(cornerRadius: 9))
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text(permissionTitle(grant.permission))
                            .font(.system(size: 13, weight: .medium))
                        if grant.isLimited {
                            Text(L10n.tr("受限", "Limited", "Ограничено"))
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(.secondary.opacity(0.12), in: Capsule())
                        }
                    }
                    if let target = grant.indirectObjectIdentifier, !target.isEmpty {
                        Text(L10n.format("控制 \(target)", "Controls \(target)", "Управляет \(target)"))
                            .font(.system(size: 11))
                            .foregroundStyle(Color.managerMuted)
                    }
                }
            }
            let open = L10n.tr("在系统设置中打开", "Open in System Settings", "Открыть в Системных настройках")
            Button(open) {
                client.openSettings(for: grant.permission)
            }
            .buttonStyle(ToolActionStyle(.secondary, compact: true))
            .accessibilityLabel(open + " · " + permissionTitle(grant.permission))
        }
        .padding(.vertical, 6)
    }

    private var settingsJumpSection: some View {
        Section {
            ForEach(PrivacyPermission.allCases) { permission in
                Button {
                    client.openSettings(for: permission)
                } label: {
                    HStack {
                        Label(permissionTitle(permission), managerSymbol: permissionIcon(permission))
                            .foregroundStyle(.primary)
                        Spacer()
                        ManagerSymbol("arrow.up.forward")
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .modifier(ToolFeedback(radius: 8, tint: .managerAccent))
                .accessibilityLabel(permissionTitle(permission))
                .accessibilityHint(L10n.tr("在系统设置中打开", "Open in System Settings", "Открыть в Системных настройках"))
                .help(L10n.tr("在系统设置中打开", "Open in System Settings", "Открыть в Системных настройках"))
            }
        } header: {
            Text(L10n.tr("在系统设置中打开类别", "Open a category in System Settings", "Открыть категорию в Системных настройках"))
                .font(.system(size: 13, weight: .semibold))
        } footer: {
            Text(L10n.tr(
                "更改权限只能在系统设置中完成。",
                "Changing a grant can only be done in System Settings.",
                "Изменить разрешение можно только в Системных настройках."
            ))
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
        }
    }

    private var listingBanner: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(
                snapshot.listing == .needsFullDiskAccess
                    ? L10n.tr("需要完全磁盘访问权限才能列出应用", "Full Disk Access needed to list apps", "Чтобы показать приложения, нужен полный доступ к диску")
                    : L10n.tr("无法读取权限数据库", "Couldn't read the permission database", "Не удалось прочитать базу разрешений"),
                managerSymbol: "lock.trianglebadge.exclamationmark"
            )
            .font(.system(size: 13, weight: .semibold))
            Text(
                snapshot.listing == .needsFullDiskAccess
                    ? L10n.format(
                        "macOS 正在阻止按应用汇总。请为 \(MCConstants.appName) 授予完全磁盘访问权限，然后刷新。下方按钮仍会打开系统设置。",
                        "macOS is blocking the by-app overview. Grant \(MCConstants.appName) Full Disk Access, then refresh. The buttons below still open System Settings.",
                        "macOS блокирует сводку по приложениям. Предоставьте \(MCConstants.appName) полный доступ к диску и обновите. Кнопки ниже по-прежнему открывают Системные настройки."
                    )
                    : L10n.tr(
                        "无法列出哪些应用持有哪些权限。仍可通过下方按钮打开系统设置。",
                        "This app can't list which apps hold which grants. You can still open System Settings with the buttons below.",
                        "Не получается показать, какие приложения какими разрешениями владеют. По-прежнему можно открыть Системные настройки кнопками ниже."
                    )
            )
            .font(.system(size: 12))
            .foregroundStyle(.primary.opacity(0.7))
            if snapshot.listing == .needsFullDiskAccess {
                Button(L10n.tr("在系统设置中打开", "Open in System Settings", "Открыть в Системных настройках")) {
                    client.openFullDiskAccessSettings()
                }
                .buttonStyle(ToolActionStyle(.primary))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 13))
        .padding(.vertical, 8)
        .listRowSeparator(.hidden)
    }

    private func reload() async {
        isLoading = true
        snapshot = await client.load()
        isLoading = false
    }

    private func grantCountLabel(_ count: Int) -> String {
        L10n.format(
            "\(count) 项权限",
            "\(count) grant\(count == 1 ? "" : "s")",
            "\(count) \(L10n.russianPlural(count, one: "разрешение", few: "разрешения", many: "разрешений"))"
        )
    }

    private func permissionTitle(_ permission: PrivacyPermission) -> String {
        switch permission {
        case .camera: L10n.tr("相机", "Camera", "Камера")
        case .microphone: L10n.tr("麦克风", "Microphone", "Микрофон")
        case .fullDiskAccess: L10n.tr("完全磁盘访问权限", "Full Disk Access", "Полный доступ к диску")
        case .screenRecording: L10n.tr("屏幕录制", "Screen Recording", "Запись экрана")
        case .automation: L10n.tr("自动化", "Automation", "Автоматизация")
        }
    }

    private func permissionIcon(_ permission: PrivacyPermission) -> String {
        switch permission {
        case .camera: "web.camera"
        case .microphone: "mic"
        case .fullDiskAccess: "externaldrive"
        case .screenRecording: "rectangle.dashed.badge.record"
        case .automation: "gearshape.2"
        }
    }

    private func displayName(for app: AppPermissionApp) -> String {
        if app.clientIsPath {
            return URL(filePath: app.client).deletingPathExtension().lastPathComponent
        }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.client) {
            return FileManager.default.displayName(atPath: url.path(percentEncoded: false))
        }
        return app.client
    }

    private func icon(for app: AppPermissionApp) -> NSImage {
        if app.clientIsPath {
            return NSWorkspace.shared.icon(forFile: app.client)
        }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.client) {
            return NSWorkspace.shared.icon(forFile: url.path(percentEncoded: false))
        }
        return NSWorkspace.shared.icon(for: .applicationBundle)
    }
}
