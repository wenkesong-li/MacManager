import AppKit
import FinderSync

@objc(MacManagerFinder)
final class MacManagerFinder: FIFinderSync {
    private var commands = [Int: String]()
    private var container = false
    private let chinese = Locale.preferredLanguages.first?.hasPrefix("zh") == true

    override init() {
        super.init()
        FIFinderSyncController.default().directoryURLs = [URL(fileURLWithPath: "/", isDirectory: true)]
    }

    override func menu(for menuKind: FIMenuKind) -> NSMenu? {
        let controller = FIFinderSyncController.default()
        switch menuKind {
        case .contextualMenuForContainer: container = true
        case .contextualMenuForItems, .contextualMenuForSidebar: container = false
        default: return nil
        }
        let selected = controller.selectedItemURLs() ?? []
        let folder = container || (selected.count == 1 && selected[0].hasDirectoryPath)
        let menu = NSMenu()
        let root = NSMenuItem(title: "Mac Manager", action: nil, keyEquivalent: "")
        root.image = NSImage(systemSymbolName: "rectangle.split.2x1", accessibilityDescription: nil)
        menu.addItem(root)
        let actions = NSMenu(title: root.title)
        root.submenu = actions
        commands.removeAll()
        func add(_ id: String, _ title: String, _ icon: String) {
            let item = NSMenuItem(title: title, action: #selector(runAction(_:)), keyEquivalent: "")
            item.target = self
            item.tag = commands.count + 1
            commands[item.tag] = id
            item.image = NSImage(systemSymbolName: icon, accessibilityDescription: nil)
            actions.addItem(item)
        }
        add("browse", chinese ? "在访达增强中打开" : "Open in File Browser", "rectangle.split.2x1")
        if let data = try? Data(contentsOf: FinderMenuMessage.configuration),
           let entries = try? JSONDecoder().decode([FinderMenuMessage.Action].self, from: data) {
            for create in [true, false] where !create || folder {
                let group = entries.filter { $0.folderOnly == create }
                if !group.isEmpty { actions.addItem(.separator()) }
                for entry in group { add(entry.id, entry.title, entry.icon) }
            }
        }
        actions.addItem(.separator())
        add("manage", chinese ? "右键管理…" : "Manage Actions…", "gearshape")
        return menu
    }

    @objc private func runAction(_ sender: NSMenuItem) {
        guard let id = commands[sender.tag] else { return }
        if id == "manage" {
            openHost("macmanager://module/finder-actions", activate: true)
            return
        }
        let controller = FIFinderSyncController.default()
        var urls = container ? [] : (controller.selectedItemURLs() ?? [])
        if urls.isEmpty, let target = controller.targetedURL() { urls = [target] }
        guard !urls.isEmpty, urls.allSatisfy(\.isFileURL) else { NSSound.beep(); return }
        let token = UUID()
        let file = FinderMenuMessage.request(token)
        let request = FinderMenuMessage.Request(action: id, paths: urls.map(\.path), created: Date())
        do {
            let data = try JSONEncoder().encode(request)
            guard data.count <= FinderMenuMessage.sizeLimit else { throw CocoaError(.fileReadTooLarge) }
            try data.write(to: file, options: .withoutOverwriting)
            openHost("macmanager://finder/" + token.uuidString, activate: false)
            DispatchQueue.main.asyncAfter(deadline: .now() + 90) { try? FileManager.default.removeItem(at: file) }
        } catch {
            NSSound.beep()
            openHost("macmanager://module/finder-actions", activate: true)
        }
    }

    private func openHost(_ link: String, activate: Bool) {
        let host = Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        guard let url = URL(string: link), host.pathExtension == "app" else { return }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = activate
        config.addsToRecentItems = false
        config.allowsRunningApplicationSubstitution = false
        NSWorkspace.shared.open([url], withApplicationAt: host, configuration: config) { _, error in
            if error != nil { DispatchQueue.main.async { NSSound.beep() } }
        }
    }
}
