import SwiftUI
import MacCleanKit

struct MaintenanceView: View {
    @State private var taskStates: [MaintenanceTask: TaskState] = [:]
    @State private var executor = MaintenanceExecutor()
    @State private var batchProgress: Int?
    /// When non-nil, the confirmation alert is presented for this task.
    @State private var taskAwaitingConfirmation: MaintenanceTask?

    enum TaskState: Equatable {
        case idle
        case running
        case completed(String)
        case failed(String)
    }

    var body: some View {
        VStack(spacing: 0) {
            ToolHeadingLayout {
                ToolHeader(item: .maintenance, subtitle: L10n.tr("运行系统维护任务，让 Mac 保持健康", "Run system maintenance tasks to keep your Mac healthy", "Выполняйте задачи обслуживания, чтобы поддерживать Mac в хорошем состоянии"))
                // Was "Run All" — but blanket-running every task in this
                // module hides hours-long Spotlight/Launch-Services
                // disruption behind a single click. Only fire-and-forget
                // safe tasks now; advanced ones require per-task consent.
                Button(L10n.tr("运行安全任务", "Run Safe Tasks", "Запустить безопасные задачи")) { runSafeTasks() }
                    .buttonStyle(ToolActionStyle(.primary))
                    .disabled(!canRunBatch)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)

            DirectionalScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    taskGroup(.safe, title: L10n.tr("安全任务", "Safe tasks", "Безопасные задачи"))
                    taskGroup(.advanced, title: L10n.tr("需单独确认", "Individual confirmation required", "Отдельное подтверждение"))
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 24)
            }
        }
        .alert(
            L10n.format("运行 \(taskAwaitingConfirmation?.title ?? "")？", "Run \(taskAwaitingConfirmation?.title ?? "")?", "Запустить \(taskAwaitingConfirmation?.title ?? "")?"),
            isPresented: Binding(
                get: { taskAwaitingConfirmation != nil },
                set: { if !$0 { taskAwaitingConfirmation = nil } }
            ),
            presenting: taskAwaitingConfirmation
        ) { task in
            Button(L10n.tr("取消", "Cancel", "Отмена"), role: .cancel) {
                taskAwaitingConfirmation = nil
            }
            Button(L10n.tr("仍要运行", "Run Anyway", "Всё равно запустить"), role: .destructive) {
                let captured = task
                taskAwaitingConfirmation = nil
                runTask(captured)
            }
        } message: { task in
            Text(task.sideEffects)
        }
    }

    private func taskGroup(_ severity: MaintenanceTask.Severity, title: String) -> some View {
        let tasks = MaintenanceTask.allCases.filter { $0.severity == severity }
        return VStack(alignment: .leading, spacing: 9) {
            HStack {
                Label(title, managerSymbol: severity == .safe ? "checkmark.shield" : "exclamationmark.triangle")
                    .font(.headline)
                    .foregroundStyle(severity == .safe ? Color.managerAccent : Color.orange)
                Spacer()
                if severity != .safe || batchProgress == nil {
                    groupSummary(tasks)
                }
            }
            VStack(spacing: 0) {
                if severity == .safe, let completed = batchProgress, !tasks.isEmpty {
                    let current = tasks.first(where: isRunning)?.title
                    let count = L10n.tr("已处理", "Processed") + " \(completed) / \(tasks.count)"
                    TaskActivity(current ?? L10n.tr("运行中", "Running", "Выполнение"), detail: count,
                                 progress: Double(completed) / Double(tasks.count))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                    Divider()
                }
                ForEach(tasks) { task in
                    if task != tasks.first { Divider().padding(.leading, 64) }
                    taskRow(task)
                }
            }
            .padding(.vertical, 4)
            .toolSurface()
        }
    }

    @ViewBuilder
    private func groupSummary(_ tasks: [MaintenanceTask]) -> some View {
        let results = tasks.compactMap { taskStates[$0] }
        let completed = results.filter { if case .completed = $0 { return true }; return false }.count
        // Unsuccessful executions include cancelled authorization prompts.
        // Show the executor's explanation on the row without guessing why.
        let other = results.filter { if case .failed = $0 { return true }; return false }.count
        if completed + other > 0 {
            let success = L10n.tr("已完成", "Completed", "Готово") + " \(completed)"
            let processed = L10n.tr("已处理", "Processed") + " \(completed + other)"
            Text(other > 0 ? success + " · " + processed : success)
                .font(.callout.monospacedDigit())
                .foregroundStyle(other > 0 ? Color.toolWarning : Color.managerMuted)
                .multilineTextAlignment(.trailing)
        }
    }

    private func taskRow(_ task: MaintenanceTask) -> some View {
        HStack(spacing: 12) {
            ManagerSymbol(task.icon)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(task.severity == .safe ? Color.managerAccent : Color.orange)
                .frame(width: 36, height: 36)
                .background((task.severity == .safe ? Color.managerAccent : Color.orange).opacity(0.12),
                            in: RoundedRectangle(cornerRadius: 10))

            VStack(alignment: .leading, spacing: 2) {
                Text(task.title).font(.headline)
                if case .failed(let message) = taskStates[task] {
                    Text(message)
                        .font(.callout)
                        .foregroundStyle(Color.toolWarning)
                        .lineLimit(2).help(message).textSelection(.enabled)
                } else {
                    Text(task.description)
                        .font(.callout)
                        .foregroundStyle(Color.managerMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Spacer()

            statusView(for: task)
                .frame(width: 26, height: 26)
                .taskStage(taskStates[task])

            Button {
                didTapRun(task)
            } label: {
                ManagerSymbol(task.severity == .advanced
                      ? "exclamationmark.triangle.fill"
                      : "play.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(task.severity == .advanced ? Color.orange : Color.managerAccent)
            }
            .buttonStyle(ToolIconStyle())
            .disabled(batchProgress != nil || isRunning(task))
            .accessibilityLabel(L10n.format("运行 \(task.title)", "Run \(task.title)", "Запустить \(task.title)"))
            .help(task.severity == .advanced
                  ? L10n.tr("可能带来持续数小时的影响——将打开确认窗口", "Has multi-hour side effects — opens a confirmation", "Может влиять на систему несколько часов — откроется окно подтверждения")
                  : L10n.tr("运行此任务", "Run this task", "Запустить эту задачу"))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(isRunning(task) ? Color.managerAccent.opacity(0.08) : .clear)

    }

    @ViewBuilder
    private func statusView(for task: MaintenanceTask) -> some View {
        switch taskStates[task] {
        case .running:
            TaskSpinner(size: 18)
                .accessibilityLabel(L10n.tr("运行中", "Running", "Выполнение"))
        case .completed(let output):
            TaskResultMark(systemName: "checkmark", tint: .green, size: 24)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(L10n.tr("已完成", "Completed", "Готово"))
                .help(output.isEmpty ? L10n.tr("已完成", "Completed", "Готово") : output)
        case .failed(let message):
            TaskResultMark(systemName: "exclamationmark.triangle.fill", tint: .toolWarning, size: 24)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(message)
                .help(message)
        case .idle, .none:
            Color.clear.accessibilityHidden(true)
        }
    }

    private func isRunning(_ task: MaintenanceTask) -> Bool {
        if case .running = taskStates[task] { return true }
        return false
    }

    private var canRunBatch: Bool {
        batchProgress == nil && taskAwaitingConfirmation == nil && !MaintenanceTask.allCases.contains(where: isRunning)
    }

    /// Routes through the severity check: safe tasks run immediately,
    /// advanced tasks pop the confirmation alert first.
    private func didTapRun(_ task: MaintenanceTask) {
        guard batchProgress == nil, !isRunning(task) else { return }
        switch task.severity {
        case .safe:
            runTask(task)
        case .advanced:
            taskAwaitingConfirmation = task
        }
    }

    private func executeAndStore(_ task: MaintenanceTask) async {
        let result = await executor.execute(task)
        if result.success {
            taskStates[task] = .completed(result.output)
        } else {
            taskStates[task] = .failed(result.error ?? L10n.tr("未知错误", "Unknown error", "Неизвестная ошибка"))
        }
    }

    private func runTask(_ task: MaintenanceTask) {
        guard batchProgress == nil, !isRunning(task) else { return }
        taskStates[task] = .running
        Task { await executeAndStore(task) }
    }

    /// Bulk button runs ONLY safe tasks, and runs them SEQUENTIALLY. Several
    /// safe tasks need admin (purge, periodic). Sequential order keeps the
    /// UI status per-task; the in-process AppleScript runner then reuses the
    /// cached admin password so the user types it once (issues #82 / #143).
    private func runSafeTasks() {
        guard canRunBatch else { return }
        let safeTasks = MaintenanceTask.allCases.filter { $0.severity == .safe }
        // Reserve the full queue before yielding so a second click can't
        // start another copy of a pending task.
        for task in safeTasks { taskStates[task] = .idle }
        batchProgress = 0
        Task {
            defer { batchProgress = nil }
            for (index, task) in safeTasks.enumerated() {
                taskStates[task] = .running
                await executeAndStore(task)
                batchProgress = index + 1
            }
        }
    }
}
