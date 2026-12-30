import MacCleanKit
import SwiftUI

struct HomeTrashNotice: View {
    @Environment(AppState.self) private var state
    @AppStorage(ManagerTheme.key) private var theme: ManagerTheme = .polar
    private let trash = LocalTrashStatus.shared
    let refresh: Int

    var body: some View {
        VStack(spacing: 0) {
            switch trash.summary {
            case nil, .empty:
                Color.clear.frame(height: 0)
            case .unavailable:
                notice(L10n.tr("无法读取本机废纸篓", "Trash unavailable"),
                       L10n.tr("请检查 Mac Manager 的完全磁盘访问权限。", "Check Full Disk Access for Mac Manager."),
                       L10n.tr("检查权限", "Check access")) {
                    PermissionManager.shared.openFullDiskAccessSettings()
                }
            case let .items(count, bytes, partial):
                notice(L10n.tr("废纸篓", "Trash"),
                       CleanupStrings.itemCount(count) + " · " + sizeText(bytes, partial: partial),
                       L10n.tr("查看项目", "Review"), canEmpty: true) {
                    state.reviewTrashRequested = true
                    state.selectedSidebarItem = .trashBins
                }
            }
        }
        .onAppear { trash.beginObserving() }
        .onDisappear { trash.endObserving() }
        .onChange(of: refresh) { trash.refresh() }
    }

    private func sizeText(_ bytes: UInt64?, partial: Bool) -> String {
        guard let bytes else { return L10n.tr("正在计算占用空间…", "Calculating size…") }
        if partial && bytes == 0 { return L10n.tr("部分项目无法统计，清理前请先查看。", "Some sizes are unavailable. Review before emptying.") }
        let size = FileSizeFormatter.format(bytes)
        return partial
            ? L10n.format("已统计 \(size)，部分项目未计入。", "\(size) counted so far. Some items were skipped.")
            : L10n.tr("共", "Total") + " " + size
    }

    private func notice(_ title: String, _ detail: String, _ action: String,
                        canEmpty: Bool = false, perform: @escaping () -> Void) -> some View {
        HStack(spacing: 11) {
            Button(action: perform) {
                HStack(spacing: 11) {
                    ManagerSymbol("trash")
                        .font(.system(size: 15, weight: .medium)).foregroundStyle(theme.accent)
                        .frame(width: 30, height: 30)
                        .background(theme.accent.opacity(0.09), in: RoundedRectangle(cornerRadius: 9))
                        .accessibilityHidden(true)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 10) { noticeText(title, detail) }.fixedSize()
                        VStack(alignment: .leading, spacing: 3) { noticeText(title, detail) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 5) {
                            Text(action)
                            ManagerSymbol("chevron.forward").font(.caption.bold())
                        }.fixedSize()
                        ManagerSymbol("chevron.forward").font(.caption.bold())
                    }
                    .font(.callout.weight(.semibold)).foregroundStyle(theme.accent)
                    .layoutPriority(-1)
                }
                .padding(.horizontal, 8).frame(minHeight: 34)
                .contentShape(Rectangle())
            }
            .buttonStyle(HomeShortcutStyle(radius: 11))
            .help(action + " · " + detail)
            .accessibilityLabel(action)
            .accessibilityValue(title + " · " + detail)
            if canEmpty {
                Button {
                    QuickEmptyTrash.shared.request(state)
                } label: {
                    HStack(spacing: 6) {
                        if trash.busy { TaskSpinner(size: 14) }
                        Text(trash.busy ? L10n.tr("处理中…", "Working…") : L10n.tr("一键清空", "Empty Trash"))
                    }
                }
                .buttonStyle(ToolActionStyle(.destructive, compact: true))
                .fixedSize(horizontal: false, vertical: true)
                .layoutPriority(1)
                .help(L10n.tr("清空前将再次确认，清空后无法恢复。", "Confirm before permanently emptying the Trash."))
                .disabled(trash.busy)
            }
        }
        .padding(.leading, 9).padding(.trailing, 17).padding(.vertical, 10)
        .background { if theme != .dawn { Color.clear.toolSurface() } }
        .padding(.top, 14)
    }

    @ViewBuilder private func noticeText(_ title: String, _ detail: String) -> some View {
        Text(title).font(.system(size: 13, weight: .semibold))
        Text(detail).font(.system(size: 12.5)).foregroundStyle(theme.muted)
            .fixedSize(horizontal: false, vertical: true)
    }
}
