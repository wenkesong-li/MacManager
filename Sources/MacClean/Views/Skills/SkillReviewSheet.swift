import SwiftUI
import MacCleanKit

struct SkillText: View {
    @Environment(\.dismiss) private var dismiss
    let name: String
    let text: String

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Text(name).font(.headline)
                Spacer()
                Button(L10n.tr("完成", "Done")) { dismiss() }.buttonStyle(ToolActionStyle(.primary)).keyboardShortcut(.defaultAction)
            }
            ScrollView {
                Text(verbatim: text).font(.body.monospaced()).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(16)
            }.toolSurface()
        }.padding(20).frame(width: 620, height: 480)
    }
}

struct SkillReviewSheet: View {
    @Environment(\.dismiss) private var dismiss
    let review: SkillReview
    var applied: ((URL) -> Void)? = nil
    @State private var confirmed = false
    @State private var busy = false
    @State private var issue = ""
    @State private var comparison: SkillChange?

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            ToolHeadingLayout {
                ToolHeader(item: .skills, subtitle: review.skill.name)
                Button(L10n.tr("对照 SKILL.md", "Compare SKILL.md")) {
                    comparison = SkillChange(path: "SKILL.md", old: true, new: true)
                }.buttonStyle(ToolActionStyle(.secondary))
            }
            Text(verbatim: review.source.map { "GitHub · " + $0.title } ?? review.folder.path)
                .textSelection(.enabled).foregroundStyle(.secondary)
            if !review.manifest.version.isEmpty || !review.skill.manifest.version.isEmpty {
                Text([review.skill.manifest.version, review.manifest.version].map { $0.isEmpty ? "—" : $0 }.joined(separator: "  →  "))
                    .font(.headline.monospacedDigit())
            }
            List(review.changes) { entry in
                if entry.path.hasSuffix("/") {
                    changeRow(entry, canCompare: false)
                } else {
                    Button { comparison = entry } label: { changeRow(entry, canCompare: true) }
                        .buttonStyle(.plain)
                        .modifier(ToolFeedback(radius: 8, tint: .managerAccent))
                }
            }.listStyle(.inset).scrollContentBackground(.hidden).toolSurface()
            Button { NSWorkspace.shared.open(review.folder) } label: {
                Label(L10n.tr("在访达中检查来源文件", "Inspect source files in Finder"), managerSymbol: "folder")
            }.buttonStyle(ToolActionStyle(.secondary, compact: true))
            Text(L10n.tr("更新会备份并替换整个目录，包括本地改动。来源内容可能包含脚本和 AI 指令。需要恢复时，从备份文件夹更新即可。",
                         "This backs up and replaces the entire folder, including local edits. Sources may include scripts and AI instructions. To restore, update from the backup folder."))
                .foregroundStyle(.secondary)
            if applied != nil {
                Toggle(L10n.tr("我已核对文件并信任此来源", "I reviewed the files and trust this source"), isOn: $confirmed)
                    .toggleStyle(ToolRowToggleStyle())
            }
            if !issue.isEmpty { Text(issue).foregroundStyle(.orange).textSelection(.enabled) }
            HStack {
                if busy { TaskSpinner() }
                Spacer()
                Button(applied == nil ? L10n.tr("返回", "Back") : L10n.tr("取消", "Cancel")) { dismiss() }
                    .buttonStyle(ToolActionStyle(.secondary)).keyboardShortcut(.cancelAction)
                if applied != nil {
                    Button(L10n.tr("备份并更新", "Back up and update")) { apply() }
                        .buttonStyle(ToolActionStyle(.primary)).disabled(!confirmed)
                }
            }
        }
        .disabled(busy).interactiveDismissDisabled(busy)
        .padding(22).frame(width: 590, height: 510)
        .sheet(item: $comparison) { entry in
            SkillComparison(review: review, entry: entry)
        }
    }

    private func changeRow(_ entry: SkillChange, canCompare: Bool) -> some View {
        HStack {
            Text(entry.label)
                .foregroundStyle(entry.new ? (entry.old ? Color.primary : Color.green) : Color.red)
                .frame(width: 76, alignment: .leading)
            Text(verbatim: entry.path).lineLimit(1).truncationMode(.middle).help(entry.path)
            Spacer()
            if canCompare {
                Label(L10n.tr("对照", "Compare"), managerSymbol: "rectangle.split.2x1")
                    .font(.callout.weight(.medium)).foregroundStyle(Color.accentColor)
            }
        }
        .frame(minHeight: 30)
        .contentShape(Rectangle())
    }

    private func apply() {
        busy = true
        let current = review
        Task {
            defer { busy = false }
            do {
                let url = try await Task.detached(priority: .userInitiated) { try SkillUpdater.apply(current) }.value
                applied?(url)
                dismiss()
            } catch { issue = error.localizedDescription }
        }
    }
}

private struct SkillComparison: View {
    @Environment(\.dismiss) private var dismiss
    let review: SkillReview
    let entry: SkillChange
    @State private var left: String?
    @State private var right: String?

    var body: some View {
        VStack(spacing: 15) {
            HStack {
                Text(verbatim: entry.path).font(.headline).lineLimit(2).textSelection(.enabled)
                Spacer()
                Button(L10n.tr("完成", "Done")) { dismiss() }.buttonStyle(ToolActionStyle(.primary)).keyboardShortcut(.defaultAction)
            }
            if entry.permissionsOnly {
                Text(L10n.tr("仅执行权限不同，文件内容相同。", "Only executable permissions differ. File contents match."))
            } else if entry.lineEndingsOnly {
                Text(L10n.tr("仅换行格式不同。", "Only line endings differ."))
            }
            HStack(spacing: 14) {
                column(L10n.tr("本机", "Installed"), text: left)
                column(L10n.tr("更新来源", "Source"), text: right)
            }
        }
        .padding(18).frame(width: 735, height: 474)
        .task {
            let file = entry
            let local = review.skill.directory
            let source = review.folder
            (left, right) = await Task.detached(priority: .userInitiated) {
                (Self.read(local, file.path, file.old), Self.read(source, file.path, file.new))
            }.value
        }
    }

    private func column(_ title: String, text: String?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            ScrollView {
                if let text {
                    Text(verbatim: text).font(.callout.monospaced())
                        .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                } else {
                    TaskSpinner().padding(12)
                }
            }
            .frame(maxWidth: .infinity).toolSurface()
        }.frame(maxWidth: .infinity)
    }

    private nonisolated static func read(_ root: URL, _ path: String, _ exists: Bool) -> String {
        guard exists else { return L10n.tr("此处没有该文件。", "No file here.") }
        let url = root.appendingPathComponent(path)
        guard url.resolvingSymlinksInPath().path.hasPrefix(root.resolvingSymlinksInPath().path + "/"),
              let info = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
              info.isRegularFile == true, let size = info.fileSize, size < 500_000,
              let text = try? String(contentsOf: url, encoding: .utf8), !text.contains("\0")
        else { return L10n.tr("文件过大、无法读取或非文本，请在访达中检查。", "Large, unreadable or binary file. Inspect in Finder.") }
        return text
    }
}
