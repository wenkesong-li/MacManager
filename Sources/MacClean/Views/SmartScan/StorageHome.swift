import SwiftUI
import MacCleanKit

enum HomeTools {
    static let defaults = [SidebarItem.menuBar, .captures, .clips, .awake, .fileBrowser, .archives, .finderActions, .diskHogs, .spaceLens, .projectJunk, .aiBuilds, .cleanHistory]
        .map(\.deepLinkID).joined(separator: ",")

    static func items(_ value: String) -> [SidebarItem] {
        var seen = Set<SidebarItem>()
        return value.split(separator: ",").compactMap { id in
            guard let item = SidebarItem(deepLinkID: String(id)), item != .smartScan,
                  item != .settings, seen.insert(item).inserted else { return nil }
            return item
        }
    }

    static func toggleTitle(_ item: SidebarItem, _ value: String) -> String {
        items(value).contains(item)
            ? L10n.tr("从首页移除", "Unpin from Home", "Убрать с главной")
            : L10n.tr("固定到首页", "Pin to Home", "На главную")
    }

    static func toggle(_ item: SidebarItem, in value: inout String) {
        var list = items(value)
        if list.contains(item) { list.removeAll { $0 == item } }
        else { list.append(item) }
        value = list.map(\.deepLinkID).joined(separator: ",")
    }
}

struct StorageHome: View {
    @Environment(\.moduleIsSelected) private var visible
    @Environment(\.scenePhase) private var phase
    @State private var reading: LiveSystemStats.Reading?
    @State private var diskName = ""
    @State private var refresh = 0
    @State private var refreshing = false
    private var monitoring: Bool { visible && phase != .background }
    let startScan: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable().frame(width: 48, height: 48).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(SidebarItem.smartScan.title)
                            .font(.system(size: 23, weight: .bold, design: .rounded))
                            .accessibilityAddTraits(.isHeader)
                        status
                    }
                    Spacer(minLength: 4)
                    Button { refresh &+= 1 } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .buttonStyle(ToolIconStyle())
                    .accessibilityLabel(L10n.tr("刷新系统状态和废纸篓", "Refresh system stats and Trash"))
                    .help(L10n.tr("刷新系统状态和废纸篓", "Refresh system stats and Trash"))
                    .disabled(refreshing)
                    Button(action: startScan) {
                        Label(L10n.tr("开始扫描", "Start scan", "Сканировать"), systemImage: "sparkle.magnifyingglass")
                    }
                    .buttonStyle(ToolActionStyle(.primary))
                    .help(L10n.tr("扫描后选择要清理的文件", "Review files before cleaning"))
                }
                VStack(spacing: 0) {
                    HomeSystemOverview(reading: reading, diskName: diskName)
                    if monitoring { HomeTrashNotice(refresh: refresh) }
                }
                HomePinnedTools()
            }
            .frame(maxWidth: 780)
            .padding(.horizontal, 24).padding(.vertical, 22)
            .frame(maxWidth: .infinity)
        }
        .task(id: monitoring ? refresh : nil) {
            guard monitoring else { return }
            refreshing = true
            var initial = true
            while !Task.isCancelled {
                let sample = await LiveSystemStats.shared.read(force: initial && refresh > 0)
                guard !Task.isCancelled else { return }
                reading = sample
                refreshing = false
                do { try await Task.sleep(for: .seconds(initial ? 1 : 3)) } catch { return }
                initial = false
            }
        }
        .task(id: monitoring) {
            guard monitoring else { return }
            let name = await Task.detached(priority: .utility) {
                let root = URL(fileURLWithPath: "/")
                let values = try? root.resourceValues(forKeys: [.volumeNameKey, .volumeLocalizedFormatDescriptionKey])
                return [values?.volumeName, values?.volumeLocalizedFormatDescription].compactMap { $0 }.joined(separator: " · ")
            }.value
            if !Task.isCancelled { diskName = name }
        }
    }

    @ViewBuilder private var status: some View {
        HStack(spacing: 6) {
            if let reading, reading.stats != nil {
                let fresh = reading.updated.timeIntervalSinceNow > -10
                Circle().fill(fresh ? Color.green : .orange).frame(width: 7, height: 7)
                Text(fresh ? L10n.tr("实时系统状态", "Live system stats") : L10n.tr("上次更新", "Last updated"))
                Text(reading.updated, format: .dateTime.hour().minute().second()).monospacedDigit()
            } else {
                Text(reading == nil ? L10n.tr("正在读取系统状态…", "Reading system stats…") : L10n.tr("系统状态暂不可用", "System stats unavailable"))
            }
        }.font(.callout).foregroundStyle(.secondary)
    }
}
