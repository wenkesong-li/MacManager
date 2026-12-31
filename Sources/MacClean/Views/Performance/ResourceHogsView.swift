import SwiftUI
import AppKit
import MacCleanKit

struct ResourceHogsView: View {
    private enum Scope { case apps, processes, sustained }

    @Environment(\.moduleIsSelected) private var selected
    @State private var windowVisible = false
    @State private var paused = false
    @State private var scope: Scope = .apps
    @State private var query = ""
    @State private var sample: MonitorReadings?
    private var snapshot: [MonitorReadings.Row]? { sample?.processes }
    @State private var pendingQuit: ProcessStatsCollector.ProcessStats?
    @State private var force = false
    @State private var message: String?
    @Binding var sortBy: MonitorMetric

    private var sampling: Bool { selected && windowVisible && !paused && pendingQuit == nil }

    private var rows: [ProcessStatsCollector.ProcessStats] {
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if sortBy == .power && scope == .apps {
            return (sample?.powerRanking ?? []).filter { matches($0, search: search) }
        }
        return (snapshot ?? []).filter { row in
            if sortBy == .power && row.powerWatts == nil { return false }
            if scope == .apps && !row.isApp { return false }
            if scope == .sustained && !row.sustainedLoad { return false }
            return matches(row, search: search)
        }.sorted { left, right in
            let lhs = metric(left), rhs = metric(right)
            if lhs != rhs { return lhs > rhs }
            if left.name != right.name { return left.name < right.name }
            return left.id < right.id
        }
    }

    private func matches(_ row: MonitorReadings.Row, search: String) -> Bool {
        search.isEmpty || row.name.localizedCaseInsensitiveContains(search)
            || String(row.id).contains(search) || row.bundleIdentifier?.localizedCaseInsensitiveContains(search) == true
    }

    private func metric(_ row: MonitorReadings.Row) -> Double {
        switch sortBy {
        case .cpu: row.cpuPercent ?? 0
        case .memory: Double(row.memoryBytes)
        case .power: (scope == .apps ? row.appPowerWatts : row.powerWatts) ?? 0
        }
    }

    private var sustainedCount: Int? {
        snapshot?.filter { $0.sustainedLoad && (sortBy != .power || $0.powerWatts != nil) }.count
    }

    private var powerUnavailable: Bool {
        guard sortBy == .power, let sample else { return false }
        return !sample.processes.contains { (scope == .apps ? $0.appPowerWatts : $0.powerWatts) != nil }
    }

    var body: some View {
        let filtered = rows
        VStack(spacing: 0) {
            SensorStrip(stats: sample?.stats)
                .padding(.horizontal, 16).padding(.vertical, 9)
                .background(Color.managerAccent.opacity(0.055))
            FilterToolbar(searchWidth: 180) {
                ToolFilter(title: L10n.tr("分区", "Section"), selection: $scope, options: [
                    .init(.apps, L10n.tr("应用", "Apps"), "app"),
                    .init(.processes, L10n.tr("全部", "All"), "list.bullet"),
                    .init(.sustained, L10n.tr("持续高占用", "Sustained load"), "exclamationmark.triangle",
                          count: sustainedCount)
                ])
                ToolSearchField(L10n.tr("搜索名称或 PID", "Search name or PID"), text: $query)
            }
            .padding(.horizontal, 14).padding(.top, 10)
            HStack(spacing: 8) {
                ToolFilter(title: L10n.tr("排序", "Sort"), selection: $sortBy, options: [
                    .init(.cpu, "CPU", "cpu"),
                    .init(.memory, L10n.tr("内存", "Memory"), "memorychip"),
                    .init(.power, L10n.tr("功耗", "Power"), "bolt")
                ])
                Spacer(minLength: 0)
                Text(filtered.count.formatted()).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                Button { paused.toggle() } label: {
                    ManagerSymbol(paused ? "play.fill" : "pause.fill")
                }
                .buttonStyle(ToolIconStyle(compact: true))
                .disabled(snapshot == nil)
                .help(paused ? L10n.tr("继续", "Resume") : L10n.tr("暂停", "Pause"))
                .accessibilityLabel(paused ? L10n.tr("继续", "Resume") : L10n.tr("暂停", "Pause"))
            }
            .padding(.horizontal, 14).padding(.vertical, 6)
            if sortBy == .power {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    ManagerSymbol("info.circle")
                    Text(MonitorReadings.powerHint).fixedSize(horizontal: false, vertical: true)
                }
                .font(.caption).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16).padding(.bottom, 8)
            }
            if scope == .sustained {
                Text(Self.threshold).font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16).padding(.bottom, 8)
            }
            Divider()
            if let message {
                HStack {
                    Text(message).lineLimit(2)
                    Spacer()
                    Button { self.message = nil } label: { ManagerSymbol("xmark") }
                        .buttonStyle(ToolIconStyle(compact: true)).accessibilityLabel(L10n.tr("关闭", "Close"))
                }.font(.callout).padding(.horizontal, 14).background(Color.managerAccent.opacity(0.08))
            }
            if snapshot == nil {
                CatalogActivity(L10n.tr("正在读取进程…", "Reading processes…"))
            } else if filtered.isEmpty {
                Text(emptyMessage)
                    .foregroundStyle(Color.managerMuted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                let peak = filtered.first.map(metric) ?? 0
                // Keep the viewport anchored to a rank. Anchoring to a PID
                // instead scrolls the list every time a busy process drops.
                List(Array(filtered.enumerated()), id: \.offset) { _, row in
                    ResourceHogRowView(row: row, metric: sortBy, grouped: scope == .apps,
                                       fraction: peak > 0 ? metric(row) / peak : 0) { forced in
                        force = forced
                        pendingQuit = row
                    }
                    .id(row.id)
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
            }
        }
        .background(PerformanceVisibility(visible: $windowVisible))
        .task(id: sampling) {
            guard sampling else { return }
            for await reading in MonitorFeed.shared.updates() {
                guard !Task.isCancelled else { return }
                sample = reading
            }
        }
        .alert(quitTitle, isPresented: Binding(get: { pendingQuit != nil }, set: {
            if !$0 { pendingQuit = nil }
        }), presenting: pendingQuit) { row in
            Button(L10n.tr("取消", "Cancel"), role: .cancel) {}
            Button(quitTitle, role: .destructive) {
                let result = ProcessStatsCollector.requestQuit(row, force: force)
                message = row.name + " · " + result
            }
        } message: { row in
            Text(verbatim: row.name + " · PID \(row.id)\n" + L10n.tr("未保存的工作可能会丢失。", "Unsaved work may be lost."))
        }
    }

    private var emptyMessage: String {
        if powerUnavailable {
            if !paused && sample?.sampling == true { return L10n.tr("正在采样…", "Sampling…") }
            return L10n.tr("暂无功耗数据", "No power data available")
        }
        return L10n.tr("没有匹配的项目", "No matching items")
    }

    private var quitTitle: String { force ? L10n.tr("强制退出", "Force Quit") : L10n.tr("退出", "Quit") }

    static var threshold: String {
        L10n.tr("连续 10 秒 CPU ≥ 80%（单核）或内存 ≥ 2 GB", "CPU ≥ 80% of a core or memory ≥ 2 GB for 10 seconds")
    }
}

