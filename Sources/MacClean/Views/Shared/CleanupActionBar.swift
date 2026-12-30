import SwiftUI
import MacCleanKit

/// Shared footer for smart scan, individual tools and the duplicate manager.
/// Confirmation always stays with the owner of the action.
struct CleanupActionBar: View {
    let selectedCount: Int
    let totalCount: Int?
    let selectedSize: UInt64
    var actionLabel: String? = nil
    var permanent = false
    let action: () -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                selection.fixedSize()
                Spacer(minLength: 6)
                cleanButton.fixedSize()
            }
            VStack(alignment: .leading, spacing: 10) {
                selection
                cleanButton.frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .padding(.top, 2)
    }

    private var selection: some View {
        HStack(spacing: 10) {
            if let totalCount, totalCount > 0 {
                VStack(alignment: .leading, spacing: 5) {
                    Text(CleanupStrings.selectionSummary(selected: selectedCount, total: totalCount))
                    ProgressView(value: min(1, Double(selectedCount) / Double(totalCount)))
                        .progressViewStyle(.linear)
                        .tint(Color.managerAccent)
                        .accessibilityHidden(true)
                }
                .fixedSize(horizontal: true, vertical: true)
            } else {
                Label(L10n.format("已选 \(selectedCount) 项", "\(selectedCount) selected", "Выбрано объектов: \(selectedCount)"),
                      managerSymbol: "doc.on.doc")
            }
            Rectangle().fill(Color.managerMuted.opacity(0.3)).frame(width: 1, height: 20)
            Text(FileSizeFormatter.format(selectedSize))
                .font(.system(size: 17, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.primary)
        }
        .font(.callout).monospacedDigit().foregroundStyle(Color.managerMuted)
        .accessibilityElement(children: .combine)
    }

    private var cleanButton: some View {
        let label = actionLabel ?? (permanent ? L10n.tr("永久删除…", "Delete permanently…") :
                                    L10n.tr("清理所选", "Clean selected", "Очистить выбранное"))
        return Button(action: action) {
            Label(label, managerSymbol: permanent ? "trash.slash" : actionLabel == nil ? "trash" : "square.stack.3d.up")
                .padding(.horizontal, 4).frame(minHeight: 25)
        }
        .buttonStyle(ToolActionStyle(permanent ? .destructive : .primary, compact: true))
        .disabled(selectedCount == 0)
        .help(selectedCount == 0
              ? L10n.tr("请至少勾选一个要清理的项目", "Select at least one item to clean", "Выберите хотя бы один объект для очистки")
              : label)
    }
}

func cleanupConfirmationMessage(for categories: Set<ScanCategory>) -> String {
    var messages: [String] = []
    if !categories.subtracting([.trashBins, .universalBinaries]).isEmpty {
        messages.append(L10n.tr(
            "选中的文件会移到废纸篓，如有需要仍可恢复。",
            "Selected files will be moved to Trash so you can recover them if needed.",
            "Выбранные файлы будут перемещены в Корзину, откуда их можно восстановить."))
    }
    if categories.contains(.trashBins) {
        messages.append(L10n.tr(
            "废纸篓中选中的项目将永久删除，无法恢复。",
            "Selected items already in Trash will be permanently deleted and cannot be restored.",
            "Выбранные объекты из Корзины будут удалены безвозвратно."))
    }
    if categories.contains(.universalBinaries) {
        messages.append(L10n.tr(
            "应用中未使用的架构将被移除。恢复可能需要重新安装应用。",
            "Unused architectures will be removed from applications. Restoring them may require reinstalling the apps.",
            "Из приложений будут удалены лишние архитектуры. Для восстановления может потребоваться переустановка приложений."))
    }
    return messages.joined(separator: "\n\n")
}
