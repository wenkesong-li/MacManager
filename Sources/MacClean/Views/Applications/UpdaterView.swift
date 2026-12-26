import SwiftUI
import AppKit
import MacCleanKit

struct UpdaterView: View {
    @State private var updates: [AppUpdateChecker.AppUpdate] = []
    @State private var isChecking = false
    @State private var hasChecked = false
    @State private var apps: [AppInfo] = []
    /// Update rows currently mid-action — drives the per-row spinner + disable.
    @State private var updatingIDs: Set<UUID> = []

    private let discovery = AppDiscovery()
    private let checker = AppUpdateChecker()

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                ToolHeader(item: .updater, subtitle: L10n.tr("检查可用的应用更新", "Check for available app updates", "Проверка доступных обновлений приложений"))
                Spacer()
                if hasChecked && !isChecking {
                    Button(L10n.tr("重新检查", "Recheck", "Проверить снова")) {
                        checkUpdates()
                    }
                    .buttonStyle(SuperEllipseButtonStyle(
                        gradient: ModuleTheme.applications.buttonGradient,
                        size: CGSize(width: 112, height: 34)
                    ))
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)

            if isChecking {
                Spacer()
                ProgressView(L10n.tr("正在检查更新...", "Checking for updates...", "Проверка обновлений..."))
                    .controlSize(.large)
                Spacer()
            } else if hasChecked && updates.isEmpty {
                Spacer()
                VStack(spacing: 14) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 44))
                        .foregroundStyle(.teal)
                    Text(L10n.tr("未发现可用更新", "No updates found", "Обновлений не найдено"))
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(.primary.opacity(0.7))
                }
                Spacer()
            } else if !updates.isEmpty {
                List {
                    ForEach(updates) { update in
                        HStack {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: update.app.path.path(percentEncoded: false)))
                                .resizable()
                                .frame(width: 36, height: 36)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(update.app.name)
                                    .font(.system(size: 13, weight: .medium))
                                Text("\(update.currentVersion) → \(update.availableVersion ?? "?")")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()

                            if updatingIDs.contains(update.id) {
                                ProgressView()
                                    .controlSize(.small)
                                    .frame(width: 60)
                            } else {
                                Button(L10n.tr("更新", "Update", "Обновить")) { startUpdate(update) }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                            }
                        }
                        .padding(.vertical, 6)
                    }
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
                .toolSurface()
                .padding(.horizontal, 24)
                .padding(.bottom, 24)
            } else {
                Spacer()
                VStack(spacing: 24) {
                    ToolGlyph(item: .updater, size: 78)
                    Button(L10n.tr("检查更新", "Check for Updates", "Проверить обновления")) {
                        checkUpdates()
                    }
                    .buttonStyle(SuperEllipseButtonStyle(
                        gradient: ModuleTheme.applications.buttonGradient,
                        size: CGSize(width: 170, height: 44)
                    ))
                }
                Spacer()
            }
        }
    }

    private func checkUpdates() {
        isChecking = true
        Task {
            apps = await discovery.discoverApps()
            updates = await checker.checkForUpdates(apps: apps)
            isChecking = false
            hasChecked = true
        }
    }

    /// Flip the row to a spinner + disable it the instant Update is tapped,
    /// fire the action, then hold the indicator briefly so the user clearly
    /// sees that the tap registered and something is happening.
    private func startUpdate(_ update: AppUpdateChecker.AppUpdate) {
        guard !updatingIDs.contains(update.id) else { return }
        updatingIDs.insert(update.id)
        Task {
            UpdaterActions.perform(update)
            try? await Task.sleep(for: .milliseconds(1200))
            updatingIDs.remove(update.id)
        }
    }
}
