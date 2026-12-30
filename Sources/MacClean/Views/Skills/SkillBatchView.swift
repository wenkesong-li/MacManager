import SwiftUI
import MacCleanKit

struct SkillBatchView: View {
    @Environment(\.dismiss) private var dismiss
    private enum Phase { case checking, ready, applying, finished, cancelled, scanFailed }
    @State private var results: [SkillCheck] = []
    @State private var selected = Set<String>()
    @State private var phase = Phase.checking
    @State private var filter: SkillCheck.Status?
    @State private var focus: SkillReview?
    @State private var progress = 0
    @State private var total = 0
    @State private var active = ""
    @State private var confirm = false
    @State private var work: Task<Void, Never>?
    @State private var stopping = false

    private var running: Bool { phase == .checking || phase == .applying }
    private var candidates: [SkillCheck] { results.filter { $0.status == .different } }
    private var visible: [SkillCheck] {
        results.filter { filter == nil || $0.status == filter }
            .sorted { $0.status.rawValue < $1.status.rawValue }
    }

    private var title: String {
        if stopping && running { return L10n.tr("正在停止…", "Stopping…") }
        return switch phase {
        case .checking: L10n.tr("检查全部 Skill", "Checking all skills")
        case .applying: L10n.tr("正在备份并更新", "Backing up and updating")
        case .finished: L10n.tr("批量处理结果", "Batch results")
        case .cancelled: L10n.tr("已停止，保留已完成的操作", "Stopped. Completed actions were kept.")
        case .scanFailed: L10n.tr("未能读取本机 Skill", "Could not load installed skills")
        case .ready: L10n.tr("检查结果", "Check results")
        }
    }

