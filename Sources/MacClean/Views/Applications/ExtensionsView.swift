import AppKit
import SwiftUI
import MacCleanKit

struct ExtensionsView: View {
    @Environment(AppState.self) private var appState
    @State private var query = ""
    @State private var category: ManagedExtensionKind?
    @State private var items: [ManagedExtension] = []
    @State private var isLoading = true
    @State private var isRemoving = false
    @State private var pendingRemove: ManagedExtension?
    @State private var errorMessage: String?
    private let client = ManagedExtensionsClient.live()

    private var matches: [ManagedExtension] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return items.filter { item in
            guard category == nil || item.kind == category else { return false }
            return term.isEmpty || [item.name, subtitle(for: item), item.path.path(percentEncoded: false)]
                .contains { $0.localizedCaseInsensitiveContains(term) }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                ToolHeader(item: .extensions, subtitle: L10n.tr("管理偏好设置面板、Internet 插件和旧版 Safari 扩展", "Manage preference panes, Internet plug-ins and legacy Safari extensions", "Панели настроек, интернет-плагины и устаревшие расширения Safari"))
                Spacer()
                Button {
                    Task { await reload() }
                } label: {
                    Label(L10n.tr("刷新", "Refresh", "Обновить"), managerSymbol: "arrow.clockwise")
                }
                .buttonStyle(ToolActionStyle(.secondary))
                .disabled(isLoading || isRemoving)
                .help(L10n.tr("重新读取扩展列表", "Reload the extension list", "Заново прочитать список расширений"))
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)

