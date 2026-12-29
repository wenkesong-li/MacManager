import SwiftUI
import MacCleanKit

struct MaintenanceView: View {
    @State private var taskStates: [MaintenanceTask: TaskState] = [:]
    @State private var executor = MaintenanceExecutor()
    @State private var batchProgress: String?
    /// When non-nil, the confirmation alert is presented for this task.
    @State private var taskAwaitingConfirmation: MaintenanceTask?

    enum TaskState {
        case idle
        case running
        case completed(String)
        case failed(String)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                ToolHeader(item: .maintenance, subtitle: L10n.tr("运行系统维护任务，让 Mac 保持健康", "Run system maintenance tasks to keep your Mac healthy", "Выполняйте задачи обслуживания, чтобы поддерживать Mac в хорошем состоянии"))
                Spacer()
                // Was "Run All" — but blanket-running every task in this
                // module hides hours-long Spotlight/Launch-Services
                // disruption behind a single click. Only fire-and-forget
                // safe tasks now; advanced ones require per-task consent.
                Button(batchProgress ?? L10n.tr("运行安全任务", "Run Safe Tasks", "Запустить безопасные задачи")) { runSafeTasks() }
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
            L10n.tr("运行 \(taskAwaitingConfirmation?.title ?? "")？", "Run \(taskAwaitingConfirmation?.title ?? "")?", "Запустить \(taskAwaitingConfirmation?.title ?? "")?"),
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
            Label(title, systemImage: severity == .safe ? "checkmark.shield" : "exclamationmark.triangle")
                .font(.headline)
                .foregroundStyle(severity == .safe ? Color.managerAccent : Color.orange)
            VStack(spacing: 0) {
                ForEach(tasks) { task in
                    if task != tasks.first { Divider().padding(.leading, 64) }
                    taskRow(task)
                }
            }
            .padding(.vertical, 4)
            .toolSurface()
        }
    }

    private func taskRow(_ task: MaintenanceTask) -> some View {
        HStack(spacing: 12) {
            Image(systemName: task.icon)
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
                        .foregroundStyle(Color.managerMuted)
                        .lineLimit(2).help(message).textSelection(.enabled)
                } else {
                    Text(task.description)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Spacer()

            statusView(for: task)

            Button {
                didTapRun(task)
            } label: {
                Image(systemName: task.severity == .advanced
                      ? "exclamationmark.triangle.fill"
                      : "play.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(task.severity == .advanced
                                     ? Color.orange.opacity(0.85)
                                     : Color.primary.opacity(0.6))
            }
            .buttonStyle(ToolIconStyle())
            .disabled(batchProgress != nil || isRunning(task))
            .accessibilityLabel(L10n.tr("运行 \(task.title)", "Run \(task.title)", "Запустить \(task.title)"))
            .help(task.severity == .advanced
                  ? L10n.tr("可能带来持续数小时的影响——将打开确认窗口", "Has multi-hour side effects — opens a confirmation", "Может влиять на систему несколько часов — откроется окно подтверждения")
                  : L10n.tr("运行此任务", "Run this task", "Запустить эту задачу"))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)

    }

    @ViewBuilder
    private func statusView(for task: MaintenanceTask) -> some View {
        switch taskStates[task] {
        case .running:
            ProgressView()
                .controlSize(.small)
                .tint(.primary)
                .accessibilityLabel(L10n.tr("运行中", "Running", "Выполнение"))
        case .completed(let output):
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
                .accessibilityLabel(L10n.tr("已完成", "Completed", "Готово"))
                .help(output.isEmpty ? L10n.tr("已完成", "Completed", "Готово") : output)
        case .failed(let message):
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .help(message)
        case .idle, .none:
            EmptyView()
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
        batchProgress = "0 / \(safeTasks.count)"
        Task {
            defer { batchProgress = nil }
            for (index, task) in safeTasks.enumerated() {
                batchProgress = L10n.tr("运行中", "Running", "Выполнение") + " \(index + 1) / \(safeTasks.count)"
                taskStates[task] = .running
                await executeAndStore(task)
            }
        }
    }
}