    @ViewBuilder private var marker: some View {
        if running {
            ToolGlyph(item: .skills, size: 40)
        } else if phase == .cancelled {
            TaskResultMark(systemName: "pause.fill", tint: .managerMuted, size: 40)
        } else if phase == .scanFailed || results.contains(where: { $0.status == .failed }) {
            TaskResultMark(systemName: "exclamationmark.triangle", tint: .toolWarning, size: 40)
        } else {
            TaskResultMark(systemName: "checkmark", tint: .managerAccent, size: 40)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                marker
                VStack(alignment: .leading, spacing: 4) {
                    let note = running || phase == .scanFailed ? active
                        : L10n.tr("文件不同也可能是本地修改，请先核对来源和差异。", "Differences may be local edits. Review the source and changes.")
                    Text(title).font(.title2.bold())
                    Text(note).lineLimit(2).foregroundStyle(Color.managerMuted).help(note)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    if total > 0 {
                        Text("\(progress) / \(total)").font(.headline.monospacedDigit())
                            .foregroundStyle(Color.managerAccent)
                    }
                    if !running && !results.isEmpty {
                        let missing = results.filter { $0.status == .missing }.count
                        let managed = results.filter { $0.status == .managed }.count
                        Text(L10n.format("未配置来源 \(missing) · 只读 \(managed)", "No source \(missing) · Read only \(managed)"))
                            .font(.callout)
                    }
                }
                .foregroundStyle(Color.managerMuted).fixedSize()
            }
            .taskStage(phase)
            if running {
                TaskTrack(progress: total > 0 ? Double(progress) / Double(total) : nil)
                    .accessibilityLabel(title)
            }
            ToolHeadingLayout(spacing: 8, minimumTitleWidth: 155) {
                Picker(L10n.tr("更新状态", "Update status"), selection: $filter) {
                    Text(L10n.tr("全部", "All") + " \(results.count)").tag(nil as SkillCheck.Status?)
                    ForEach(SkillCheck.Status.allCases, id: \.self) { status in
                        let count = results.filter { $0.status == status }.count
                        if count > 0 || filter == status {
                            Text(status.label + " \(count)").tag(Optional(status))
                        }
                    }
                }.pickerStyle(.menu).labelsHidden().frame(minWidth: 162, maxWidth: 270)
                if !running && !candidates.isEmpty {
                    Button(L10n.tr("全选差异项", "Select all changes")) {
                        filter = .different
                        selected = Set(candidates.map(\.id))
                    }.buttonStyle(ToolActionStyle(.secondary, compact: true))
                    Button(L10n.tr("清空选择", "Clear selection")) { selected.removeAll() }
                        .buttonStyle(ToolActionStyle(.secondary, compact: true)).disabled(selected.isEmpty)
                }
            }
            List(visible) { item in row(item) }
                .overlay {
                    if visible.isEmpty {
                        if running {
                            TaskSpinner().accessibilityLabel(title)
                        } else if phase == .scanFailed {
                            Text(active).textSelection(.enabled).foregroundStyle(Color.toolWarning).padding()
                        } else if phase == .cancelled && results.isEmpty {
                            Text(L10n.tr("已取消", "Cancelled", "Отменено")).foregroundStyle(Color.managerMuted)
                        } else {
                            Text(L10n.tr("没有匹配的记录", "No matching records")).foregroundStyle(Color.managerMuted)
                        }
                    }
                }
                .scrollContentBackground(.hidden).listStyle(.inset).toolSurface()
            footer
        }
        .padding(22).frame(width: 720, height: 510)
        .background(GradientBackgroundView(theme: .applications))
        .interactiveDismissDisabled(running)
        .onAppear { if work == nil && phase == .checking { start() } }
        .onDisappear { work?.cancel() }
        .sheet(item: $focus) { review in SkillReviewSheet(review: review) }
        .alert(L10n.format("备份并更新 \(selected.count) 个 Skill？", "Back up and update \(selected.count) skills?"),
               isPresented: $confirm) {
            Button(L10n.tr("取消", "Cancel"), role: .cancel) {}
            Button(L10n.tr("信任来源并更新", "Trust sources and update"), role: .destructive) { apply() }
        } message: {
            let names = candidates.filter { selected.contains($0.id) }.map { $0.skill.name }
            Text(names.prefix(6).joined(separator: "、") + (names.count > 6 ? "…" : "") + "\n\n" +
                L10n.tr("所选目录会被整体替换，包含脚本、权限和本地改动。请确认信任对应的仓库。每项独立备份，失败项不会阻止其他更新。",
                        "Whole folders will be replaced, including scripts, permissions and local edits. Confirm you trust the repositories. Each item is backed up independently."))
        }
    }

    @ViewBuilder private func row(_ result: SkillCheck) -> some View {
        HStack(spacing: 10) {
            if let review = result.review {
                Toggle(isOn: Binding(get: { selected.contains(result.id) }, set: { checked in
                    if checked { selected.insert(result.id) } else { selected.remove(result.id) }
                })) { caption(result) }
                .toggleStyle(ToolRowToggleStyle()).disabled(running)
                Button(L10n.tr("核对差异", "Review")) { focus = review }
                    .buttonStyle(ToolActionStyle(.secondary, compact: true)).disabled(running)
            } else {
                caption(result).padding(.leading, 5)
                if let backup = result.backup {
                    Button(L10n.tr("查看备份", "Backup")) {
                        NSWorkspace.shared.activateFileViewerSelecting([backup])
                    }.buttonStyle(ToolActionStyle(.secondary, compact: true))
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func caption(_ result: SkillCheck) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(result.skill.name).fontWeight(.semibold).lineLimit(1).truncationMode(.middle)
                Text(result.skill.provider).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                Text(result.status.label).font(.caption.weight(.medium))
                    .foregroundStyle(tint(result.status)).fixedSize()
            }
            Text(verbatim: result.detail).font(.callout).foregroundStyle(.secondary)
                .lineLimit(2).help(result.detail)
        }
        .padding(.vertical, 5).help(result.id)
    }

    private func tint(_ status: SkillCheck.Status) -> Color {
        switch status {
        case .failed: .red
        case .different: .orange
        case .updated, .matching: .green
        default: .secondary
        }
    }

    private var footer: some View {
        ToolHeadingLayout(spacing: 8, minimumTitleWidth: 205) {
            if running {
                Text(phase == .checking
                     ? L10n.tr("只比较已配置或建议的公开来源，不写入本机 Skill。", "Checking public sources without modifying installed skills.")
                     : L10n.tr("停止后，当前项会先完成。", "Stopping finishes the current item."))
                    .font(.callout).foregroundStyle(.secondary)
                Button(stopping ? L10n.tr("正在停止", "Stopping") : L10n.tr("停止", "Stop")) {
                    stopping = true
                    work?.cancel()
                }.buttonStyle(ToolActionStyle(.secondary)).disabled(stopping)
            } else {
                let failures = results.filter { $0.status == .failed }.count
                let done = results.filter { $0.status == .updated }.count
                Text(L10n.format("有差异 \(candidates.count) · 失败 \(failures) · 已更新 \(done)",
                             "\(candidates.count) different · \(failures) failed · \(done) updated"))
                    .font(.callout).monospacedDigit().foregroundStyle(.secondary)
                Button(L10n.tr("重新检查", "Recheck")) { start() }.buttonStyle(ToolActionStyle(.secondary))
                Button(L10n.tr("关闭", "Close")) { dismiss() }
                    .buttonStyle(ToolActionStyle(.secondary)).keyboardShortcut(.cancelAction)
                if !candidates.isEmpty {
                    Button(L10n.format("批量更新 (\(selected.count))", "Update selected (\(selected.count))")) { confirm = true }
                        .buttonStyle(ToolActionStyle(.primary)).disabled(selected.isEmpty)
                }
            }
        }
    }

    private func start() {
        results = []
        selected.removeAll()
        filter = nil
        stopping = false
        phase = .checking
        total = 0
        progress = 0
        active = L10n.tr("读取安装目录…", "Reading installed skills…")
        work = Task {
            do {
                let list = try await SkillLibrary.load()
                try Task.checkCancellation()
                total = list.count
                await SkillCheck.checkAll(list) { completed, names in
                    results = completed
                    progress = completed.count
                    if !names.isEmpty {
                        let tasks = names.joined(separator: " · ")
                        active = L10n.format("正在检查 \(names.count) 项 · \(tasks)", "Checking \(names.count) · \(tasks)")
                    }
                }
                phase = Task.isCancelled ? .cancelled : .ready
            } catch {
                active = error.localizedDescription
                phase = Task.isCancelled || error is CancellationError ? .cancelled : .scanFailed
            }
            filter = nil
            work = nil
        }
    }

    private func apply() {
        let pending = candidates.filter { selected.contains($0.id) }
        guard !running, !pending.isEmpty else { return }
        filter = nil
        phase = .applying
        stopping = false
        active = pending[0].skill.name
        progress = 0
        total = pending.count
        work = Task {
            for result in pending {
                if Task.isCancelled { break }
                active = result.skill.name
                let outcome = await result.apply()
                if let i = results.firstIndex(where: { $0.id == outcome.id }) { results[i] = outcome }
                selected.remove(result.id)
                progress += 1
            }
            phase = Task.isCancelled ? .cancelled : .finished
            work = nil
        }
    }
}
