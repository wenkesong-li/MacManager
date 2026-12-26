import SwiftUI
import MacCleanKit

struct ShredderView: View {
    @State private var confirmErase = false
    @State private var dropActive = false
    @State private var filesToShred: [URL] = []
    @State private var eraseMode: SecureEraser.EraseMode = .standard
    @State private var isProcessing = false
    @State private var result: SecureEraser.EraseResult?

    private let eraser = SecureEraser()

    var body: some View {
        VStack(spacing: 0) {
            ToolHeader(item: .shredder, subtitle: L10n.tr(
                "先检查文件路径，再确认处理方式。", "Review paths and choose how to remove the files.",
                "Проверьте пути и выберите способ удаления."))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 24).padding(.vertical, 16)

            Spacer()

            if let result {
                VStack(spacing: 16) {
                    Image(systemName: result.errors.isEmpty
                          ? "checkmark.circle.fill"
                          : "exclamationmark.triangle.fill")
                        .font(.system(size: 50))
                        .foregroundStyle(result.errors.isEmpty ? Color.green : Color.orange)
                    Text(L10n.tr("已处理 \(result.erasedCount) 项", "\(result.erasedCount) items processed", "\(result.erasedCount) \(L10n.russianPlural(result.erasedCount, one: "файл удалён", few: "файла удалено", many: "файлов удалено"))"))
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Text(FileSizeFormatter.format(result.totalSize))
                        .font(.system(size: 14))
                        .foregroundStyle(.primary.opacity(0.7))

                    if let firstError = result.errors.first?.1 {
                        Text(firstError)
                            .font(.system(size: 13))
                            .foregroundStyle(.primary.opacity(0.75))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 40)
                            .textSelection(.enabled)

                        if result.errors.count > 1 {
                            Text(L10n.tr(
                                "以及另外 \(result.errors.count - 1) 个错误",
                                "And \(result.errors.count - 1) more error\(result.errors.count == 2 ? "" : "s")",
                                "И ещё \(result.errors.count - 1) \(L10n.russianPlural(result.errors.count - 1, one: "ошибка", few: "ошибки", many: "ошибок"))"))
                                .font(.system(size: 12))
                                .foregroundStyle(.primary.opacity(0.6))
                        }
                    }

                    Button(L10n.tr("完成", "Done", "Готово")) {
                        self.result = nil
                        filesToShred = []
                    }
                    .buttonStyle(.bordered)
                    .tint(.primary)
                }
            } else if isProcessing {
                ProgressView(L10n.tr("正在粉碎文件...", "Shredding files...", "Уничтожение файлов..."))
                    .foregroundStyle(.primary)
                    .tint(.primary)
            } else {
                VStack(spacing: 16) {
                    if filesToShred.isEmpty { dropZone }
                    else { selectionList }
                    modePicker
                    if !filesToShred.isEmpty {
                        Button(actionTitle) { confirmErase = true }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.large)
                            .tint(eraseMode == .standard ? Color.accentColor : Color.red)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 18)
            }

