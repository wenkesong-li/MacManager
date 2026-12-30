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
                    ManagerSymbol("trash")
                        .font(.system(size: 15, weight: .medium)).foregroundStyle(MenuInk.accent)
                        .frame(width: 31, height: 31).accessibilityHidden(true)
                        .background(MenuInk.accent.opacity(0.09), in: Circle())

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 5) {
                            Text(L10n.tr("本机废纸篓", "Local Trash")).fontWeight(.semibold).foregroundStyle(MenuInk.title)
                                .lineLimit(1).minimumScaleFactor(0.76)
                            ManagerSymbol("chevron.forward").font(.system(size: 9, weight: .bold))
                                .foregroundStyle(ManagerTheme.current.muted).accessibilityHidden(true)
                        }
                        Text(trashDetail).font(.system(size: 11)).foregroundStyle(ManagerTheme.current.muted)
                            .lineLimit(1).minimumScaleFactor(0.85)
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, minHeight: 38)
                .contentShape(Rectangle())
            }
            .buttonStyle(MenuActionStyle(quiet: true))
            .frame(minWidth: 172, maxWidth: .infinity)
            .accessibilityLabel(L10n.tr("查看废纸篓", "Review Trash")).accessibilityValue(trashDetail)
            .help(L10n.tr("查看废纸篓", "Review Trash") + " · " + trashDetail)
            if case .items = trash.summary {
                let title = trash.busy ? L10n.tr("处理中…", "Working…") : L10n.tr("一键清空", "Empty Trash")
                Button { onTrashAction(.empty) } label: {
                    ViewThatFits(in: .horizontal) {
                        Text(title).fixedSize()
                        if trash.busy { ProgressView().controlSize(.small) }
                        else { ManagerSymbol("trash") }
                    }
                    .fontWeight(.semibold).foregroundStyle(.red)
                    .padding(.horizontal, 10).frame(minWidth: 31, minHeight: 31)
                    .background(.red.opacity(0.11), in: RoundedRectangle(cornerRadius: 9))
                    .contentShape(Rectangle())
                }
                .buttonStyle(MenuActionStyle(quiet: true))
                .accessibilityLabel(title)
                .help(L10n.tr("清空废纸篓", "Empty Trash"))
                .disabled(trash.busy)
            } else if case .unavailable = trash.summary {
                Button { onTrashAction(.review) } label: {
                    ViewThatFits(in: .horizontal) {
                        Text(L10n.tr("查看废纸篓", "Review Trash")).fixedSize()
                        ManagerSymbol("arrow.up.forward")
                    }
                    .padding(.horizontal, 10).frame(minWidth: 31, minHeight: 31)
                }
                .buttonStyle(MenuActionStyle())
                .accessibilityLabel(L10n.tr("查看废纸篓", "Review Trash"))
                .help(L10n.tr("查看废纸篓", "Review Trash"))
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
            return items + " · " + (partial ? L10n.format("至少 \(size)", "At least \(size)") : size)
        }
    }
}
