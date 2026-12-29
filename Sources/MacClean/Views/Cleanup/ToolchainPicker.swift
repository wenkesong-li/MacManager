import AppKit
import SwiftUI
import MacCleanKit

/// Selecting a row only builds a review. The explicit write button is the
/// sole call site for applying either a new version or a removal.
struct ToolchainPicker: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var center = ToolchainCenter.shared
    @State private var focusedTool: ToolchainTool
    @State private var search = ""
    @State private var review: ToolchainDraft?
    @State private var warning: String?
    @State private var releaseTool: ToolchainTool?

    init(tool: ToolchainTool?) {
        _focusedTool = State(initialValue: tool ?? .java)
    }

    private enum Category: CaseIterable {
        case languages, data, builds

        var title: String {
            switch self {
            case .languages: L10n.tr("编程语言", "Languages")
            case .data: L10n.tr("数据库客户端", "Database clients")
            case .builds: L10n.tr("构建工具", "Build tools")
            }
        }

        static func group(_ tool: ToolchainTool) -> Self {
            switch tool {
            case .mysql, .redis, .postgres: .data
            case .maven, .gradle: .builds
            default: .languages
            }
        }
    }

    private var busy: Bool { center.saving || center.scanning }
    private var term: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func matches(_ tool: ToolchainTool) -> Bool {
        term.isEmpty || [tool.title, tool.command, tool.rawValue].contains { $0.localizedCaseInsensitiveContains(term) }
    }

    private func versions(_ tool: ToolchainTool) -> [ToolchainCandidate] {
        let all = matches(tool)
        return center.candidates.filter { item in
            item.tool == tool && (all || [item.version, item.source, item.executable.path, tool.title + " " + item.version]
                .contains { $0.localizedCaseInsensitiveContains(term) })
        }
    }

    private var tools: [ToolchainTool] {
        ToolchainTool.allCases.filter { matches($0) || !versions($0).isEmpty }
    }

    var body: some View {
        let visible = tools
        let current = visible.contains(focusedTool) ? focusedTool : visible.first
        VStack(spacing: 12) {
            header
            if let notice = warning ?? center.error ?? (review == nil ? center.message : nil) {
                feedback(notice, error: warning != nil || center.error != nil)
            }
            HStack(alignment: .top, spacing: 12) {
                sidebar(visible, current: current)
                VStack(spacing: 0) {
                    if let review {
                        ToolchainConfirmation(draft: review, review: $review, warning: $warning)
                    } else if let current {
                        inventory(current)
                    } else {
                        emptySearch
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .toolSurface()
            }
            .animation(reduce ? nil : .easeOut(duration: 0.16), value: review != nil)
        }
        .padding(16)
        .frame(width: 736, height: 478)
        .background {
            Color.managerCanvas
            LinearGradient(colors: [Color.managerAccent.opacity(0.10), .clear, Color.managerFill.opacity(0.06)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        .sheet(item: $releaseTool) { ReleasedVersionsView(tool: $0) }
        .interactiveDismissDisabled(center.saving)
        .onAppear { if !busy { center.refresh() } }
        .onChange(of: center.saving) { _, saving in
            if !saving { review = nil }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "terminal").font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white).frame(width: 34, height: 34)
                .background(ManagerTheme.current.actionGradient, in: RoundedRectangle(cornerRadius: 10))
                .accessibilityHidden(true)
            Text(L10n.tr("默认开发环境", "Default tool versions"))
                .font(.system(size: 19, weight: .semibold)).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 4)
            if busy { ProgressView().controlSize(.small) }
            ToolSearchField(L10n.tr("搜索工具、版本或路径", "Tool, version or path"), text: $search)
                .frame(width: 214).disabled(review != nil || center.saving)
            Button {
                warning = nil
                center.refresh()
            } label: {
                Label(L10n.tr("重新扫描", "Rescan"), systemImage: "arrow.clockwise")
            }
            .buttonStyle(ToolActionStyle(.secondary, compact: true))
            .disabled(busy || review != nil)
            Button { dismiss() } label: { Image(systemName: "xmark") }
                .buttonStyle(ToolIconStyle())
                .accessibilityLabel(L10n.tr("关闭", "Close"))
                .help(L10n.tr("关闭", "Close"))
                .disabled(center.saving)
                .keyboardShortcut(review == nil ? .cancelAction : nil)
        }
    }

    private func feedback(_ text: String, error: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: error ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .foregroundStyle(error ? Color.orange : .managerAccent)
            Text(text).font(.callout).textSelection(.enabled).lineLimit(2).help(text)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background((error ? Color.orange : Color.managerAccent).opacity(0.09), in: RoundedRectangle(cornerRadius: 9))
    }

    private func sidebar(_ tools: [ToolchainTool], current: ToolchainTool?) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Category.allCases, id: \.self) { group in
                        let members = tools.filter { Category.group($0) == group }
                        if !members.isEmpty {
                            Text(group.title).font(.caption.weight(.semibold)).foregroundStyle(Color.managerMuted)
                                .padding(.horizontal, 9).padding(.top, 6).padding(.bottom, 2)
                            ForEach(members) { item in
                                toolButton(item, active: current == item).id(item)
                            }
                        }
                    }
                }.padding(8)
            }
            .onChange(of: current, initial: true) { _, tool in
                if let tool { proxy.scrollTo(tool) }
            }
        }
        .frame(width: 177)
        .toolSurface()
        .disabled(center.saving)
    }

    private func toolButton(_ item: ToolchainTool, active: Bool) -> some View {
        let count = versions(item).count
        return Button {
            focusedTool = item
            review = nil
            warning = nil
        } label: {
            HStack(spacing: 6) {
                Text(item.title).lineLimit(1).font(.system(size: 13, weight: active ? .semibold : .medium))
                Spacer(minLength: 0)
                if center.overrides[item] != nil {
                    Image(systemName: "pin.fill").font(.caption).foregroundStyle(Color.managerAccent)
                }
                Text("\(count)").font(.caption.monospacedDigit()).foregroundStyle(Color.managerMuted)
            }
            .foregroundStyle(active ? Color.managerAccent : .primary)
            .padding(.horizontal, 9).frame(height: 27)
            .background(Color.managerAccent.opacity(active ? 0.12 : 0), in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).modifier(ToolFeedback(radius: 8, tint: .managerAccent))
        .accessibilityLabel(item.title)
        .accessibilityValue(L10n.tr("\(count) 个版本", "\(count) versions"))
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    static func note(_ tool: ToolchainTool) -> String {
        if tool == .mysql {
            return L10n.tr("只切换新终端的 MySQL 客户端，数据库服务与数据目录保持不变。",
                           "Changes only the MySQL client in new terminals. The server and data directory stay unchanged.")
        }
        return L10n.tr("新开的终端将使用此设置，现有终端和运行中的服务保持不变。",
                       "Applies to new terminals. Existing shells and running services are unaffected.")
    }

    private func inventory(_ tool: ToolchainTool) -> some View {
        let rows = versions(tool)
        let saved = center.overrides[tool]
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(tool.title).font(.title3.bold())
                Text(tool.command).font(.system(.callout, design: .monospaced)).foregroundStyle(Color.managerMuted)
                Spacer()
                ReleasedVersionsButton(tool: tool, selection: $releaseTool)
                if saved != nil {
                    Button(L10n.tr("取消管理…", "Stop managing…")) { prepare(tool, nil) }
                        .buttonStyle(ToolActionStyle(.secondary, compact: true))
                        .disabled(busy || !center.canEdit)
                }
            }.padding(.horizontal, 14).padding(.top, 13)
            Text(Self.note(tool)).font(.callout).foregroundStyle(Color.managerMuted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 14).padding(.vertical, 9)
            Divider()
            if center.scanning && rows.isEmpty {
                ProgressView(L10n.tr("正在识别本机版本…", "Finding local versions…"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        if let saved, !FileManager.default.isExecutableFile(atPath: saved.executable.path) {
                            feedback(L10n.tr("已配置的路径失效，请另选版本或取消管理。", "Configured executable missing. Choose another version or stop managing.")
                                     + "\n" + saved.executable.path, error: true)
                        }
                        if rows.isEmpty {
                            if !matches(tool) { emptySearch }
                            else {
                                Label(L10n.tr("未检测到可用版本", "No versions detected"), systemImage: "folder.badge.questionmark")
                                    .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 36)
                            }
                        }
                        ForEach(rows) { entry in
                            versionRow(entry, managed: saved?.id == entry.id,
                                       suggested: saved == nil && center.suggested[tool]?.id == entry.id)
                        }
                    }.padding(9)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity).id(tool)
            }
            Divider()
            Text(center.scanning ? L10n.tr("正在识别本机版本…", "Finding local versions…")
                 : center.canEdit ? L10n.tr("选择版本后可预览配置，确认后才会写入。", "Choose a version to preview changes before writing.")
                                  : L10n.tr("配置暂不可写，请检查文件后重新扫描。", "Check the configuration file and rescan to enable editing."))
                .font(.callout).foregroundStyle(Color.managerMuted).padding(12)
        }
    }

    private var emptySearch: some View {
        VStack(spacing: 12) {
            Label(L10n.tr("没有匹配的版本", "No matching versions"), systemImage: "magnifyingglass")
            Button(L10n.tr("清除搜索", "Clear search")) { search = "" }
                .buttonStyle(ToolActionStyle(.secondary, compact: true))
        }.frame(maxWidth: .infinity).padding(.vertical, 24)
    }

    private func versionRow(_ entry: ToolchainCandidate, managed: Bool, suggested: Bool) -> some View {
        let label = entry.tool.title + " " + entry.version
        let path = entry.executable.path
        let badge = managed ? L10n.tr("已配置", "Configured") : suggested ? L10n.tr("推断默认", "Likely default") : ""
        return HStack(spacing: 6) {
            Button { prepare(entry.tool, entry) } label: {
                HStack(spacing: 10) {
                    Image(systemName: managed ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(managed ? Color.managerAccent : .managerMuted)
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 7) {
                            Text(entry.version).font(.headline.monospacedDigit()).layoutPriority(1)
                            Text(entry.source).font(.caption).foregroundStyle(Color.managerMuted)
                            if !badge.isEmpty {
                                Text(badge).font(.caption.weight(.medium)).foregroundStyle(Color.managerAccent)
                            }
                        }
                        Text(path).font(.caption).foregroundStyle(Color.managerMuted).truncationMode(.middle)
                    }
                    .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 9).padding(.vertical, 10)
                .background(Color.managerAccent.opacity(managed ? 0.09 : 0), in: RoundedRectangle(cornerRadius: 10))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).modifier(ToolFeedback(radius: 10, tint: .managerAccent))
            .disabled(busy || !center.canEdit)
            .help(path).accessibilityLabel(label).accessibilityValue([entry.source, badge, path].joined(separator: " "))
            .accessibilityAddTraits(managed ? .isSelected : [])
            Button { NSWorkspace.shared.activateFileViewerSelecting([entry.executable]) } label: {
                Image(systemName: "folder")
            }
            .buttonStyle(ToolIconStyle(compact: true))
            .help(L10n.tr("在访达中显示", "Reveal in Finder"))
            .accessibilityLabel(label + " · " + L10n.tr("在访达中显示", "Reveal in Finder"))
        }
    }

    private func prepare(_ tool: ToolchainTool, _ item: ToolchainCandidate?) {
        guard center.canEdit, !busy else { return }
        warning = nil
        review = ToolchainDraft(tool: tool, selection: item)
    }
}

