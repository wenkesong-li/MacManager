import SwiftUI
import AppKit
import MacCleanKit

/// Grouped results for the Duplicates module. Each set shows the copy we keep
/// (the "original", marked KEPT and with no checkbox — it can never be selected
/// for deletion) above its removable copies, which are pre-checked. The binding
/// only ever holds the URLs of removable copies, so the original is structurally
/// impossible to delete: it isn't in the list the cleaner operates on.
struct DuplicateGroupsList: View {
    let groups: [DuplicateDisplayGroup]
    @Binding var selectedItems: Set<URL>
    // Owned by the parent (DuplicatesView): this view is rebuilt through an
    // AnyView each time a checkbox toggles, which can reset local @State. Keep
    // the expand/collapse set upstream so groups don't fold on every click.
    @Binding var expanded: Set<UUID>
    let reference: URL?
    let actionMode: DuplicatesActionMode
    let keepRule: DuplicateKeepRule
    let onKeep: (DuplicateKeepRule) -> Void

    var body: some View {
        VStack(spacing: 0) {
            banner
            Divider().opacity(0.3)
            List {
                ForEach(groups) { group in
                    let selected = group.duplicates.filter { selectedItems.contains($0.url) }
                    DuplicateGroupHeaderRow(
                        group: group,
                        isExpanded: expanded.contains(group.id),
                        allExtrasSelected: selected.count == group.duplicates.count,
                        selectedBytes: selected.reduce(into: UInt64.zero) { bytes, item in
                            if actionMode == .remove { bytes.addFileBytes(item.size) }
                            else if item.deviceID == group.original.deviceID { bytes.addFileBytes(item.allocatedSize) }
                        },
                        onToggleExpand: { toggleExpand(group.id) },
                        onToggleAll: { toggleAll(group) }
                    )
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)

                    if expanded.contains(group.id) {
                        DuplicateOriginalRow(item: group.original)
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                        ForEach(group.additionalOriginals) { original in
                            DuplicateOriginalRow(item: original)
                                .listRowSeparator(.hidden)
                                .listRowBackground(Color.clear)
                        }

                        ForEach(group.duplicates) { copy in
                            DuplicateCopyRow(
                                item: copy,
                                isSelected: selectedItems.contains(copy.url),
                                onToggle: { toggle(copy.url) },
                                canKeep: group.canChangeOriginal,
                                onKeep: { onKeep(.specific(group: group.id, copy: copy.url)) }
                            )
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                        }
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
    }

    private var banner: some View {
        ToolHeadingLayout(minimumTitleWidth: 210) {
            bannerInfo
            bannerActions
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.green.opacity(0.07))
    }

    private var bannerInfo: some View {
        HStack(spacing: 10) {
            ManagerSymbol("checkmark.shield.fill")
                .foregroundStyle(.green)
                .font(.title2)
            VStack(alignment: .leading, spacing: 2) {
                if let reference {
                    Text(L10n.tr("受保护的原件", "Protected originals"))
                        .font(.system(size: 12, weight: .medium))
                    Text(verbatim: reference.path(percentEncoded: false))
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.middle)
                        .help(reference.path(percentEncoded: false))
                } else {
                    Text(L10n.tr("每组都会保留一个副本，且永远不会被移除。", "One copy of every set is kept and can never be removed.", "В каждой группе сохраняется одна копия — удалить её нельзя."))
                        .font(.system(size: 12, weight: .medium))
                    Text(L10n.tr("展开各组，核对标为“保留”的原件路径。", "Expand each group to check the path of the kept original.", "Разверните группу, чтобы проверить путь оригинала."))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var bannerActions: some View {
        let title = L10n.tr("保留规则", "Keep rule")
        return ToolButtonFlow(spacing: 8, trailing: true) {
            if reference == nil {
                Menu {
                    ruleButton(.newest, L10n.tr("保留最新修改的文件", "Keep the most recently modified file"))
                    ruleButton(.oldest, L10n.tr("保留最早修改的文件", "Keep the least recently modified file"))
                    Divider()
                    ruleButton(.recommended, L10n.tr("恢复默认", "Restore defaults", "По умолчанию"))
                } label: {
                    Label(title, systemImage: "checkmark.shield")
                }
                .menuStyle(.button)
                .buttonStyle(ToolActionStyle(.secondary, compact: true))
                .disabled(!groups.contains(where: \.canChangeOriginal))
            }

            Button(allExpanded ? L10n.tr("全部折叠", "Collapse all", "Свернуть все") : L10n.tr("全部展开", "Expand all", "Развернуть все")) {
                if allExpanded { expanded.removeAll() }
                else { expanded = Set(groups.map(\.id)) }
            }
            .buttonStyle(ToolActionStyle(.secondary, compact: true))
        }
    }

    private func ruleButton(_ rule: DuplicateKeepRule, _ title: String) -> some View {
        Button { onKeep(rule) } label: {
            if keepRule == rule { Label(title, systemImage: "checkmark") }
            else { Text(title) }
        }
    }

    private var allExpanded: Bool {
        !groups.isEmpty && expanded.count == groups.count
    }

    private func toggleExpand(_ id: UUID) {
        withAnimation(.easeInOut(duration: 0.15)) {
            if expanded.contains(id) { expanded.remove(id) }
            else { expanded.insert(id) }
        }
    }

    private func toggle(_ url: URL) {
        if selectedItems.contains(url) { selectedItems.remove(url) }
        else { selectedItems.insert(url) }
    }

    /// Select-all / deselect-all for one set's removable copies. Never touches
    /// the original (it isn't in `duplicates`).
    private func toggleAll(_ group: DuplicateDisplayGroup) {
        let urls = Set(group.duplicates.map(\.url))
        if urls.isSubset(of: selectedItems) { selectedItems.subtract(urls) }
        else { selectedItems.formUnion(urls) }
    }
}

private struct DuplicateGroupHeaderRow: View {
    let group: DuplicateDisplayGroup
    let isExpanded: Bool
    let allExtrasSelected: Bool
    let selectedBytes: UInt64
    let onToggleExpand: () -> Void
    let onToggleAll: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Toggle(isOn: Binding(get: { allExtrasSelected }, set: { _ in onToggleAll() })) {
                EmptyView()
            }
            .toggleStyle(.checkbox)
            .labelsHidden()
            .accessibilityLabel(L10n.tr("选择所有副本", "Select all copies") + " " + group.original.name)

            // Only the checkbox changes the selection. The rest of the
            // header (including the whitespace) expands the group.
            Button(action: onToggleExpand) {
                HStack(spacing: 8) {
                    ManagerSymbol(isExpanded ? "chevron.down" : "chevron.forward")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 18)
                    ManagerSymbol("plus.square.on.square")
                        .foregroundStyle(.secondary)
                    Text(group.original.name)
                        .font(.headline)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 0)
                    Text(L10n.format("\(group.copyCount) 个副本", "\(group.copyCount) copies", "\(group.copyCount) \(L10n.russianPlural(group.copyCount, one: "копия", few: "копии", many: "копий"))"))
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    let size = FileSizeFormatter.format(selectedBytes)
                    Text(L10n.format("可节省 \(size)", "saves \(size)", "можно освободить \(size)"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fontWeight(.medium)
                        .monospacedDigit()
                }
                .padding(.vertical, 9)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .modifier(ToolFeedback(radius: 8, tint: .managerAccent))
            .help(group.original.url.path(percentEncoded: false))
            .accessibilityValue(isExpanded ? L10n.tr("已展开", "Expanded") : L10n.tr("已折叠", "Collapsed"))
            .accessibilityHint(isExpanded ? L10n.tr("折叠", "Collapse") : L10n.tr("展开", "Expand"))
        }
    }
}

private struct DuplicateOriginalRow: View {
    let item: FileItem

    var body: some View {
        HStack(spacing: 10) {
            ManagerSymbol("lock.fill")
                .foregroundStyle(.green)
                .frame(width: 20)

            ManagerSymbol(item.isDirectory ? "folder.fill" : "doc")
                .foregroundStyle(.secondary)
                .frame(width: 20)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(item.name)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(L10n.tr("保留", "KEPT", "ОСТАВЛЕНО"))
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.green)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(.green.opacity(0.15))
                        .clipShape(Capsule())
                }
                Text(item.url.deletingLastPathComponent().path(percentEncoded: false))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.head)
            }

            Spacer()

            DuplicateFileDetails(item: item)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(.green.opacity(0.07), in: RoundedRectangle(cornerRadius: 9))
        .contextMenu {
            Button(L10n.tr("在 Finder 中显示", "Reveal in Finder", "Показать в Finder")) {
                NSWorkspace.shared.activateFileViewerSelecting([item.url])
            }
        }
    }
}

private struct DuplicateCopyRow: View {
    let item: FileItem
    let isSelected: Bool
    let onToggle: () -> Void
    let canKeep: Bool
    let onKeep: () -> Void

    var body: some View {
        let title = L10n.tr("保留此副本", "Keep this copy")
        HStack(spacing: 4) {
            selectionToggle
            if canKeep {
                Button(action: onKeep) {
                    Label(title, managerSymbol: "pin").labelStyle(.iconOnly)
                }
                .buttonStyle(ToolIconStyle(compact: true))
                .help(title)
                .accessibilityLabel(title + " · " + item.name)
            }
        }
        .contextMenu {
            if canKeep { Button(title, action: onKeep) }
            Button(L10n.tr("在 Finder 中显示", "Reveal in Finder", "Показать в Finder")) {
                NSWorkspace.shared.activateFileViewerSelecting([item.url])
            }
        }
    }

    private var selectionToggle: some View {
        Toggle(isOn: Binding(get: { isSelected }, set: { _ in onToggle() })) {
            HStack(spacing: 10) {
                ManagerSymbol(item.isDirectory ? "folder.fill" : "doc.on.doc")
                    .foregroundStyle(.secondary)
                    .frame(width: 20)

                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(item.url.deletingLastPathComponent().path(percentEncoded: false))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.head)
                }

                Spacer()

                DuplicateFileDetails(item: item)
            }
            .padding(.vertical, 4)
        }
        .toggleStyle(ToolRowToggleStyle())
    }
}

private struct DuplicateFileDetails: View {
    let item: FileItem

    var body: some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text(item.formattedSize).font(.system(.caption, design: .monospaced))
            if let date = item.modificationDate {
                let label = L10n.tr("修改时间", "Modified") + " · " + date.displayString(date: .abbreviated, time: .standard)
                Text(date.displayString(date: .numeric, time: .shortened))
                    .font(.caption2.monospacedDigit())
                    .accessibilityLabel(label)
                    .help(label)
            }
        }
        .lineLimit(1)
        .fixedSize(horizontal: true, vertical: false)
        .foregroundStyle(.secondary)
    }
}
