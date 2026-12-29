import MacCleanKit
import SwiftUI

struct OnboardingView: View {
    @Binding var isPresented: Bool
    @State private var permissions = false

    var body: some View {
        VStack(spacing: 0) {
            if permissions {
                CleanupPermissionsView()
            } else {
                ZStack {
                    AuroraField()
                    HStack(spacing: 14) {
                        ManagerMark(size: 44)
                        Text(MCConstants.appName)
                            .font(.system(size: 29, weight: .bold, design: .rounded))
                    }
                        .foregroundStyle(.white)
                        .padding(.vertical, 10).padding(.horizontal, 22)
                        .background(.black.opacity(0.64), in: RoundedRectangle(cornerRadius: 19))
                        .accessibilityAddTraits(.isHeader)
                }
                .frame(height: 130)
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        feature("internaldrive", L10n.tr("先看磁盘占用", "Check storage first"),
                                L10n.tr("首页显示可用空间、内存和处理器负载。点“分析空间”可查看文件夹占用。",
                                        "Home shows storage, memory and CPU usage. Choose Analyze storage to inspect folders."))
                        feature("scope", L10n.tr("先扫描，再确认", "Review before cleaning"),
                                L10n.tr("智能扫描只列出检查结果。选好项目并确认后才会清理。",
                                        "Smart Scan finds items for review. Select what to remove and confirm to proceed."))
                        feature("square.grid.3x3", L10n.tr("找到常用工具", "Find your tools"),
                                L10n.tr("打开“全部”可调整分组和顺序。隐藏的工具仍可通过顶部搜索打开。",
                                        "Open All tools to rearrange groups and tools. Search also finds hidden items."))
                    }
                    .padding(24).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            Divider()
            HStack {
                Button(permissions ? L10n.tr("返回", "Back") : L10n.tr("了解清理权限", "Cleanup permissions")) {
                    permissions.toggle()
                }
                .buttonStyle(ToolActionStyle(.secondary))
                Spacer()
                Button(L10n.tr("进入首页", "Open Home")) { isPresented = false }
                    .buttonStyle(ToolActionStyle(.primary)).keyboardShortcut(.defaultAction)
            }.padding(.horizontal, 22).padding(.vertical, 16)
        }
        .frame(width: 550, height: 464)
        .background(Color.managerPanel)
        .onExitCommand { isPresented = false }
    }

    private func feature(_ symbol: String, _ title: String, _ explanation: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol).font(.title2).foregroundStyle(Color.managerAccent)
                .frame(width: 28, height: 23).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(explanation).font(.body).foregroundStyle(Color.managerMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }.accessibilityElement(children: .combine)
    }
}
