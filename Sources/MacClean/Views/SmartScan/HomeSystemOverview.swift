import MacCleanKit
import SwiftUI

struct HomeSystemOverview: View {
    @Environment(AppState.self) private var state
    let reading: LiveSystemStats.Reading?
    let diskName: String
    let width: CGFloat
    let short: Bool
    let refreshing: Bool
    let onRefresh: () -> Void
    let startScan: () -> Void
    @AppStorage(ManagerTheme.key) private var theme: ManagerTheme = .polar
    @AppStorage("removeBackgroundColors") private var plain = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.reduceWorkspaceMotion) private var reduceMotion
    @Environment(\.moduleIsSelected) private var selected
    @Environment(\.scenePhase) private var scene
    @State private var samples: [HomeSample] = []
    private var stats: SystemStatsCollector.SystemStats? { reading?.stats }
    private var compact: Bool { short || width < 710 }
    private var spacing: CGFloat { compact ? 10 : 15 }
    private var sideMetrics: Bool { theme == .polar && width >= 570 }
    private var metricHeight: CGFloat { short ? 84 : (compact ? 94 : (width < 880 ? 103 : 113)) }

    var body: some View {
        Group {
            if sideMetrics {
                HStack(spacing: spacing) {
                    polarDisplay
                    VStack(spacing: spacing) { metrics }
                        .frame(width: max(196, width * 0.32))
                }
            } else {
                VStack(spacing: spacing) {
                    switch theme {
                    case .glacier: dayDisplay.toolSurface()
                    case .polar: polarDisplay
                    case .dawn: dayDisplay
                    }
                    HStack(spacing: spacing) { metrics }
                }
            }
        }
        .id(theme)
        .transition(reduceMotion ? .identity : .opacity.combined(with: .scale(scale: 0.976, anchor: .top)))
        .animation(reduceMotion || !selected || scene != .active ? nil : .smooth(duration: 0.4), value: theme)
        .onChange(of: reading?.updated, initial: true) { _, timestamp in
            guard let timestamp, let stats else { return }
            if let previous = samples.last?.time {
                let gap = timestamp.timeIntervalSince(previous)
                if gap <= 0 || gap > 10 { samples.removeAll(keepingCapacity: true) }
            }
            samples.removeAll { timestamp.timeIntervalSince($0.time) > 60 }
            samples.append(HomeSample(time: timestamp, cpu: stats.cpuUsage, memory: stats.memoryPressure,
                                      network: reading?.network?.bytesInPerSecond))
        }
    }

    private var diskArtwork: some View {
        InteractiveDisk(theme: theme) { state.selectedSidebarItem = .spaceLens }
    }

    private var dayDisplay: some View {
        let wide = width >= 865
        let height = short ? 164.0 : compact ? 183.0 : theme == .dawn ? 251.0 : 230.0
        return HStack(spacing: compact ? 6 : 14) {
            VStack(alignment: .leading, spacing: compact ? 9 : 14) {
                HStack(spacing: 6) {
                    WorkspaceNameButton(font: .system(size: compact ? 22 : (theme == .dawn ? 34 : 31), weight: .bold))
                    refreshButton
                }
                HStack(spacing: 8) {
                    statusIndicator
                    Text(uptime)
                        .foregroundStyle(.secondary)
                        .lineLimit(1).minimumScaleFactor(0.78)
                }.font(.callout)
                HStack(spacing: 10) {
                    scanButton
                    if wide {
                        Button { state.selectedSidebarItem = .spaceLens } label: {
                            HStack(spacing: 4) {
                                ViewThatFits(in: .horizontal) {
                                    Text(L10n.tr("分析空间", "Analyze storage")).fixedSize()
                                    Color.clear.frame(width: 0, height: 0)
                                }
                                ManagerSymbol("arrow.up.right").font(.caption.weight(.semibold))
                            }.font(.callout.weight(.semibold)).foregroundStyle(theme.accent)
                                .frame(minWidth: 26, minHeight: 32).contentShape(Rectangle())
                        }
                        .buttonStyle(HomeLinkStyle(tint: theme.accent, radius: 8))
                        .help(L10n.tr("分析空间", "Analyze storage"))
                        .accessibilityLabel(L10n.tr("分析空间", "Analyze storage"))
                    }
                }
                .padding(.top, compact ? 3 : 10)
            }
            .frame(width: wide ? 252 : compact ? 157 : 176, alignment: .leading)
            diskArtwork
                .frame(maxWidth: .infinity)
                .padding(.vertical, theme == .glacier ? 11 : 0)
            diskSummary
                .frame(width: wide ? 224 : compact ? 150 : 183, alignment: .leading)
        }
        .frame(height: height)
        .padding(.horizontal, compact ? 13 : 27)
    }

    private var polarDisplay: some View {
        let height = sideMetrics ? 3 * metricHeight + 2 * spacing : 290
        let diameter = height - (compact ? 92 : 108)
        return VStack(spacing: 0) {
            HStack(spacing: 7) {
                WorkspaceNameButton(font: .system(size: compact ? 14 : 15, weight: .semibold))
                refreshButton
                Spacer(minLength: 0)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        statusIndicator
                        Text(uptime).font(.callout)
                            .foregroundStyle(Color.managerMuted)
                    }
                    .font(.callout).fixedSize()
                    Color.clear.frame(width: 0, height: 0)
                }.layoutPriority(-1)
                battery.fixedSize()
            }
            .padding(.horizontal, compact ? 14 : 20).padding(.top, compact ? 7 : 10)
            ZStack {
                diskArtwork.frame(width: diameter, height: diameter)
                VStack(spacing: 3) {
                    if let disk {
                        HStack(alignment: .firstTextBaseline, spacing: 1) {
                            Text(disk.usedFraction * 100, format: .number.precision(.fractionLength(1)))
                                .font(.system(size: diameter * 0.124, weight: .semibold))
                                .tracking(-0.7).monospacedDigit()
                            Text("%").font(.system(size: diameter * 0.075, weight: .medium))
                        }.lineLimit(1).minimumScaleFactor(0.78)
                    } else {
                        Text("—").font(.title)
                    }
                    Text(L10n.tr("磁盘已用", "Disk used", "Диск занят"))
                        .font(.callout).foregroundStyle(Color.managerMuted)
                        .lineLimit(2).minimumScaleFactor(0.82).multilineTextAlignment(.center)
                }
                .frame(width: diameter * 0.48)
                .accessibilityElement(children: .combine)
                .allowsHitTesting(false)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack(spacing: 9) {
                diskLink {
                    VStack(alignment: .leading, spacing: 5) {
                        diskNameLabel
                        if let disk {
                            Text(L10n.tr("可用", "Free", "Свободно") + " " + FileSizeFormatter.format(disk.free)
                                 + " / " + FileSizeFormatter.format(disk.total))
                                .font(.callout).monospacedDigit()
                                .foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.73)
                        }
                    }
                }
                Spacer(minLength: 0)
                scanButton
            }.padding(.horizontal, compact ? 14 : 20).padding(.bottom, compact ? 10 : 16)
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .background { if !plain { PolarSky() } }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .toolSurface()
    }

    private var refreshButton: some View {
        Button(action: onRefresh) {
            if refreshing { TaskSpinner(size: 14) }
            else { ManagerSymbol("arrow.clockwise") }
        }
        .buttonStyle(ToolIconStyle(compact: true))
        .accessibilityLabel(L10n.tr("刷新系统状态和废纸篓", "Refresh system stats and Trash"))
        .help(L10n.tr("刷新系统状态和废纸篓", "Refresh system stats and Trash") + " · " + updated)
        .disabled(refreshing)
    }

    private var updated: String {
        guard let reading, reading.stats != nil else {
            return reading == nil ? L10n.tr("读取中", "Reading") : L10n.tr("暂不可用", "Unavailable")
        }
        return reading.updated.displayString(date: .omitted, time: .standard)
    }

    private var statusIndicator: some View {
        let live = stats != nil && (reading?.updated.timeIntervalSinceNow ?? -11) > -10
        return HStack(spacing: 6) {
            Circle().fill(live ? Color.green : Color.orange).frame(width: 7, height: 7)
                .background((live ? Color.green : Color.orange).opacity(0.14), in: Circle().inset(by: -4))
            if !compact { Text(live ? L10n.tr("运行中", "Live") : updated) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(live ? L10n.tr("运行中", "Live") : updated)
        .help(updated)
    }

    private var scanButton: some View {
        let title = L10n.tr("智能扫描", "Smart Scan", "Умная проверка")
        return Button(action: startScan) {
            ViewThatFits(in: .horizontal) {
                Label(title, managerSymbol: "viewfinder").fixedSize()
                Text(title).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(.system(size: compact ? 13 : 14, weight: .semibold))
            .padding(.horizontal, compact ? 0 : 5)
            .frame(minHeight: compact ? 28 : 35)
        }
        .buttonStyle(ToolActionStyle(.primary))
        .help(L10n.tr("扫描后选择要清理的文件", "Review files before cleaning"))
    }

    private var diskNameLabel: some View {
        HStack(spacing: 6) {
            if theme != .polar { ManagerSymbol("internaldrive") }
            Text(diskName.components(separatedBy: " · ").first.flatMap { $0.isEmpty ? nil : $0 }
                 ?? L10n.tr("启动磁盘", "Startup disk"))
                .font(theme == .polar ? .system(size: compact ? 16 : 20, weight: .semibold) : .callout)
                .lineLimit(1).truncationMode(.middle)
            ManagerSymbol("chevron.forward").font(.caption2)
        }.contentShape(Rectangle())
    }

    private func diskLink<Label: View>(@ViewBuilder label: () -> Label) -> some View {
        Button { state.selectedSidebarItem = .spaceLens } label: {
            label().padding(4).contentShape(Rectangle())
        }
        .buttonStyle(HomeLinkStyle(tint: theme.accent, radius: 8))
        .padding(-4)
        .help(SidebarItem.spaceLens.title + " · " + diskName)
        .accessibilityHint(SidebarItem.spaceLens.title)
    }

    private var diskSummary: some View {
        VStack(alignment: .leading, spacing: compact ? 9 : 14) {
            diskLink { diskDetails }
            battery
        }
    }

    private var diskDetails: some View {
        VStack(alignment: .leading, spacing: compact ? 9 : 14) {
            diskNameLabel.foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                if let disk {
                    let parts = FileSizeFormatter.shortFormat(disk.free)
                    Text(parts.value)
                        .font(.system(size: compact ? 24 : 31, weight: .semibold))
                        .monospacedDigit()
                    Text(parts.unit).font(.headline)
                } else { Text("—").font(.title) }
                Text(L10n.tr("可用", "Free", "Свободно")).font(.callout)
            }.lineLimit(1).minimumScaleFactor(0.7).accessibilityElement(children: .combine)
            if let disk {
                CapacityTrack(fraction: disk.usedFraction, plain: plain, theme: theme)
                let used = L10n.tr("已用", "Used", "Занято") + " " + disk.usedFraction.formatted(.percent.precision(.fractionLength(1)))
                let total = L10n.tr("共", "Total") + " " + FileSizeFormatter.format(disk.total)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 5) {
                        Text(used).fixedSize()
                        Spacer(minLength: 2)
                        Text(total).fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(used)
                        Text(total)
                    }.fixedSize(horizontal: false, vertical: true)
                }
                .font(.callout).foregroundStyle(Color.managerMuted)
                .help(FileSizeFormatter.format(disk.used))
            }
        }
    }

    @ViewBuilder private var battery: some View {
        if let stats, let level = stats.batteryLevel {
            let charging = stats.batteryIsCharging
            let icon = charging ? "battery.100.bolt" : "battery.\(Int((level * 4).rounded()) * 25)percent"
            Button { state.selectedSidebarItem = .awake } label: {
                HStack(spacing: 5) {
                    ManagerSymbol(icon).foregroundStyle(level < 0.2 && !charging ? .orange : Color.secondary)
                    Text(level, format: .percent.precision(.fractionLength(0)))
                }.padding(5).contentShape(Rectangle())
            }
            .buttonStyle(HomeLinkStyle(tint: theme.accent, radius: 8)).padding(-5)
            .font(.caption).foregroundStyle(.secondary)
            .accessibilityHint(SidebarItem.awake.title)
            .help([SidebarItem.awake.title, charging ? L10n.tr("充电中", "Charging") : L10n.tr("电池", "Battery"),
                   stats.batteryTemperature.map { String(format: "%.1f °C", $0) }]
                .compactMap { $0 }.joined(separator: " · "))
        }
    }

    private var disk: DiskUsage? {
        guard let stats, stats.diskTotal > 0 else { return nil }
        return DiskUsage(total: stats.diskTotal, free: stats.diskFree)
    }

    private var uptime: String {
        guard let stats else { return "—" }
        let hours = Int(stats.uptime) / 3600
        let minutes = Int(stats.uptime) / 60 % 60
        if hours >= 24 { return L10n.format("已开机 \(hours / 24) 天 \(hours % 24) 小时", "Up \(hours / 24)d \(hours % 24)h") }
        return L10n.format("已开机 \(hours) 小时 \(minutes) 分钟", "Up \(hours)h \(minutes)m")
    }

    private var metrics: some View {
        let dark = scheme == .dark
        let cpuColor: Color = theme == .dawn ? theme.accent : dark ? .cyan : Color(red: 0.02, green: 0.32, blue: 0.72)
        let networkColor: Color = theme == .dawn
            ? (dark ? .orange : Color(red: 0.64, green: 0.27, blue: 0.03))
            : (dark ? .mint : Color(red: 0.0, green: 0.40, blue: 0.4))
        let gpu = stats?.gpuUsage.map { "GPU " + $0.formatted(.percent.precision(.fractionLength(0))) }
        let cores = ProcessInfo.processInfo.activeProcessorCount
        let coreLabel = L10n.format("\(cores) 个逻辑核心", "\(cores) logical cores")
        let memory = stats.map { FileSizeFormatter.format($0.memoryUsed) + " / " + FileSizeFormatter.format($0.memoryTotal) }
        let swap = stats.map { L10n.tr("交换空间", "Swap") + " " + FileSizeFormatter.format($0.swapUsed) }
        let upload = reading?.network.map { L10n.tr("上传", "Upload") + " " + $0.formattedOut }
        return Group {
            HomeMetric(icon: "cpu", name: "CPU", value: percent(stats?.cpuUsage), caption: gpu ?? coreLabel,
                       detail: [coreLabel, gpu, uptime].compactMap { $0 }.joined(separator: " · "),
                       color: cpuColor, points: samples.map { ($0.time, $0.cpu) }, network: false,
                       destination: L10n.tr("按 CPU 占用查看进程", "View processes by CPU usage")) {
                state.requestedResourceSort = .cpu
                state.selectedSidebarItem = .optimization
            }
            HomeMetric(icon: "memorychip", name: L10n.tr("内存", "Memory"), value: percent(stats?.memoryPressure),
                       caption: memory ?? "—", detail: swap ?? "—",
                       color: dark ? Color(red: 0.78, green: 0.62, blue: 1) : Color(red: 0.48, green: 0.19, blue: 0.67),
                       points: samples.map { ($0.time, $0.memory) }, network: false,
                       destination: L10n.tr("按内存占用查看进程", "View processes by memory usage")) {
                state.requestedResourceSort = .memory
                state.selectedSidebarItem = .optimization
            }
            HomeMetric(icon: "network", name: L10n.tr("网络", "Network"), value: reading?.network?.formattedIn ?? "—",
                       caption: upload ?? "—", detail: L10n.tr("下载速率", "Download rate"),
                       color: networkColor, points: samples.compactMap { sample in
                           sample.network.map { (sample.time, $0) }
                       }, network: true, destination: SidebarItem.wifiNetworks.title) {
                state.selectedSidebarItem = .wifiNetworks
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: metricHeight)
        .toolSurface()
    }

    private func percent(_ value: Double?) -> String {
        value?.formatted(.percent.precision(.fractionLength(0))) ?? "—"
    }
}

