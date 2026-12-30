import SwiftUI
import AppKit
import MacCleanKit

/// Optimization → Resource Hogs (issue #51). Lists top CPU/memory apps from
/// `ProcessStatsCollector` and offers a confirmed Force Quit.
struct ResourceHogsView: View {
    @State private var rows: [ResourceHogRow] = []
    @Binding var sortBy: ResourceHogsPolicy.SortKey
    @State private var isLoading = true
    @State private var pendingQuit: ResourceHogRow?
    @State private var showQuitConfirm = false
    @State private var statusMessage: String?
    @State private var showStatus = false

    private let collector = ProcessStatsCollector()
    private let monitor = ProcessMonitor()
    private let listLimit = 40

    // Scale bars to the busiest displayed process, including multi-core CPU values above 100%.
    private func metric(_ row: ResourceHogRow) -> Double {
        sortBy == .cpu ? row.snapshot.cpuPercent : Double(row.snapshot.memoryBytes)
    }

    var body: some View {
        VStack(spacing: 0) {
            FilterToolbar(searchWidth: 208) {
                ToolFilter(title: L10n.tr("排序", "Sort", "Сортировка"), selection: $sortBy, options: [
                    .init(.cpu, L10n.tr("CPU", "CPU", "CPU"), "cpu"),
                    .init(.memory, L10n.tr("内存", "Memory", "Память"), "memorychip")
                ])

                Text(L10n.tr("强制退出前会要求确认", "Force Quit asks for confirmation first", "Перед принудительным завершением будет запрос"))
                    .font(.callout)
                    .foregroundStyle(Color.managerMuted)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            Divider()
            Group {
                if isLoading && rows.isEmpty {
                    CatalogActivity(L10n.tr("正在读取进程…", "Reading processes…", "Чтение процессов…"))
                } else if rows.isEmpty {
                    VStack(spacing: 8) {
                        Spacer()
                        ManagerSymbol("gauge.with.dots.needle.67percent")
                            .font(.system(size: 32))
                            .foregroundStyle(.tertiary)
                        Text(L10n.tr("没有可显示的应用", "No apps to show", "Нет приложений для отображения"))
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                    .frame(maxWidth: .infinity)
                } else {
                    let peak = max(rows.map(metric).max() ?? 0, 1)
                    List {
                        ForEach(rows) { row in
                            ResourceHogRowView(row: row, byCPU: sortBy == .cpu, fraction: metric(row) / peak) {
                                pendingQuit = row
                                showQuitConfirm = true
                            }
                        }
                    }
                    .listStyle(.inset)
                    .scrollContentBackground(.hidden)
                }
            }
            .taskStage(isLoading)
        }
        .task {
            await refresh()
            // CPU% needs a second sample; one beat later fills real numbers.
            do {
                try await Task.sleep(nanoseconds: 1_200_000_000)
                await refresh()
                while !Task.isCancelled {
                    try await Task.sleep(nanoseconds: 2_500_000_000)
                    await refresh()
                }
            } catch { return }
        }
        .onChange(of: sortBy) { _, _ in
            Task { await refresh() }
        }
        .alert(
            L10n.format(
                "强制退出 \(pendingQuit?.snapshot.name ?? "")？",
                "Force Quit \(pendingQuit?.snapshot.name ?? "")?",
                "Принудительно завершить \(pendingQuit?.snapshot.name ?? "")?"
            ),
            isPresented: $showQuitConfirm
        ) {
            Button(L10n.tr("取消", "Cancel", "Отмена"), role: .cancel) {
                pendingQuit = nil
            }
            Button(L10n.tr("强制退出", "Force Quit", "Завершить"), role: .destructive) {
                quitPending()
            }
        } message: {
            Text(L10n.tr(
                "未保存的工作可能会丢失。",
                "Unsaved work may be lost.",
                "Несохранённая работа может быть потеряна."
            ))
        }
        .alert(statusMessage ?? "", isPresented: $showStatus) {
            Button(L10n.tr("好", "OK", "ОК")) { showStatus = false }
        }
    }

    @MainActor
    private func refresh() async {
        let stats = await collector.getProcessStats()
        guard !Task.isCancelled else { return }
        let snapshots = stats.map {
            ResourceHogSnapshot(
                pid: $0.id,
                name: $0.name,
                cpuPercent: $0.cpuPercent,
                memoryBytes: $0.memoryBytes,
                bundleIdentifier: $0.bundleIdentifier
            )
        }
        rows = ResourceHogsPolicy.rows(from: snapshots, sortBy: sortBy, limit: listLimit)
        isLoading = false
    }

    private func quitPending() {
        guard let row = pendingQuit else { return }
        pendingQuit = nil
        guard row.canQuit else {
            statusMessage = L10n.tr(
                "无法退出受保护的进程。",
                "That process is protected and cannot be quit.",
                "Этот процесс защищён и его нельзя завершить."
            )
            showStatus = true
            return
        }
        // Guard against PID reuse: the row was captured from an earlier
        // snapshot. Re-resolve the live process and confirm it is still the
        // same app (and still quittable) before terminating, so a recycled PID
        // can never take down a different app.
        guard let live = NSRunningApplication(processIdentifier: row.snapshot.pid),
              live.bundleIdentifier == row.snapshot.bundleIdentifier,
              ResourceHogsPolicy.canQuit(bundleIdentifier: live.bundleIdentifier) else {
            statusMessage = L10n.tr(
                "该进程已不再运行。",
                "That process is no longer running.",
                "Этот процесс больше не запущен."
            )
            showStatus = true
            return
        }
        monitor.forceQuit(pid: row.snapshot.pid)
        Task { await refresh() }
    }
}

private struct ResourceHogRowView: View {
    let row: ResourceHogRow
    let byCPU: Bool
    let fraction: Double
    let onQuit: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            appIcon
                .frame(width: 34, height: 34)

            VStack(alignment: .leading, spacing: 2) {
                Text(row.snapshot.name)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle).help(row.snapshot.name)
                Text("PID \(row.snapshot.pid)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }.layoutPriority(1)

            Spacer(minLength: 2)

            TaskTrack(progress: fraction)
                .frame(minWidth: 36, idealWidth: 96, maxWidth: 130)
                .help(L10n.tr("相对于列表中占用最高的进程", "Relative to the busiest process in this list", "Относительно максимума в списке"))
                .accessibilityHidden(true)
            let cpu = String(format: "%.1f%%", row.snapshot.cpuPercent)
            let memory = FileSizeFormatter.format(row.snapshot.memoryBytes)
            VStack(alignment: .trailing, spacing: 3) {
                Text(byCPU ? cpu : memory).font(.callout.weight(.semibold))
                Text(byCPU ? memory : cpu).font(.caption).foregroundStyle(.secondary)
            }
            .monospacedDigit()
            .frame(minWidth: 74, alignment: .trailing).fixedSize()

            if row.canQuit {
                let quit = L10n.tr("强制退出…", "Force Quit…", "Завершить…")
                Button(action: onQuit) {
                    ViewThatFits(in: .horizontal) {
                        Text(quit).fixedSize()
                        ManagerSymbol("xmark.octagon")
                    }
                }
                    .buttonStyle(ToolActionStyle(.secondary, compact: true))
                    .help(quit + " · " + row.snapshot.name)
                    .accessibilityLabel(L10n.format("强制退出 \(row.snapshot.name)", "Force Quit \(row.snapshot.name)", "Завершить \(row.snapshot.name)"))
            } else {
                ManagerSymbol("lock.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(Color.managerMuted)
                    .frame(width: 86)
                    .help(L10n.tr("受保护，无法退出", "Protected — cannot quit", "Защищён — завершить нельзя"))
                    .accessibilityLabel(L10n.tr("受保护，无法退出", "Protected — cannot quit", "Защищён — завершить нельзя"))
            }
        }
        .padding(.vertical, 6)
    }

    @ViewBuilder
    private var appIcon: some View {
        if let bid = row.snapshot.bundleIdentifier,
           let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bid) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path(percentEncoded: false)))
                .resizable()
        } else {
            ManagerSymbol("app.dashed")
                .font(.system(size: 20))
                .foregroundStyle(.tertiary)
        }
    }
}
