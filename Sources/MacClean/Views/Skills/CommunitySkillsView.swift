import SwiftUI
import MacCleanKit

extension CommunitySkill {
    var localizedSummary: String { L10n.tr(summary, english) }
    var localizedCategory: String {
        switch category {
        case "开发": L10n.tr("开发", "Development")
        case "效率": L10n.tr("效率", "Productivity")
        case "设计": L10n.tr("设计", "Design")
        default: L10n.tr("研究", "Research")
        }
    }
    var tint: Color {
        switch category {
        case "开发": .indigo
        case "效率": .teal
        case "设计": .purple
        default: .blue
        }
    }
}

struct CommunitySkillsView: View {
    let items: [InstalledSkill]
    let query: String
    let category: String
    let show: (InstalledSkill) -> Void
    let install: (CommunitySkill) -> Void

    private var matches: [CommunitySkill] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return CommunitySkill.catalog.filter { entry in
            (category.isEmpty || entry.category == category) &&
            (term.isEmpty || [entry.id, entry.name, entry.summary, entry.english, entry.localizedSummary, entry.localizedCategory]
                .contains { $0.localizedCaseInsensitiveContains(term) })
        }
    }

    var body: some View {
        let results = matches
        if results.isEmpty {
            ToolEmptyState.search(text: query)
        } else {
            List(results) { entry in
                let installed = items.first { $0.name == entry.name }
                Button {
                    if let installed { show(installed) } else { install(entry) }
                } label: {
                    ToolHeadingLayout(spacing: 10, minimumTitleWidth: 277) {
                        HStack(alignment: .top, spacing: 12) {
                            ManagerSymbol(entry.icon)
                                .font(.system(size: 19, weight: .medium)).foregroundStyle(entry.tint)
                                .frame(width: 42, height: 42)
                                .background(entry.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                            VStack(alignment: .leading, spacing: 5) {
                                Text(entry.name).font(.headline).lineLimit(1).truncationMode(.middle)
                                Text(entry.localizedSummary).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                                ToolButtonFlow(spacing: 6) {
                                    Text(entry.localizedCategory).foregroundStyle(entry.tint)
                                    Text(entry.source.repository).foregroundStyle(.secondary)
                                }.font(.callout)
                            }
                        }
                        if installed != nil {
                            Label(L10n.tr("已安装", "Installed"), managerSymbol: "checkmark.circle.fill")
                                .foregroundStyle(.secondary).fixedSize()
                        } else {
                            Label(L10n.tr("预览安装", "Preview"), managerSymbol: "arrow.down.circle")
                                .font(.callout.weight(.semibold)).foregroundStyle(Color.accentColor)
                                .padding(.horizontal, 11).frame(height: 30)
                                .background(Color.accentColor.opacity(0.09), in: RoundedRectangle(cornerRadius: 9))
                                .fixedSize()
                        }
                    }
                    .padding(.horizontal, 6).padding(.vertical, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .modifier(ToolFeedback(radius: 8, tint: .managerAccent))
                .help(entry.source.title)
            }
            .listStyle(.inset).scrollContentBackground(.hidden)
        }
    }
}
