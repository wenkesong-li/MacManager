import AppKit
import SwiftUI
import MacCleanKit

struct UnusedAppsView: View {
    @Environment(AppState.self) private var appState
    @State private var horizon: UnusedAppHorizon = .sixMonths
    @State private var records: [UnusedAppRecord] = []
    @State private var isLoading = true
    @State private var loadGeneration = 0

    private var apps: [UnusedAppRecord] { UnusedApps.unused(from: records, horizon: horizon) }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                ToolHeader(item: .unusedApps, subtitle: L10n.tr("按占用空间排序，选择应用可查看关联文件", "Sorted by disk space. Review associated files before uninstalling.", "По размеру. Проверьте файлы перед удалением."))
                Spacer()
                Button {
                    Task { await reload() }
                } label: {
                    Label(L10n.tr("刷新", "Refresh", "Обновить"), systemImage: "arrow.clockwise")
                }
                .buttonStyle(ToolActionStyle(.secondary))
                .disabled(isLoading)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)

            HStack(spacing: 12) {
                Picker(L10n.tr("时间", "Horizon", "Период"), selection: $horizon) {
                    ForEach(UnusedAppHorizon.allCases) { h in
                        Text(h.label).tag(h)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 320)
                Spacer(minLength: 8)
                if !isLoading && !apps.isEmpty {
                    Label(FileSizeFormatter.format(apps.reduce(UInt64(0)) { $0 + $1.totalBytes }),
                          systemImage: "internaldrive")
                        .font(.headline.monospacedDigit())
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 14)

            Group {
                if isLoading {
                    VStack(spacing: 12) {
                        Spacer()
                        ProgressView().controlSize(.large)
                        Text(L10n.tr("正在查找未使用的应用…", "Looking for unused apps…", "Поиск неиспользуемых приложений…"))
                            .font(.system(size: 13))
                            .foregroundStyle(.primary.opacity(0.6))
                        Spacer()
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if UnusedApps.usageDataUnavailable(in: records) {
                    VStack(spacing: 8) {
                        Spacer()
                        Image(systemName: "magnifyingglass.circle")
                            .font(.system(size: 44)).foregroundStyle(.secondary)
                        Text(L10n.tr("Spotlight 没有应用的使用记录", "Spotlight has no usage history for your apps", "В Spotlight нет истории использования приложений"))
                            .font(.system(size: 13, weight: .medium))
                        Text(L10n.tr(
                            "无法判断哪些应用未被使用。请检查 Spotlight 索引是否已开启。",
                            "Mac Manager can't tell which apps are unused. Check that Spotlight indexing is turned on.",
                            "Невозможно определить неиспользуемые приложения. Проверьте, что индексация Spotlight включена."
                        ))
                        .font(.system(size: 12))
                        .foregroundStyle(.primary.opacity(0.5))
                        Spacer()
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if apps.isEmpty {
                    VStack {
                        Spacer()
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 44)).foregroundStyle(.teal)
                        Text(L10n.tr("没有符合条件的应用", "No unused apps in this window", "Нет неиспользуемых приложений за этот период"))
                            .font(.headline).foregroundStyle(.secondary)
                        Spacer()
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List(apps) { app in
                        Button {
                            appState.openUninstaller(forAppPath: app.path)
                        } label: {
                            HStack(spacing: 12) {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: app.path))
                                    .resizable()
                                    .frame(width: 34, height: 34)
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(app.name)
                                            .font(.system(size: 13, weight: .medium)).lineLimit(1).truncationMode(.middle)
                                        if app.runsInBackground {
                                            Text(L10n.tr("后台", "Background", "Фоновое"))
                                                .font(.system(size: 10))
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 1)
                                                .background(.orange.opacity(0.2))
                                                .clipShape(Capsule())
                                        }
                                    }
                                    Text(subtitle(for: app))
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(FileSizeFormatter.format(app.totalBytes))
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(.secondary)
                                Image(systemName: "chevron.forward").foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 9)
                            .padding(.horizontal, 12)
                            .contentShape(Rectangle())
                        }
                        .listRowInsets(EdgeInsets())
                        .buttonStyle(.plain)
                        .help(L10n.tr("在卸载器中查看关联文件", "Review associated files in the uninstaller"))
                    }
                    .listStyle(.inset)
                    .scrollContentBackground(.hidden)
                }
            }
            .toolSurface()
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
        .task { await reload() }
        .respondsToModuleShortcuts(onScan: { Task { await reload() } }, canScan: !isLoading)
    }

    private func subtitle(for app: UnusedAppRecord) -> String {
        let last: String
        if let date = app.lastUsed {
            last = date.formatted(date: .abbreviated, time: .omitted)
        } else {
            last = L10n.tr("未知", "Unknown", "Неизвестно")
        }
        let support = FileSizeFormatter.format(app.supportBytes)
        let lastLabel = L10n.tr("上次打开", "Last opened", "Открывалось")
        let supportLabel = L10n.tr("支持文件", "Support files", "Файлы поддержки")
        return "\(lastLabel) \(last) · \(supportLabel) \(support)"
    }

    private func reload() async {
        loadGeneration &+= 1
        let generation = loadGeneration
        isLoading = true
        let running = Set(NSWorkspace.shared.runningApplications.compactMap {
            $0.bundleURL?.path(percentEncoded: false)
        })
        let listed = await Task.detached {
            await UnusedAppsClient().records(runningAppPaths: running)
        }.value
        // A newer refresh started while this one ran: drop the stale result.
        guard generation == loadGeneration else { return }
        records = listed
        isLoading = false
    }
}