@MainActor
struct ToolchainDraft {
    let tool: ToolchainTool
    let selection: ToolchainCandidate?
    let previous: ToolchainCandidate?
    let profile: URL
    let content: String

    init(tool: ToolchainTool, selection: ToolchainCandidate?) {
        let center = ToolchainCenter.shared
        self.tool = tool
        self.selection = selection
        previous = center.overrides[tool]
        profile = center.profile
        content = center.preview(tool, selection: selection)
    }
}

/// All switch entry points review and revalidate the same configuration snapshot.
struct ToolchainConfirmation: View {
    let draft: ToolchainDraft
    @Binding var review: ToolchainDraft?
    @Binding var warning: String?
    private let center = ToolchainCenter.shared
    private var busy: Bool { center.saving || center.scanning }

    var body: some View {
        let removing = draft.selection == nil
        return VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text(removing ? L10n.tr("取消管理", "Stop managing") + " " + draft.tool.title
                                  : L10n.tr("配置预览", "Configuration preview"))
                        .font(.title3.bold()).accessibilityAddTraits(.isHeader)
                    HStack(spacing: 8) {
                        Text(draft.tool.title).fontWeight(.semibold)
                        Text(draft.previous?.version ?? L10n.tr("跟随终端", "Shell default"))
                        Image(systemName: "arrow.right").foregroundStyle(Color.managerMuted)
                        Text(draft.selection?.version ?? L10n.tr("跟随终端", "Shell default"))
                            .foregroundStyle(Color.managerAccent).fontWeight(.semibold)
                    }
                    if let target = draft.selection {
                        Text(target.executable.path).font(.callout).textSelection(.enabled)
                    } else {
                        Text(L10n.tr("移除此工具的默认设置，恢复终端原有的版本选择规则。已安装的版本都会保留。",
                                     "Remove this override and restore the shell’s selection rules. Installed versions are kept."))
                    }
                    Text(ToolchainPicker.note(draft.tool)).font(.callout).foregroundStyle(Color.managerMuted)
                    Divider()
                    Label(L10n.tr("配置文件", "Configuration file"), systemImage: "doc.text")
                        .font(.callout.weight(.medium))
                    Text(draft.profile.path).font(.callout).textSelection(.enabled)
                    Text(removing ? L10n.tr("将移除以下配置", "Settings to remove")
                                  : L10n.tr("将写入以下配置", "Settings to write"))
                        .font(.callout.weight(.medium))
                    Text(draft.content).font(.system(.callout, design: .monospaced))
                        .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10).background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 9))
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(14)
            }
            Divider()
            HStack {
                Button(L10n.tr("返回选择", "Back")) { review = nil; warning = nil }
                    .buttonStyle(ToolActionStyle(.secondary)).keyboardShortcut(.cancelAction)
                Spacer()
                Button(removing ? L10n.tr("确认取消管理", "Stop managing") : L10n.tr("写入配置", "Write configuration")) {
                    commit(draft)
                }.buttonStyle(ToolActionStyle(.primary)).disabled(!center.canEdit)
                    .accessibilityIdentifier("versions.writeConfiguration")
            }.padding(12).disabled(busy)
        }
    }

    private func commit(_ draft: ToolchainDraft) {
        guard center.canEdit, !busy else { return }
        guard draft.previous == center.overrides[draft.tool], draft.profile == center.profile,
              draft.content == center.preview(draft.tool, selection: draft.selection) else {
            warning = L10n.tr("配置已变化，请重新选择并核对。", "Configuration changed. Select and review again.")
            review = nil
            return
        }
        if let item = draft.selection,
           !center.candidates.contains(item) || !FileManager.default.isExecutableFile(atPath: item.executable.path) {
            warning = L10n.tr("所选版本已不可用，请重新扫描。", "This version is no longer available. Rescan to continue.")
            review = nil
            return
        }
        warning = nil
        center.apply(draft.tool, selection: draft.selection)
        if !center.saving {
            warning = center.error ?? center.message
            review = nil
        }
    }
}
