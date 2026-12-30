import SwiftUI
import AppKit
import MacCleanKit

struct FileHandlerView: View {
    @StateObject private var viewModel = FileHandlerViewModel()

    var body: some View {
        VStack(spacing: 0) {
            // Top bar: search + restore button
            HStack(spacing: 8) {
                ToolSearchField(L10n.tr("搜索文件类型或应用", "Search file types or apps", "Поиск по типу файла или приложению"),
                                text: $viewModel.searchText)
                Button(action: {
                    viewModel.loadBackups()
                    viewModel.showRestoreSheet = true
                }) {
                    ManagerSymbol("clock.arrow.circlepath")
                        .font(.system(size: 12))
                }
                .buttonStyle(ToolIconStyle())
                .accessibilityLabel(L10n.tr("版本历史", "Version history", "История версий"))
                .help(L10n.tr("版本历史", "Version history", "История версий"))
                Button(action: { viewModel.loadHandlers() }) {
                    ManagerSymbol("arrow.clockwise")
                        .font(.system(size: 12))
                }
                .buttonStyle(ToolIconStyle())
                .disabled(viewModel.isLoading || viewModel.isRestoring)
                .accessibilityLabel(L10n.tr("刷新", "Refresh", "Обновить"))
                .help(L10n.tr("刷新", "Refresh", "Обновить"))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            Divider()

            if viewModel.isLoading {
                Spacer()
                ProgressView()
                    .controlSize(.large)
                    .tint(.primary)
                Spacer()
            } else if viewModel.handlers.isEmpty {
                Spacer()
                VStack(spacing: 12) {
                    ManagerSymbol("doc.badge.gearshape")
                        .font(.system(size: 40, weight: .light))
                        .foregroundStyle(.secondary)
                    Text(L10n.tr("没有自定义的文件打开方式", "No custom file associations", "Нет пользовательских связей типов файлов"))
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            } else if viewModel.filteredHandlers.isEmpty {
                Spacer()
                VStack(spacing: 12) {
                    ManagerSymbol("magnifyingglass")
                        .font(.system(size: 40, weight: .light))
                        .foregroundStyle(.secondary)
                    Text(L10n.tr("没有找到匹配的结果", "No matching results", "Совпадений не найдено"))
                        .font(.system(size: 13))
                        .foregroundStyle(Color.managerMuted)
                    Button(L10n.tr("清空搜索", "Clear search", "Очистить поиск")) { viewModel.searchText = "" }
                        .buttonStyle(ToolActionStyle(.secondary, compact: true))
                }
                Spacer()
            } else {
                List {
                    ForEach(viewModel.filteredHandlers) { handler in
                        HandlerRowView(
                            handler: handler,
                            appInfo: viewModel.getAppInfo(for: handler),
                            onDelete: { viewModel.deleteHandler(handler) }
                        )
                    }
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
            }
        }
        .sheet(isPresented: $viewModel.showRestoreSheet) {
            restoreSheet
        }
        .alert(L10n.tr("错误", "Error", "Ошибка"), isPresented: $viewModel.showError) {
            Button(L10n.tr("好", "OK", "ОК")) { viewModel.showError = false }
        } message: {
            Text(viewModel.errorMessage ?? L10n.tr("发生未知错误", "An unknown error occurred", "Произошла неизвестная ошибка"))
        }
        .onAppear { viewModel.loadHandlers() }
    }

    // MARK: - Restore Sheet

    private var restoreSheet: some View {
        VStack(spacing: 0) {
            HStack {
                Label(L10n.tr("还原版本", "Restore Version", "Восстановить версию"), managerSymbol: "clock.arrow.circlepath")
                    .font(.title3.weight(.semibold))
                Spacer()
                if viewModel.isRestoring {
                    ProgressView().controlSize(.small)
                    Text(L10n.tr("正在还原…", "Restoring…", "Восстановление…")).font(.callout)
                }
                Button(action: { viewModel.showRestoreSheet = false }) {
                    ManagerSymbol("xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(ToolIconStyle())
                .accessibilityLabel(L10n.tr("关闭", "Close")).help(L10n.tr("关闭", "Close"))
                .keyboardShortcut(.cancelAction)
                .disabled(viewModel.isRestoring)
            }
            .padding()

            Divider()

            if viewModel.backups.isEmpty {
                VStack(spacing: 12) {
                    Spacer()
                    ManagerSymbol("clock.badge.questionmark")
                        .font(.system(size: 40, weight: .light))
                        .foregroundStyle(.secondary)
                    Text(L10n.tr("没有可用的备份", "No backups available", "Нет доступных резервных копий"))
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .frame(maxWidth: .infinity, minHeight: 200)
            } else {
                List {
                    ForEach(Array(viewModel.backups.enumerated()), id: \.offset) { _, url in
                        BackupRowView(
                            url: url,
                            isRestoring: viewModel.isRestoring,
                            onRestore: { viewModel.restoreBackup(from: url) }
                        )
                    }
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
            }
        }
        .frame(width: 480, height: 360)
        .interactiveDismissDisabled(viewModel.isRestoring)
    }
}

// MARK: - Backup Row

private struct BackupRowView: View {
    let url: URL
    let isRestoring: Bool
    let onRestore: () -> Void

    var body: some View {
        HStack {
            ManagerSymbol("doc.badge.clock")
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(formattedDate)
                    .font(.system(size: 13, weight: .medium))
                Text(url.lastPathComponent)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
            Spacer()
            Button(action: onRestore) {
                Text(L10n.tr("还原", "Restore", "Восстановить"))
                    .font(.system(size: 12))
            }
            .buttonStyle(ToolActionStyle(.secondary, compact: true))
            .disabled(isRestoring)
        }
        .padding(.vertical, 6)
    }

    private var formattedDate: String {
        // Filename: launchservices-2026-06-26T11_12_26+08_00.plist
        // Underscores were originally colons (filesystem-safe encoding).
        let isoStr = url.lastPathComponent
            .replacingOccurrences(of: "launchservices-", with: "")
            .replacingOccurrences(of: ".plist", with: "")
            .replacingOccurrences(of: "_", with: ":")
        let isoFmt = ISO8601DateFormatter()
        isoFmt.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = isoFmt.date(from: isoStr) {
            let display = DateFormatter()
            display.locale = Locale(identifier: AppLanguage.current.localeIdentifier)
            display.dateStyle = .medium
            display.timeStyle = .medium
            return display.string(from: date)
        }
        return url.lastPathComponent
    }
}

// MARK: - Row View

private struct HandlerRowView: View {
    let handler: HandlerEntry
    let appInfo: (name: String, icon: NSImage)?
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            // App Icon
            if let info = appInfo {
                Image(nsImage: info.icon)
                    .resizable()
                    .frame(width: 34, height: 34)
            } else {
                ManagerSymbol("app.dashed")
                    .font(.system(size: 20))
                    .foregroundStyle(.tertiary)
                    .frame(width: 34, height: 34)
            }

            // File Type
            VStack(alignment: .leading, spacing: 2) {
                Text(handler.fileTypeDescription)
                    .font(.system(size: 13, weight: .medium, design: .monospaced))
                    .lineLimit(1)

                if let ct = handler.contentType {
                    Text("UTI: \(ct)").lineLimit(1).truncationMode(.middle).help(ct)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else if handler.urlScheme != nil {
                    Text(L10n.tr("URL Scheme", "URL Scheme", "URL-схема"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            // App Name
            if let info = appInfo {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(info.name).lineLimit(1).truncationMode(.middle).help(info.name)
                        .font(.system(size: 13))
                    if let bid = handler.appBundleIdentifier {
                        Text(bid)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                }
            } else {
                Text(L10n.tr("未知应用", "Unknown app", "Неизвестное приложение"))
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }

            // Delete button
            Button(action: onDelete) {
                ManagerSymbol("trash")
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
            }
            .buttonStyle(ToolIconStyle(destructive: true))
            .accessibilityLabel(L10n.format("删除关联 \(handler.fileTypeDescription)", "Remove association for \(handler.fileTypeDescription)"))
            .help(L10n.tr("删除此关联（自动备份当前版本）", "Remove (auto-backup created)", "Удалить связь (резервная копия создастся автоматически)"))
        }
        .padding(.vertical, 6)
    }
}