            Spacer()
        }
        .confirmationDialog(
            "\(actionTitle) · \(filesToShred.count)",
            isPresented: $confirmErase, titleVisibility: .visible
        ) {
            Button(actionTitle, role: .destructive) { shred() }
            Button(L10n.tr("取消", "Cancel", "Отмена"), role: .cancel) {}
        } message: {
            Text(modeNote)
        }
    }

    private var actionTitle: String {
        switch eraseMode {
        case .standard: L10n.tr("移到废纸篓", "Move to Trash", "В Корзину")
        case .permanent: L10n.tr("永久删除", "Permanent Delete", "Безвозвратно")
        case .secure: L10n.tr("安全擦除", "Secure Erase", "С перезаписью")
        }
    }

    private var modeNote: String {
        switch eraseMode {
        case .standard:
            L10n.tr("清空废纸篓前可以从访达恢复。", "Restore in Finder before emptying the Trash.", "Восстановление в Finder доступно до очистки Корзины.")
        case .permanent:
            L10n.tr("跳过废纸篓，删除后无法撤销。", "Skips the Trash. This cannot be undone.", "Удаление без Корзины. Отменить его нельзя.")
        case .secure:
            L10n.tr("覆盖并删除文件，无法撤销。仅适用于文件，固态硬盘上无法保证物理擦除。",
                    "Overwrite and delete files permanently. Files only. Physical erasure on SSDs is not guaranteed.",
                    "Безвозвратная перезапись и удаление файлов. Не для папок. Физическое стирание на SSD не гарантируется.")
        }
    }

    private var modePicker: some View {
        VStack(spacing: 8) {
            Picker(L10n.tr("模式", "Mode", "Режим"), selection: $eraseMode) {
                Text(L10n.tr("移到废纸篓", "Move to Trash", "В Корзину")).tag(SecureEraser.EraseMode.standard)
                Text(L10n.tr("永久删除", "Permanent Delete", "Безвозвратно")).tag(SecureEraser.EraseMode.permanent)
                Text(L10n.tr("安全擦除", "Secure Erase", "С перезаписью")).tag(SecureEraser.EraseMode.secure)
            }
            .pickerStyle(.segmented).labelsHidden()
            .frame(maxWidth: 420)
            Label(modeNote, systemImage: eraseMode == .standard ? "info.circle" : "exclamationmark.triangle.fill")
                .font(.callout)
                .foregroundStyle(eraseMode == .standard ? Color.secondary : Color.orange)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var dropZone: some View {
        VStack(spacing: 18) {
            Image(systemName: "doc.badge.plus")
                .font(.system(size: 52, weight: .light))
                .foregroundStyle(ModuleTheme.files.buttonGradient)
            Text(L10n.tr("拖入文件或文件夹", "Drop files or folders here", "Перетащите файлы или папки сюда"))
                .font(.title3.weight(.semibold))
            Button(L10n.tr("选择文件", "Select Files", "Выбрать файлы")) { selectFiles() }
                .buttonStyle(SuperEllipseButtonStyle(
                    gradient: ModuleTheme.files.buttonGradient,
                    size: CGSize(width: 140, height: 40)
                ))
        }
        .frame(maxWidth: .infinity, minHeight: 185, maxHeight: 270)
        .background(.cyan.opacity(dropActive ? 0.16 : 0.04), in: RoundedRectangle(cornerRadius: 22))
        .overlay {
            RoundedRectangle(cornerRadius: 22)
                .stroke(.cyan.opacity(dropActive ? 0.9 : 0.45), style: StrokeStyle(lineWidth: 1.5, dash: [6, 6]))
        }
        .contentShape(Rectangle())
        .dropDestination(for: URL.self) { urls, _ in
            guard !isProcessing, result == nil, !urls.isEmpty, urls.allSatisfy(\.isFileURL) else { return false }
            var seen = Set<URL>()
            filesToShred = urls.filter { seen.insert($0).inserted }
            return true
        } isTargeted: { dropActive = $0 }
    }

    private var selectionList: some View {
        VStack(spacing: 0) {
            HStack {
                Text(L10n.tr("已选择 \(filesToShred.count) 项", "\(filesToShred.count) items selected", "Выбрано объектов: \(filesToShred.count)"))
                    .font(.headline)
                Spacer()
                Button(L10n.tr("取消全选", "Deselect All", "Снять всё")) { filesToShred = [] }
                    .buttonStyle(.borderless)
            }.padding(14)
            Divider()
            List(filesToShred, id: \.self) { url in
                HStack(spacing: 12) {
                    Image(systemName: url.hasDirectoryPath ? "folder.fill" : "doc.fill")
                        .font(.title3).foregroundStyle(.cyan)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                        Text(url.deletingLastPathComponent().path(percentEncoded: false))
                            .foregroundStyle(.secondary).font(.callout)
                            .lineLimit(1).truncationMode(.middle)
                    }.help(url.path(percentEncoded: false))
                    Spacer()
                    Button {
                        filesToShred.removeAll { $0 == url }
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help(L10n.tr("取消选择", "Deselect", "Снять выбор"))
                }.padding(.vertical, 4)
            }
            .listStyle(.inset)
            .scrollContentBackground(.hidden)
        }
        .frame(minHeight: 125, maxHeight: 320)
        .toolSurface()
    }

    private func selectFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.canChooseFiles = true

        if panel.runModal() == .OK {
            filesToShred = panel.urls
        }
    }

    private func shred() {
        isProcessing = true
        Task {
            result = await eraser.erase(urls: filesToShred, mode: eraseMode)
            isProcessing = false
        }
    }
}
