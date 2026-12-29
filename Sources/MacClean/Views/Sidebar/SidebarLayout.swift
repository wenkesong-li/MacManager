import Foundation
import MacCleanKit

/// Persist slugs, never the translated title or the enum ordinal. Every route
/// has exactly one slot, even when it is only accessible through its parent.
struct SidebarLayout: RawRepresentable, Equatable {
    enum Group: String, CaseIterable, Identifiable {
        case top, system, utilities, apps
        var id: String { rawValue }
        var title: String {
            switch self {
            case .top: L10n.tr("工作台", "Workspace")
            case .utilities: L10n.tr("日常工具", "Everyday tools")
            case .system: L10n.tr("系统管理", "System management")
            case .apps: L10n.tr("文件处理", "Files")
            }
        }
        init(for item: SidebarItem) {
            switch item.sidebarParent {
            case .smartScan, .diskHogs: self = .top
            case .captures, .clips, .menuBar, .awake, .imageViewer: self = .utilities
            case .archives, .finderActions, .fileBrowser, .spaceLens: self = .apps
            default: self = .system
            }
        }
    }

    private struct Saved: Codable {
        let revision: Int?
        let groups: [String]
        let rows: [String: [String]]
        let hidden: [String]
        let folded: [String]
    }

    private(set) var groups = Group.allCases
    private var rows: [Group: [SidebarItem]] = [:]
    private(set) var hidden: Set<SidebarItem> = []
    private(set) var folded: Set<Group> = []

    init() {
        let preferred: [SidebarItem] = [
            .smartScan, .diskHogs, .systemJunk, .uninstaller, .privacy, .optimization,
            .captures, .imageViewer, .clips, .menuBar, .awake, .spaceLens, .archives, .fileBrowser, .finderActions
        ]
        let remaining = SidebarSection.allCases.flatMap(\.items).filter { !preferred.contains($0) }
        for parent in preferred + remaining {
            rows[Group(for: parent), default: []] += parent.sidebarPages
            hidden.formUnion(parent.sidebarPages.dropFirst())
        }
    }

    init?(rawValue: String) {
        self.init()
        guard let saved = try? JSONDecoder().decode(Saved.self, from: Data(rawValue.utf8)) else { return }
        var used = Set<Group>()
        groups = (saved.groups.compactMap(Group.init(rawValue:)) + Group.allCases).filter { used.insert($0).inserted }
        var seen: Set<SidebarItem> = [.settings]
        for group in groups {
            rows[group] = (saved.rows[group.rawValue] ?? []).compactMap(SidebarItem.init(deepLinkID:))
                .filter { seen.insert($0).inserted }
        }
        hidden = Set(saved.hidden.compactMap(SidebarItem.init(deepLinkID:))).intersection(seen)
        hidden.remove(.settings)
        folded = Set(saved.folded.compactMap(Group.init(rawValue:)))
        // Earlier layouts included Extensions by default. Collapse only the
        // untouched pair, preserving moved shortcuts or a hidden Applications row.
        if saved.revision == nil, !hidden.contains(.uninstaller), hidden.contains(.browserExtensions),
           let apps = rows[.apps], let index = apps.firstIndex(of: .extensions),
           index > 0, apps[index - 1] == .updater,
           apps.indices.contains(index + 1), apps[index + 1] == .browserExtensions {
            hidden.insert(.extensions)
        }
        // Pick up new tools on upgrade without resurrecting deliberately hidden ones.
        for page in SidebarItem.allCases where !seen.contains(page) {
            if page == .imageViewer, let index = rows[.utilities]?.firstIndex(of: .captures) {
                rows[.utilities]?.insert(page, at: index + 1)
            } else {
                rows[Group(for: page), default: []].append(page)
            }
            if page != page.sidebarParent { hidden.insert(page) }
        }
    }

    var rawValue: String {
        let value = Saved(revision: 3, groups: groups.map(\.rawValue),
                          rows: Dictionary(uniqueKeysWithValues: groups.map { ($0.rawValue, all(in: $0).map(\.deepLinkID)) }),
                          hidden: hidden.map(\.deepLinkID).sorted(), folded: folded.map(\.rawValue).sorted())
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(value) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    func all(in group: Group) -> [SidebarItem] { rows[group] ?? [] }
    func visible(in group: Group) -> [SidebarItem] { all(in: group).filter { !hidden.contains($0) } }
    func group(of page: SidebarItem) -> Group? { groups.first { all(in: $0).contains(page) } }

    mutating func toggleVisibility(_ page: SidebarItem) {
        guard let group = group(of: page) else { return }
        if !hidden.insert(page).inserted {
            hidden.remove(page)
            folded.remove(group)
        }
    }

    mutating func toggleFold(_ group: Group) {
        if !folded.insert(group).inserted { folded.remove(group) }
    }

    mutating func move(_ page: SidebarItem, to group: Group, relativeTo anchor: SidebarItem? = nil, after: Bool = false) {
        guard page != anchor, let from = self.group(of: page) else { return }
        if let anchor, self.group(of: anchor) != group { return }
        rows[from]?.removeAll { $0 == page }
        let position = anchor.flatMap { all(in: group).firstIndex(of: $0) }.map { $0 + (after ? 1 : 0) }
        rows[group, default: []].insert(page, at: position ?? 0)
        hidden.remove(page)
        folded.remove(group)
    }

    mutating func moveGroup(_ source: Group, to destination: Group) {
        guard source != destination, let index = groups.firstIndex(of: destination) else { return }
        groups.removeAll { $0 == source }
        groups.insert(source, at: index)
    }
}
