import MacCleanKit
import SwiftUI

struct HomeTrashNotice: View {
    @Environment(AppState.self) private var state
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
                notice(L10n.tr("废纸篓里有 \(count) 项", "\(count) items in Trash"),
                       sizeText(bytes, partial: partial), L10n.tr("查看", "Review"), canEmpty: true) {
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
            ? L10n.tr("已统计 \(size)，部分项目未计入。", "\(size) counted so far. Some items were skipped.")
            : L10n.tr("本机约占用 \(size)，清空后无法恢复。", "About \(size) on this Mac. Emptying is permanent.")
    }

    private func notice(_ title: String, _ detail: String, _ action: String,
                        canEmpty: Bool = false, perform: @escaping () -> Void) -> some View {
        HStack(spacing: 13) {
            Image(systemName: "trash.fill")
                .font(.system(size: 18, weight: .medium)).foregroundStyle(.orange)
                .frame(width: 36, height: 36)
                .background(.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 11))
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Button(action, action: perform).buttonStyle(ToolActionStyle(.secondary)).fixedSize()
            if canEmpty {
                Button {
                    QuickEmptyTrash.shared.request(state)
                } label: {
                    Label(trash.busy ? L10n.tr("处理中…", "Working…") : L10n.tr("一键清空", "Empty Trash"),
                          systemImage: "trash")
                }
                .buttonStyle(ToolActionStyle(.destructive))
                .fixedSize()
                .disabled(trash.busy)
            }
        }
        .padding(.horizontal, 17).padding(.vertical, 13)
        .background(.orange.opacity(0.065), in: RoundedRectangle(cornerRadius: 17))
        .toolSurface()
        .padding(.top, 14)
    }
}