private struct CapacityTrack: View {
    let fraction: Double
    let plain: Bool
    let theme: ManagerTheme

    var body: some View {
        GeometryReader { proxy in
            Capsule().fill(.primary.opacity(0.09))
                .overlay(alignment: .leading) {
                    let colors: [Color] = plain ? [.primary, .primary] : Array(theme.spectrum.prefix(2))
                    Capsule().fill(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
                        .frame(width: proxy.size.width * fraction)
                }
        }
        .frame(height: 7)
        .accessibilityHidden(true)
    }
}

private struct PolarSky: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        Canvas { context, size in
            let dark = scheme == .dark
            let center = CGPoint(x: size.width / 2, y: size.height * 0.37)
            let gradient = Gradient(colors: [Color.indigo.opacity(dark ? 0.32 : 0.10), .clear])
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .radialGradient(
                gradient, center: center, startRadius: 0, endRadius: size.height * 0.78))
            for i in 0..<164 {
                let x = CGFloat((i * 73) % 173) / 173 * size.width
                let y = CGFloat((i * 121) % 167) / 167 * size.height
                guard hypot(x - center.x, y - center.y) > size.height * 0.23 else { continue }
                let opacity = i.isMultiple(of: 3) ? 0.32 : 0.18
                context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 1.3, height: 1.3)),
                             with: .color((dark ? Color.cyan : .indigo).opacity(opacity)))
            }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