            VStack(spacing: 0) {
                if isLoading {
                    VStack(spacing: 12) {
                        Spacer()
                        ProgressView()
                            .controlSize(.large)
                            .tint(Color.managerAccent)
                        Text(L10n.tr("正在查找扩展…", "Looking for extensions…", "Поиск расширений…"))
                            .font(.system(size: 13))
                            .foregroundStyle(Color.managerMuted)
                        Spacer()
                    }
                    // Fill the card like the list does; otherwise the container
                    // shrinks to the text width instead of the fixed page width.
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if items.isEmpty {
                    VStack(spacing: 16) {
                        ToolGlyph(item: .extensions, size: 64)
                        Text(L10n.tr(
                            "未找到第三方插件、偏好设置面板或旧版 Safari 扩展。",
                            "No third-party plug-ins, preference panes or legacy Safari extensions found.",
                            "Плагины, панели настроек и устаревшие расширения Safari не найдены."
                        ))
                        .font(.headline).foregroundStyle(Color.managerMuted)
                        .multilineTextAlignment(.center)
                    }
                    .padding(24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    let rows = matches
                    CatalogSearch(query: $query,
                                  placeholder: L10n.tr("搜索扩展、标识符或路径", "Search extensions, IDs or paths"),
                                  visible: rows.count, total: items.count) {
                        Picker(L10n.tr("扩展类别", "Extension type"), selection: $category) {
                            Text(L10n.tr("全部类别", "All types")).tag(nil as ManagedExtensionKind?)
                            ForEach(ManagedExtensionKind.allCases, id: \.self) { kind in
                                Text(title(for: kind)).tag(Optional(kind))
                            }
                        }
                        .pickerStyle(.menu).labelsHidden().frame(width: 150)
                    }
                    .disabled(isRemoving)
                    if isRemoving { ProgressView().progressViewStyle(.linear) }
                    if rows.isEmpty { CatalogNoMatches { query = ""; category = nil } }
                    else { list(rows) }
                }
            }
            .toolSurface()
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
        .task { await reload() }
        .respondsToModuleShortcuts(
            onScan: { Task { await reload() } },
            canScan: !isLoading && !isRemoving
        )
        .alert(
            L10n.tr("移到废纸篓？", "Move to Trash?", "Переместить в Корзину?"),
            isPresented: Binding(
                get: { pendingRemove != nil },
                set: { if !$0 { pendingRemove = nil } }
            ),
            presenting: pendingRemove
        ) { item in
            Button(L10n.tr("取消", "Cancel", "Отмена"), role: .cancel) { pendingRemove = nil }
            Button(L10n.tr("移到废纸篓", "Move to Trash", "Переместить в Корзину"), role: .destructive) {
                let captured = item
                pendingRemove = nil
                Task { await remove(captured) }
            }
        } message: { item in
            Text(L10n.format(
                "\(item.name) 将被移到废纸篓。如有需要，你可以从废纸篓恢复。",
                "\(item.name) will be moved to the Trash. You can restore it from the Trash if needed.",
                "«\(item.name)» будет перемещено в Корзину. При необходимости его можно восстановить."
            ))
        }
        .alert(
            L10n.tr("扩展", "Extensions", "Расширения"),
            isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )
        ) {
            Button(L10n.tr("好", "OK"), role: .cancel) { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func title(for kind: ManagedExtensionKind) -> String {
        switch kind {
        case .preferencePane: L10n.tr("偏好设置面板", "Preference Panes", "Панели настроек")
        case .internetPlugin: L10n.tr("Internet 插件", "Internet Plug-Ins", "Интернет-плагины")
        case .safariExtension: L10n.tr("旧版 Safari 扩展", "Legacy Safari extensions", "Устаревшие расширения Safari")
        }
    }

    private func list(_ items: [ManagedExtension]) -> some View {
        let groups = Dictionary(grouping: items, by: \.kind)
        return List {
            ForEach(ManagedExtensionKind.allCases, id: \.self) { kind in
                if let rows = groups[kind] {
                    Section {
                        ForEach(rows) { item in
                            row(item)
                        }
                    } header: {
                        HStack {
                            Text(title(for: kind)).font(.headline)
                            Text(rows.count, format: .number).monospacedDigit()
                                .foregroundStyle(Color.managerAccent)
                        }
                    }
                }
            }
        }
        .listStyle(.inset)
        .scrollContentBackground(.hidden)
    }

    private func row(_ item: ManagedExtension) -> some View {
        HStack(spacing: 10) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: item.path.path(percentEncoded: false)))
                .resizable()
                .frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(item.name)
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(2).truncationMode(.middle).help(item.name)
                    if item.election == .enabled {
                        Text(L10n.tr("已启用", "On", "Вкл."))
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Color.managerMuted)
                    } else if item.election == .disabled {
                        Text(L10n.tr("已停用", "Off", "Выкл."))
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Color.managerMuted)
                    }
                }
                Text(subtitle(for: item))
                    .font(.callout)
                    .foregroundStyle(Color.managerMuted)
                    .truncationMode(.middle)
                    .lineLimit(1)
                Text((item.path.path(percentEncoded: false) as NSString).abbreviatingWithTildeInPath)
                    .lineLimit(1).truncationMode(.middle).foregroundStyle(Color.managerMuted).font(.caption)
                    .help(item.path.path(percentEncoded: false)).textSelection(.enabled)
            }
            Spacer(minLength: 0)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { actions(for: item) }.fixedSize()
                VStack(alignment: .trailing, spacing: 6) { actions(for: item) }
            }
        }
        .padding(.vertical, 6)
    }

    @ViewBuilder
    private func actions(for item: ManagedExtension) -> some View {
        let action = client.removal(for: item)
        let reveal = L10n.tr("在访达中显示", "Reveal in Finder", "Показать в Finder")
        Button {
            client.revealInFinder(item.path)
        } label: {
            Label(reveal, managerSymbol: "folder").labelStyle(.iconOnly)
        }
        .buttonStyle(ToolIconStyle())
        .help(reveal)
        if action == .trash {
            Button(L10n.tr("移除", "Remove", "Удалить")) {
                pendingRemove = item
            }
            .buttonStyle(ToolActionStyle(.destructive, compact: true))
            .disabled(isRemoving)
        } else {
            Label(L10n.tr("只读", "Read only"), managerSymbol: "lock")
                .font(.caption).foregroundStyle(Color.managerMuted)
                .fixedSize()
        }
    }

    private func subtitle(for item: ManagedExtension) -> String {
        let location = item.domain == .user
            ? L10n.tr("用户", "User", "Пользователь")
            : L10n.tr("这台 Mac", "This Mac", "Этот Mac")
        if !item.bundleIdentifier.isEmpty {
            return "\(location) · \(item.bundleIdentifier)"
        }
        return location
    }

    private func reload() async {
        isLoading = true
        items = await client.load(.standalone)
        isLoading = false
    }

    private func remove(_ item: ManagedExtension) async {
        guard !isRemoving else { return }
        isRemoving = true
        let urls = client.trashURLs(from: [item])
        guard !urls.isEmpty else {
            errorMessage = L10n.tr(
                "出于安全考虑，已拒绝移除此项目。",
                "This item was refused for safety reasons.",
                "Удаление этого объекта отклонено из соображений безопасности."
            )
            isRemoving = false
            return
        }
        let fileItems = urls.map { url in
            FileItem(
                url: url,
                name: url.lastPathComponent,
                size: 0,
                allocatedSize: 0,
                isDirectory: true,
                isPackage: true
            )
        }
        let result = await CleanActions.executeUserClean(
            items: fileItems,
            selectedItems: Set(urls),
            engine: appState.cleaningEngine
        )
        if !result.errors.isEmpty {
            errorMessage = L10n.format(
                "无法将 \(item.name) 移到废纸篓。",
                "Couldn't move \(item.name) to the Trash.",
                "Не удалось переместить «\(item.name)» в Корзину."
            )
        }
        if result.removedCount > 0 { appState.localTrashRevision &+= 1 }
        await reload()
        isRemoving = false
    }
}
