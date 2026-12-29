import SwiftUI
import MacCleanKit

enum HomeTools {
    static let defaults = [SidebarItem.captures, .clips, .awake, .fileBrowser, .archives, .menuBar]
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

    @MainActor static func toggle(_ item: SidebarItem, in value: inout String) {
        var list = items(value)
        let removing = list.contains(item)
        if removing { list.removeAll { $0 == item } }
        else { list.append(item) }
        let suggestions = HomeToolSuggestions.shared
        suggestions.update(pinned: list, removed: removing ? [item] : [], enabled: suggestions.enabled)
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
        GeometryReader { viewport in
            let compact = viewport.size.width < 765
            let short = viewport.size.height < 540
            let inset: CGFloat = compact ? 15 : 26
            let width = max(1, min(1150, viewport.size.width - 2 * inset))
            ScrollView {
                VStack(alignment: .leading, spacing: short ? 9 : 18) {
                    VStack(spacing: 0) {
                        HomeSystemOverview(
                            reading: reading,
                            diskName: diskName,
                            width: width,
                            short: short,
                            refreshing: refreshing,
                            onRefresh: { refresh &+= 1 },
                            startScan: startScan
                        )
                        if monitoring { HomeTrashNotice(refresh: refresh) }
                    }
                    HomePinnedTools(columnCount: width >= 560 ? 6 : (width >= 390 ? 4 : 3), short: short)
                }
                .frame(maxWidth: 1150)
                .padding(.horizontal, inset).padding(.top, 8).padding(.bottom, 22)
                .frame(maxWidth: .infinity)
            }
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
}
