import SwiftUI

package struct LocalTrashRow: View {
    private let trash = LocalTrashStatus.shared
    private let onTrashAction: (MenuStatusItem.TrashAction) -> Void

    package init(onTrashAction: @escaping (MenuStatusItem.TrashAction) -> Void) {
        self.onTrashAction = onTrashAction
    }

    package var body: some View {
        HStack(spacing: 9) {
            Button { onTrashAction(.review) } label: {
                HStack(spacing: 9) {
                    Image(systemName: "trash.fill")
                        .font(.system(size: 15)).foregroundStyle(.orange)
                        .frame(width: 31, height: 31)
                        .background(.orange.opacity(0.13), in: RoundedRectangle(cornerRadius: 9))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.tr("本机废纸篓", "Local Trash")).fontWeight(.semibold)
                        Text(trashDetail).font(.caption).foregroundStyle(.secondary)
                            .lineLimit(1).minimumScaleFactor(0.85)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(L10n.tr("查看废纸篓", "Review Trash"))
            if case .items = trash.summary {
                Button { onTrashAction(.empty) } label: {
                    Text(trash.busy ? L10n.tr("处理中…", "Working…") : L10n.tr("一键清空", "Empty Trash"))
                        .fontWeight(.semibold).foregroundStyle(.red)
                        .padding(.horizontal, 11).frame(height: 29)
                        .background(.red.opacity(0.11), in: RoundedRectangle(cornerRadius: 9))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(trash.busy)
            } else if case .unavailable = trash.summary {
                Button(L10n.tr("查看并清理", "Review Trash")) { onTrashAction(.review) }
            }
        }
        .frame(height: 34)
    }

    private var trashDetail: String {
        switch trash.summary {
        case nil: return L10n.tr("正在读取…", "Loading…")
        case .empty: return L10n.tr("已清空 · 0 字节", "Empty · 0 bytes")
        case .unavailable: return L10n.tr("无法读取占用", "Size unavailable")
        case let .items(count, bytes, partial):
            let items = L10n.tr("\(count) 项", "\(count) items")
            guard let bytes else { return items + L10n.tr(" · 正在计算…", " · Calculating…") }
            if partial && bytes == 0 { return items + L10n.tr(" · 大小未知", " · Unknown size") }
            let size = FileSizeFormatter.format(bytes)
            return items + " · " + (partial ? L10n.tr("至少 \(size)", "At least \(size)") : size)
        }
    }
}
