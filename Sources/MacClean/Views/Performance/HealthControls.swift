import SwiftUI
import MacCleanKit

struct HealthControls: View {
    @State private var shown = false
    private let health = RuntimeHealth.shared

    var body: some View {
        Button { shown.toggle() } label: {
            Label(L10n.tr("运行诊断", "App health"), managerSymbol: "waveform.path.ecg")
                .overlay(alignment: .topTrailing) {
                    if !health.events.isEmpty {
                        Circle().fill(.orange).frame(width: 7, height: 7).offset(x: 7, y: -4)
                    }
                }
        }
        .buttonStyle(ToolActionStyle(.secondary, compact: true))
        .accessibilityIdentifier("health.controls")
        .popover(isPresented: $shown) {
            ScrollView { HealthSettings().padding(16) }
                .frame(width: 392, height: 380)
        }
    }
}

struct HealthSettings: View {
    @Bindable private var health = RuntimeHealth.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Mac Manager", managerSymbol: "waveform.path.ecg").font(.headline)
                Spacer()
                Toggle(L10n.tr("自动恢复", "Automatic recovery"), isOn: $health.autoRecover)
                    .toggleStyle(.switch).controlSize(.small)
                    .accessibilityIdentifier("health.automatic")
            }
            Text(L10n.tr("默认仅记录。开启后，长时间无响应或确认崩溃时尝试重启，可能丢失未保存的内容和临时剪贴板历史。",
                         "By default, only incidents are logged. Recovery attempts to restart after prolonged stalls or confirmed crashes. Unsaved work and temporary clipboard history may be lost."))
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if health.autoRecover {
                HStack {
                    Text(L10n.tr("无响应时限", "Unresponsive for"))
                    Spacer()
                    Picker("", selection: $health.timeout) {
                        ForEach([30, 60, 120], id: \.self) { seconds in
                            Text(Duration.seconds(seconds).formatted(.units(allowed: [.seconds], width: .abbreviated).locale(AppLanguage.displayLocale))).tag(seconds)
                        }
                    }
                    .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 212)
                    .accessibilityLabel(L10n.tr("无响应时限", "Unresponsive for"))
                }
                Text(L10n.tr("录屏、编辑、文件操作或服务托管期间暂停自动恢复。15 分钟内最多自动重启一次。",
                             "Paused during recording, editing, file operations or managed services. One automatic restart per 15 minutes."))
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            Text(L10n.tr("主线程延迟超过 5 秒时记录，持续高占用不会触发重启。",
                         "Main thread stalls over 5 seconds are logged. Sustained load alone never triggers restart."))
                .font(.callout).fixedSize(horizontal: false, vertical: true)
            HStack {
                Text(L10n.tr("最近 20 条，仅保存在本机", "Last 20 events, stored locally only"))
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                if !health.events.isEmpty {
                    Button(L10n.tr("清除记录", "Clear history")) { health.clear() }
                        .buttonStyle(ToolActionStyle(.secondary, compact: true))
                }
            }
            if health.events.isEmpty {
                Label(L10n.tr("暂无异常记录", "No incidents recorded"), managerSymbol: "checkmark.circle.fill")
                    .foregroundStyle(.secondary).padding(.vertical, 4)
            }
            ForEach(health.events) { event in
                HStack(alignment: .top, spacing: 9) {
                    Image(systemName: event.kind == .recovered ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(event.kind == .recovered ? Color.green : Color.orange)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(event.label).fontWeight(.medium)
                        Text(event.detail).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }.padding(.vertical, 3)
            }
        }
    }
}

private extension HealthIncident {
    var label: String {
        switch kind {
        case .stall: L10n.tr("主界面无响应", "UI stalled")
        case .recovered: L10n.tr("已恢复响应", "UI responsive again")
        case .load: L10n.tr("持续高占用", "Sustained load")
        case .blocked: L10n.tr("已暂停自动重启", "Automatic restart paused")
        case .restarting: L10n.tr("正在重新启动", "Restarting")
        case .crash: L10n.tr("上次运行异常退出", "Previous run crashed")
        case .unavailable: L10n.tr("恢复助手不可用", "Recovery helper unavailable")
        }
    }

    var detail: String {
        var fields = [date.displayString(date: .abbreviated, time: .standard)]
        if let page, let item = SidebarItem(deepLinkID: page) { fields.append(item.title) }
        if seconds > 0 {
            fields.append(Duration.seconds(seconds).formatted(.units(allowed: [.seconds], width: .abbreviated).locale(AppLanguage.displayLocale)))
            fields.append("CPU \(cpu)%")
            fields.append("\(memoryMB) MiB")
        }
        return fields.joined(separator: " · ")
    }
}
