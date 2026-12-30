import MacCleanKit
import SwiftUI

/// Only presentation changes here. The order of DesktopShortcut.all is also
/// the Carbon hot-key registration ID and must not follow the display order.
enum ShortcutCategory: Hashable, Identifiable, Sendable {
    case screenshot, recording, markup, recognition, clips, menu, awake, archives, general, cleanup
    case pages(SidebarSection)

    var id: Self { self }

    static let ordered: [Self] = [
        .screenshot, .recording, .markup, .recognition, .clips, .menu, .awake, .archives, .general, .cleanup
    ] + SidebarSection.allCases.map(Self.pages)

    init(_ action: DesktopShortcut) {
        switch action {
        case .capture, .screen, .window, .captureApp, .direct: self = .screenshot
        case .recordRegion, .recordWindow, .recordScreen, .pauseRecord, .stopRecord: self = .recording
        case .annotate, .editBoard, .pin, .pinBoard: self = .markup
        case .ocr, .translate, .pickColor, .palette: self = .recognition
        case .clips, .skip: self = .clips
        case .menu, .shelf, .focusMenu: self = .menu
        case .awake: self = .awake
        case .compress, .extract: self = .archives
        case .main, .theme, .toolFinder: self = .general
        case .scan, .clean: self = .cleanup
        case .page(let page): self = .pages(page.section)
        }
    }

    var title: String {
        switch self {
        case .screenshot: L10n.tr("截图", "Screenshots")
        case .recording: L10n.tr("录屏", "Recording")
        case .markup: L10n.tr("图片标注与贴图", "Markup & pinning")
        case .recognition:
            DesktopShortcut.textActions.contains(.translate)
                ? L10n.tr("识别、翻译与取色", "OCR, translation & colors")
                : L10n.tr("文字识别与取色", "OCR & colors")
        case .clips: L10n.tr("剪贴板", "Clipboard")
        case .menu: L10n.tr("菜单栏", "Menu bar")
        case .awake: SidebarItem.awake.title
        case .archives: SidebarItem.archives.title
        case .general: L10n.tr("主窗口与主题", "Window & appearance")
        case .cleanup: L10n.tr("扫描与清理", "Scan & clean")
        case .pages(let section):
            L10n.tr("打开页面 · ", "Open page · ") +
                (section == .main ? L10n.tr("主页面", "Main pages") : section.title)
        }
    }

    var icon: String {
        switch self {
        case .screenshot: "camera.viewfinder"
        case .recording: "video"
        case .markup: "pencil.tip"
        case .recognition: "eyedropper"
        case .clips: "doc.on.clipboard"
        case .menu: "menubar.rectangle"
        case .awake: "cup.and.saucer"
        case .archives: "archivebox"
        case .general: "macwindow"
        case .cleanup: "sparkles"
        case .pages(let section): section.items.first?.icon ?? "square.grid.2x2"
        }
    }

    func applies(to page: SidebarItem) -> Bool {
        switch self {
        case .screenshot, .recording, .markup, .recognition: page == .captures
        case .clips: page == .clips
        case .menu: page == .menuBar
        case .awake: page == .awake
        case .archives: page == .archives
        case .general, .cleanup, .pages: false
        }
    }

    static let globalGroups = groups(for: DesktopShortcut.actions.filter { !$0.localOnly })

    static func groups(for actions: [DesktopShortcut]) -> [ShortcutGroup] {
        let lookup = Dictionary(grouping: actions, by: ShortcutCategory.init)
        return ordered.compactMap { category in
            guard let items = lookup[category] else { return nil }
            return ShortcutGroup(category: category, actions: items)
        }
    }
}

struct ShortcutGroup: Identifiable, Sendable {
    let category: ShortcutCategory
    let actions: [DesktopShortcut]
    var id: ShortcutCategory { category }
}

struct ShortcutGroupView: View {
    let group: ShortcutGroup
    var compact = false
    @Binding var expanded: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                expanded.toggle()
            } label: {
                HStack(spacing: 10) {
                    ManagerSymbol(group.category.icon)
                        .foregroundStyle(.indigo)
                        .frame(width: 28, height: 28)
                        .background(.indigo.opacity(0.11), in: RoundedRectangle(cornerRadius: 8))
                    Text(group.category.title).font(.headline)
                        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Text("\(group.actions.count)").monospacedDigit().font(.callout)
                        .foregroundStyle(.secondary)
                    ManagerSymbol(expanded ? "chevron.down" : "chevron.forward")
                        .font(.caption.bold()).foregroundStyle(.secondary).frame(width: 14)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(expanded ? L10n.tr("已展开", "Expanded") : L10n.tr("已折叠", "Collapsed"))
            if expanded {
                ForEach(group.actions) { action in
                    Divider()
                    ShortcutRow(action: action, compact: compact)
                }
            }
        }
    }
}