private struct HomeSample {
    let time: Date
    let cpu, memory: Double
    let network: Double?
}

private struct HomeMetric: View {
    let icon: String
    let name: String
    let value: String
    let caption: String
    let detail: String
    let color: Color
    let points: [(Date, Double)]
    let network: Bool
    let destination: String
    let open: () -> Void
    @State private var showing = false
    @State private var hovering = false
    @Environment(\.reduceWorkspaceMotion) private var reduceMotion

    @Environment(\.layoutDirection) private var direction

    var body: some View {
        GeometryReader { bounds in
            let tight = bounds.size.width < 215 || bounds.size.height < 96
            let inset: CGFloat = tight ? 11 : 16
            let wide = bounds.size.width > 255
            let graphWidth = max(0, min(135, (bounds.size.width - 2 * inset) * (network ? 0.36 : 0.45)))
            Button(action: open) {
                VStack(alignment: .leading, spacing: tight ? 3 : 5) {
                    HStack(spacing: 6) {
                        ManagerSymbol(icon)
                            .font(.system(size: tight ? 13 : 15, weight: .semibold))
                            .foregroundStyle(color)
                        Text(name)
                            .font(.system(size: tight ? 12.5 : 14, weight: .semibold))
                            .lineLimit(1).minimumScaleFactor(0.8)
                        ManagerSymbol("chevron.forward")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(hovering ? color : Color.managerMuted)
                            .offset(x: hovering && !reduceMotion ? (direction == .leftToRight ? 3 : -3) : 0)
                    }
                    .padding(.trailing, 25)
                    HStack(alignment: .center, spacing: 7) {
                        Text(verbatim: value)
                            .font(.system(size: tight ? 21 : 26, weight: .semibold, design: .rounded))
                            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.74)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentTransition(reduceMotion ? .identity : .numericText())
                            .animation(reduceMotion ? nil : .smooth(duration: 0.24), value: value)
                        if graphWidth >= 53 && points.count > 1 {
                            graph.frame(width: graphWidth, height: tight ? 25 : wide ? 35 : 31)
                        } else if graphWidth >= 53, !network, let sample = points.last?.1 {
                            // Show the measured level until there are at least
                            // two observations. Never synthesize a trend.
                            Capsule().fill(color.opacity(0.14))
                                .frame(width: graphWidth, height: 5)
                                .overlay(alignment: .leading) {
                                    Capsule().fill(color)
                                        .frame(width: graphWidth * min(1, max(0, sample)))
                                }
                                .accessibilityHidden(true)
                        }
                    }
                    Text(caption).font(.system(size: tight ? 11.5 : 12.5))
                        .lineLimit(1).minimumScaleFactor(0.8).foregroundStyle(Color.managerMuted)
                }
                .padding(.horizontal, inset)
                .frame(width: bounds.size.width, height: bounds.size.height, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(HomeLinkStyle(tint: color, radius: 16))
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: hovering)
            .onHover { hovering = $0 }
            .help([destination, value, caption, detail].joined(separator: " · "))
            .accessibilityHint(destination)
            .accessibilityLabel(name)
            .accessibilityValue(value + " · " + caption)
            .overlay(alignment: .topTrailing) {
                Button { showing.toggle() } label: {
                    ManagerSymbol("chart.xyaxis.line").foregroundStyle(color)
                }
                .buttonStyle(ToolIconStyle(compact: true))
                .accessibilityLabel(name + " · " + L10n.tr("查看趋势", "View trend"))
                .help(L10n.tr("查看趋势", "View trend"))
                .padding(.top, tight ? 3 : 6).padding(.trailing, tight ? 5 : 9)
                .popover(isPresented: $showing) { trend }
            }
        }
    }

