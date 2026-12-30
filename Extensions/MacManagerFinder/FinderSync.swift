import AppKit
import FinderSync

@objc(MacManagerFinder)
final class MacManagerFinder: FIFinderSync {
    private var commands = [Int: String]()
    private var container = false

    // Finder runs separately from the app and may outlive a system language
    // change. Resolve a single language for all built-in actions in this menu.
    private static func menuLanguage() -> Bundle {
        let locales = Set(Bundle.main.localizations)
        let preference = try? String(contentsOf: FinderMenuMessage.language, encoding: .utf8)
        if let preference, locales.contains(preference),
           let url = Bundle.main.url(forResource: preference, withExtension: "lproj"),
           let language = Bundle(url: url) { return language }
        for identifier in Locale.preferredLanguages {
            let tags = identifier.lowercased().split { $0 == "-" || $0 == "_" }
            guard let first = tags.first else { continue }
            let locale: String
            switch first {
            case "zh":
                let parts = tags.dropFirst().prefix { $0.count > 1 }
                let traditional = parts.contains("hant") || (!parts.contains("hans") &&
                    parts.contains { ["tw", "hk", "mo"].contains($0) })
                locale = traditional ? "zh-Hant" : "zh-Hans"
            case "pt": locale = "pt-BR"
            case "prs", "pes": locale = "fa"
            case "in": locale = "id"
            default: locale = String(first)
            }
            if locales.contains(locale),
               let url = Bundle.main.url(forResource: locale, withExtension: "lproj"),
               let language = Bundle(url: url) { return language }
        }
        return .main
    }

    private static let symbols = [
        "browse": "columns-2", "manage": "settings-2", "archive": "archive",
        "paths": "link", "names": "copy", "basename": "text-cursor-input",
        "quotedPaths": "square-terminal", "terminal": "terminal",
        "text": "file-plus-2", "markdown": "file-text", "csv": "table-2",
        "json": "braces", "template": "file-plus-2", "open": "app-window"
    ]

    // Resource names come exclusively from the built-in map. Never interpret
    // action IDs, application names or template names as paths in this bundle.
    private var images = [String: NSImage]()
    private func image(_ name: String, fallback: String) -> NSImage? {
        if let cached = images[name] { return cached }
        guard let url = Bundle.main.url(forResource: name, withExtension: "svg"),
              let icon = NSImage(contentsOf: url) else {
            return NSImage(systemSymbolName: fallback, accessibilityDescription: nil)
        }
        icon.size = NSSize(width: 17, height: 17)
        icon.isTemplate = true
        images[name] = icon
        return icon
    }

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
        root.image = image("mark", fallback: "m.circle")
        menu.addItem(root)
        let actions = NSMenu(title: root.title)
        root.submenu = actions
        commands.removeAll()
        let language = Self.menuLanguage()
        func add(_ id: String, _ fallback: String, _ icon: String, name: String? = nil) {
            let key = String(id.prefix { $0 != "." })
            let title = FinderMenuMessage.title(for: key, name: name, in: language) ?? fallback
            let item = NSMenuItem(title: title, action: #selector(runAction(_:)), keyEquivalent: "")
            item.target = self
            item.tag = commands.count + 1
            commands[item.tag] = id
            item.image = image(Self.symbols[key] ?? "app-window", fallback: icon)
            actions.addItem(item)
        }
        add("browse", "Open in File Browser", "rectangle.split.2x1")
        if let data = try? Data(contentsOf: FinderMenuMessage.configuration),
           let entries = try? JSONDecoder().decode([FinderMenuMessage.Action].self, from: data) {
            for create in [true, false] where !create || folder {
                let group = entries.filter { $0.folderOnly == create }
                if !group.isEmpty { actions.addItem(.separator()) }
                for entry in group { add(entry.id, entry.title, entry.icon, name: entry.displayName) }
            }
        }
        actions.addItem(.separator())
        add("manage", "Manage Actions…", "slider.horizontal.3")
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