private struct ResourceHogRowView: View {
    let row: ProcessStatsCollector.ProcessStats
    let metric: MonitorMetric
    let grouped: Bool
    let fraction: Double
    let onQuit: (Bool) -> Void
    @State private var icon: NSImage?

    var body: some View {
        HStack(spacing: 10) {
            Group {
                if let icon { Image(nsImage: icon).resizable() }
                else { ManagerSymbol("gearshape").font(.title2).foregroundStyle(.tertiary) }
            }
            .frame(width: 30, height: 30)
            .task(id: row.appURL) {
                icon = row.isApp ? NSRunningApplication(processIdentifier: row.id)?.icon : nil
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(row.name).font(.system(size: 13, weight: .medium))
                    .lineLimit(1).truncationMode(.middle).help(row.name)
                HStack(spacing: 4) {
                    Text(verbatim: "PID \(row.id)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    if metric == .power && grouped && row.appPowerProcessCount > 1 {
                        Text("·")
                        Text(L10n.tr("进程", "Processes") + " " + row.appPowerProcessCount.formatted())
                            .lineLimit(1)
                    }
                    if row.sustainedLoad {
                        ManagerSymbol("exclamationmark.triangle.fill").foregroundStyle(.orange)
                            .help(ResourceHogsView.threshold)
                            .accessibilityLabel(L10n.tr("持续高占用", "Sustained load"))
                    }
                }
            }.layoutPriority(1)
            Spacer(minLength: 0)
            TaskTrack(progress: fraction).frame(minWidth: 18, idealWidth: 96, maxWidth: 130)
                .help(L10n.tr("相对于列表中占用最高的进程", "Relative to the busiest process in this list"))
                .accessibilityHidden(true)
            let cpu = row.cpuPercent.map { String(format: "%.1f%%", $0) } ?? "—"
            let memory = FileSizeFormatter.format(row.memoryBytes)
            VStack(alignment: .trailing, spacing: 3) {
                if metric == .power {
                    Text(MonitorReadings.watts(grouped ? row.appPowerWatts : row.powerWatts))
                        .font(.callout.weight(.semibold)).foregroundStyle(Color.managerAccent)
                    if !grouped { Text("CPU " + cpu).font(.caption).foregroundStyle(.secondary) }
                } else {
                    Text(metric == .cpu ? cpu : memory).font(.callout.weight(.semibold))
                    Text(metric == .cpu ? memory : cpu).font(.caption).foregroundStyle(.secondary)
                }
            }
            .monospacedDigit()
            .frame(minWidth: 74, alignment: .trailing).fixedSize()
            HStack(spacing: 4) {
                if row.canQuit {
                    Button { onQuit(false) } label: { ManagerSymbol("power") }
                        .buttonStyle(ToolIconStyle())
                        .help(L10n.tr("退出", "Quit") + " · " + row.name)
                        .accessibilityLabel(L10n.tr("退出", "Quit") + " · " + row.name)
                    Button(role: .destructive) { onQuit(true) } label: { ManagerSymbol("xmark.octagon") }
                        .buttonStyle(ToolIconStyle(destructive: true))
                        .help(L10n.tr("强制退出…", "Force Quit…") + " · " + row.name)
                        .accessibilityLabel(L10n.tr("强制退出", "Force Quit") + " · " + row.name)
                } else {
                    ManagerSymbol("lock.fill").font(.caption).foregroundStyle(Color.managerMuted)
                        .help(L10n.tr("受保护，无法退出", "Protected — cannot quit"))
                        .accessibilityLabel(L10n.tr("受保护，无法退出", "Protected — cannot quit"))
                }
            }.frame(width: 68)
        }.padding(.vertical, 5)
    }
}