    private var trend: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(name, managerSymbol: icon).font(.headline)
            Text(value + " · " + caption).font(.title3.weight(.semibold)).monospacedDigit()
            Text(detail).foregroundStyle(.secondary)
            graph.frame(height: 74)
            if let first = points.first, let last = points.last, points.count > 1,
               let peak = points.map({ $0.1 }).max() {
                let duration = max(1, Int(last.0.timeIntervalSince(first.0).rounded()))
                let top = network ? NetworkRate.format(peak) : peak.formatted(.percent.precision(.fractionLength(1)))
                Text(L10n.format("近 \(duration) 秒峰值 \(top)", "Peak in the last \(duration)s · \(top)"))
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Text(L10n.tr("正在等待更多采样…", "Waiting for more measurements…"))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }.padding(18).frame(width: 310)
    }

    private var graph: some View {
        Canvas { context, size in
            let box = CGRect(origin: .zero, size: size).insetBy(dx: 3, dy: 3)
            guard box.width > 0, let start = points.first?.0, let end = points.last?.0 else { return }
            // Stretch only the observed interval. The first sample is a single point.
            let duration = max(0.001, end.timeIntervalSince(start))
            let limit = network ? max(1, points.map { $0.1 }.max() ?? 0) : 1
            let marks = points.map { time, value in
                CGPoint(x: box.maxX - box.width * end.timeIntervalSince(time) / duration,
                        y: box.maxY - box.height * min(1, max(0, value / limit)))
            }
            guard let first = marks.first, let last = marks.last else { return }
            if marks.count > 1 {
                var path = Path()
                path.addLines(marks)
                var area = path
                area.addLine(to: CGPoint(x: last.x, y: box.maxY))
                area.addLine(to: CGPoint(x: first.x, y: box.maxY))
                area.closeSubpath()
                context.fill(area, with: .linearGradient(Gradient(colors: [color.opacity(0.38), .clear]),
                             startPoint: CGPoint(x: 0, y: box.minY), endPoint: CGPoint(x: 0, y: box.maxY)))
                context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 1.9, lineCap: .round, lineJoin: .round))
            }
            context.fill(Path(ellipseIn: CGRect(x: last.x - 2.3, y: last.y - 2.3, width: 4.6, height: 4.6)), with: .color(color))
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

private struct HomeLinkStyle: ButtonStyle {
    let tint: Color
    let radius: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.modifier(ToolFeedback(radius: radius, pressed: configuration.isPressed, tint: tint))
    }
}
