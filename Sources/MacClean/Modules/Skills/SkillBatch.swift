import Foundation
import MacCleanKit

struct SkillCheck: Identifiable, Sendable {
    enum Status: Int, CaseIterable, Sendable {
        case different, failed, updated, missing, matching, managed
        var label: String {
            switch self {
            case .different: L10n.tr("有差异", "Changes")
            case .failed: L10n.tr("失败", "Failed")
            case .updated: L10n.tr("已更新", "Updated")
            case .missing: L10n.tr("未配置来源", "No source")
            case .matching: L10n.tr("一致", "Matching")
            case .managed: L10n.tr("只读", "Read only")
            }
        }
    }

    let skill: InstalledSkill
    let status: Status
    var review: SkillReview?
    var detail = ""
    var backup: URL?
    var id: String { skill.id }

    static func check(_ skill: InstalledSkill, index: SkillIndex) async -> Self {
        if skill.readOnly {
            return Self(skill: skill, status: .managed, detail: skill.isSubskill
                ? L10n.tr("随主 Skill 更新", "Updated with the parent skill")
                : L10n.tr("由所属应用或源目录管理", "Managed by its host or source folder"))
        }
        if skill.source.repository.isEmpty {
            return Self(skill: skill, status: .missing,
                        detail: L10n.tr("在详情中保存 GitHub 来源或从文件夹更新", "Save a GitHub source in Details or update from a folder."))
        }
        do {
            let change = try await SkillUpdater.prepare(skill, source: skill.source, index: index)
            if change.changes.isEmpty {
                return Self(skill: skill, status: .matching, detail: skill.source.repository)
            }
            let changes = change.changes
            let info: String
            if changes.allSatisfy(\.permissionsOnly) {
                info = L10n.tr("仅执行权限不同", "Executable permissions only")
            } else if changes.allSatisfy(\.lineEndingsOnly) {
                info = L10n.tr("仅换行符不同", "Line endings only")
            } else {
                let removed = changes.filter { !$0.new }.count
                info = L10n.tr("\(changes.count) 项差异，含 \(removed) 项移除", "\(changes.count) changes, \(removed) removals")
            }
            let version = skill.manifest.version
            let incoming = change.manifest.version
            let versions = !version.isEmpty && !incoming.isEmpty && version != incoming ? "\(version) → \(incoming) · " : ""
            let origin = skill.recordedSource ? "" : L10n.tr("建议来源 ", "Suggested ")
            return Self(skill: skill, status: .different, review: change,
                        detail: versions + info + " · " + origin + skill.source.repository)
        } catch {
            return Self(skill: skill, status: .failed, detail: error.localizedDescription)
        }
    }

    func apply() async -> Self {
        guard status == .different, let review else { return self }
        do {
            let folder = try await Task.detached(priority: .userInitiated) { try SkillUpdater.apply(review) }.value
            return Self(skill: skill, status: .updated, detail: L10n.tr("已备份原目录", "Original folder backed up"), backup: folder)
        } catch {
            return Self(skill: skill, status: .failed, detail: error.localizedDescription)
        }
    }
}
