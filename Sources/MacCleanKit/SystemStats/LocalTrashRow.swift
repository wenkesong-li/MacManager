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
                    Image(systemName: "trash")
                        .font(.system(size: 15, weight: .medium)).foregroundStyle(MenuInk.accent)
                        .frame(width: 31, height: 31).accessibilityHidden(true)
                        .background(MenuInk.accent.opacity(0.09), in: Circle())

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 5) {
                            Text(L10n.tr("本机废纸篓", "Local Trash")).fontWeight(.semibold).foregroundStyle(MenuInk.title)
                                .lineLimit(1).minimumScaleFactor(0.76)
                            Image(systemName: "chevron.forward").font(.system(size: 9, weight: .bold))
                                .foregroundStyle(ManagerTheme.current.muted).accessibilityHidden(true)
                        }
                        Text(trashDetail).font(.system(size: 11)).foregroundStyle(ManagerTheme.current.muted)
                            .lineLimit(1).minimumScaleFactor(0.85)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(MenuActionStyle(quiet: true))
            .accessibilityLabel(L10n.tr("查看废纸篓", "Review Trash")).accessibilityValue(trashDetail)
            .help(L10n.tr("查看废纸篓", "Review Trash") + " · " + trashDetail)
            if case .items = trash.summary {
                Button { onTrashAction(.empty) } label: {
                    Text(trash.busy ? L10n.tr("处理中…", "Working…") : L10n.tr("一键清空", "Empty Trash"))
                        .fontWeight(.semibold).foregroundStyle(.red).lineLimit(1).minimumScaleFactor(0.78)
                        .padding(.horizontal, 11).frame(height: 29)
                        .background(.red.opacity(0.11), in: RoundedRectangle(cornerRadius: 9))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(L10n.tr("清空废纸篓", "Empty Trash"))
                .disabled(trash.busy)
            } else if case .unavailable = trash.summary {
                Button { onTrashAction(.review) } label: {
                    Text(L10n.tr("查看废纸篓", "Review Trash"))
                        .padding(.horizontal, 10).frame(height: 29)
                }
                .buttonStyle(MenuActionStyle())
            }
        }
        .padding(.horizontal, 7)
        .frame(height: 44)
        .background(MenuInk.surface.opacity(0.52), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous)
            .strokeBorder(MenuInk.accent.opacity(0.11)).allowsHitTesting(false))
    }

    private var trashDetail: String {
        switch trash.summary {
        case nil: return L10n.tr("正在读取…", "Loading…")
        case .empty: return L10n.tr("已清空 · 0 字节", "Empty · 0 bytes")
        case .unavailable: return L10n.tr("无法读取占用", "Size unavailable")
        case let .items(count, bytes, partial):
            let items = CleanupStrings.itemCount(count)
            guard let bytes else { return items + L10n.tr(" · 正在计算…", " · Calculating…") }
            if partial && bytes == 0 { return items + L10n.tr(" · 大小未知", " · Unknown size") }
            let size = FileSizeFormatter.format(bytes)
            return items + " · " + (partial ? L10n.tr("至少 \(size)", "At least \(size)") : size)
        }
    }
}
