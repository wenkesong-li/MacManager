import SwiftUI
import MacCleanKit

enum HomeTools {
    static let defaults = [SidebarItem.menuBar, .captures, .clips, .awake, .fileBrowser, .archives, .finderActions, .skills, .spaceLens, .projectJunk, .diskHogs, .cleanHistory]
        .map(\.deepLinkID).joined(separator: ",")

    static func items(_ value: String) -> [SidebarItem] {
        value.split(separator: ",").compactMap { SidebarItem(deepLinkID: String($0)) }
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
    @Environment(AppState.self) private var state
    @Environment(\.moduleIsSelected) private var visible
    @AppStorage("homeTools") private var tools = HomeTools.defaults
    @State private var disk: VolumeInfo?
    @State private var loading = true
    @State private var refresh = 0
    let startScan: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 25) {
                HStack {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 46, height: 46)
                    Text(SidebarItem.smartScan.title).font(.largeTitle.bold())
                    Spacer()
                    Button { refresh += 1 } label: { Image(systemName: "arrow.clockwise") }
                        .buttonStyle(ToolIconStyle())
                        .accessibilityLabel(L10n.tr("刷新磁盘容量", "Refresh disk space", "Обновить данные диска"))
                        .disabled(loading)
                        .help(L10n.tr("刷新磁盘容量", "Refresh disk space", "Обновить данные диска"))
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 36) {
                        dial
                        details.frame(minWidth: 246, maxWidth: .infinity, alignment: .leading)
                    }
                    VStack(spacing: 20) { dial; details }
                }
                .padding(24)
                .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 24))
                .overlay { RoundedRectangle(cornerRadius: 24).stroke(.primary.opacity(0.08)).allowsHitTesting(false) }
                .shadow(color: .black.opacity(0.045), radius: 14, y: 6)
                HStack {
                    Text(L10n.tr("常用工具", "Pinned tools", "Избранное")).font(.title3.bold())
                    Spacer()
                    Menu {
                        ForEach(SidebarItem.allCases.filter { $0 != .smartScan && $0 != .settings }) { item in
                            Toggle(item.title, isOn: Binding(
                                get: { HomeTools.items(tools).contains(item) },
                                set: { if $0 != HomeTools.items(tools).contains(item) { HomeTools.toggle(item, in: &tools) } }
                            ))
                        }
                        Divider()
                        Button(L10n.tr("恢复默认", "Restore defaults", "По умолчанию")) { tools = HomeTools.defaults }
                    } label: {
                        Label(L10n.tr("编辑", "Edit", "Изменить"), systemImage: "slider.horizontal.3")
                    }
                    .menuStyle(.button)
                    .buttonStyle(ToolActionStyle(.secondary, compact: true))
                    .fixedSize()
                }
                if tools.isEmpty {
                    Text(L10n.tr("点编辑添加常用工具", "Choose Edit to pin tools", "Добавьте инструменты через меню"))
                        .foregroundStyle(.secondary)
                }
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 16), GridItem(.flexible())], spacing: 14) {
                    ForEach(HomeTools.items(tools)) { item in
                        Button { state.selectedSidebarItem = item } label: {
                            HStack(spacing: 11) {
                                ToolGlyph(item: item, size: 36)
                                Text(item.title).fontWeight(.medium)
                                Spacer()
                                Image(systemName: "chevron.forward").foregroundStyle(.secondary)
                            }
                            .padding(15)
                            .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 14))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button(HomeTools.toggleTitle(item, tools)) { HomeTools.toggle(item, in: &tools) }
                        }
                    }
                }
            }
            .frame(maxWidth: 740)
            .padding(.horizontal, 36).padding(.vertical, 38)
            .frame(maxWidth: .infinity)
        }
        .task(id: visible ? refresh : nil) {
            guard visible else { return }
            loading = true
            let snapshot = await Task.detached(priority: .utility) {
                let root = URL(fileURLWithPath: "/")
                guard let values = try? root.resourceValues(forKeys: [
                    .volumeNameKey, .volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey,
                    .volumeAvailableCapacityKey, .volumeLocalizedFormatDescriptionKey
                ]), let total = values.volumeTotalCapacity, total > 0,
                   let free = values.volumeAvailableCapacityForImportantUsage ?? values.volumeAvailableCapacity.map(Int64.init),
                   free >= 0 else { return nil as VolumeInfo? }
                return VolumeInfo(name: values.volumeName ?? "/", url: root, totalCapacity: UInt64(total),
                                  availableCapacity: min(UInt64(total), UInt64(free)),
                                  fileSystemType: values.volumeLocalizedFormatDescription)
            }.value
            guard !Task.isCancelled else { return }
            disk = snapshot
            loading = false
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let disk {
                Label(disk.name, systemImage: "internaldrive").font(.title2.bold())
                Text([disk.fileSystemType, FileSizeFormatter.format(disk.totalCapacity)].compactMap { $0 }.joined(separator: " · "))
                    .foregroundStyle(.secondary)
                LabeledContent(L10n.tr("已用", "Used", "Занято"), value: FileSizeFormatter.format(disk.usedCapacity))
                LabeledContent(L10n.tr("可用", "Available", "Доступно"), value: FileSizeFormatter.format(disk.availableCapacity))
            } else if !loading {
                Text(L10n.tr("无法读取磁盘容量", "Disk space unavailable", "Данные диска недоступны"))
            }
            Button(action: startScan) {
                Label(L10n.tr("开始扫描", "Start scan", "Сканировать"), systemImage: "sparkle.magnifyingglass")
                    .frame(maxWidth: .infinity)
            }.buttonStyle(ToolActionStyle(.primary))
            Text(L10n.tr("扫描后选择要清理的文件", "Review files before cleaning", "Выберите файлы после проверки"))
                .font(.callout).foregroundStyle(.secondary)
        }.monospacedDigit()
    }

    private var dial: some View {
        ZStack {
            Canvas { context, size in
                context.translateBy(x: size.width / 2, y: size.height / 2)
                let used = disk?.usagePercentage ?? 0
                for i in 0..<100 {
                    let major = i.isMultiple(of: 10)
                    let tick = CGRect(x: -1.8, y: -104, width: 3.6, height: major ? 26 : 16)
                    let color: Color = Double(i) >= used * 100 ? .primary.opacity(0.12)
                        : (used >= 0.9 ? .orange : Color(hue: 0.48 + Double(i) * 0.0026, saturation: 0.73, brightness: 0.85))
                    context.fill(Path(roundedRect: tick, cornerRadius: 1.8), with: .color(color))
                    context.rotate(by: .degrees(3.6))
                }
            }
            if let disk {
                VStack(spacing: 4) {
                    Text(disk.usagePercentage, format: .percent.precision(.fractionLength(0)))
                        .font(.system(size: 39, weight: .semibold, design: .rounded))
                    Text(L10n.tr("已用", "Used", "Занято")).foregroundStyle(.secondary)
                }.accessibilityElement(children: .combine)
            } else if loading { ProgressView() }
            else { Image(systemName: "internaldrive") }
        }.frame(width: 214, height: 214)
    }
}
