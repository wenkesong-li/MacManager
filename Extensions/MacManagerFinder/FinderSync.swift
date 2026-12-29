import AppKit
import FinderSync

@objc(MacManagerFinder)
final class MacManagerFinder: FIFinderSync {
    private var commands = [Int: String]()
    private var container = false

    // Finder runs this extension separately. Read its current preference order
    // for each new menu rather than caching the language for Finder's lifetime.
    private static var labels: (browse: String, manage: String) {
        let english = ("Open in File Browser", "Manage Actions…")
        for identifier in Locale.preferredLanguages {
            let parts = identifier.lowercased().split { $0 == "-" || $0 == "_" }
            switch parts.first {
            case "en": return english
            case "zh":
                let tags = parts.dropFirst().prefix { $0.count > 1 }
                if tags.contains("hant") || (!tags.contains("hans") && tags.contains(where: { ["tw", "hk", "mo"].contains($0) })) {
                    return ("在 Finder 增強工具中打開", "管理右鍵選單…")
                }
                return ("在访达增强中打开", "右键管理…")
            case "de": return ("Im Dateibrowser öffnen", "Aktionen verwalten…")
            case "es": return ("Abrir en el explorador de archivos", "Gestionar acciones…")
            case "pt": return ("Abrir no navegador de arquivos", "Gerenciar ações…")
            case "ko": return ("파일 브라우저에서 열기", "동작 관리…")
            case "fr": return ("Ouvrir dans le navigateur de fichiers", "Gérer les actions…")
            case "it": return ("Apri nel browser dei file", "Gestisci azioni…")
            case "ja": return ("ファイルブラウザで開く", "アクションを管理…")
            case "ru": return ("Открыть в файловом менеджере", "Управление действиями…")
            case "tr": return ("Dosya tarayıcısında aç", "Eylemleri yönet…")
            case "fa", "prs", "pes": return ("باز کردن در مرورگر فایل", "مدیریت کنش‌ها…")
            case "nl": return ("Open in bestandsbrowser", "Beheer acties…")
            case "sv": return ("Öppna i filbläddraren", "Hantera åtgärder…")
            case "pl": return ("Otwórz w przeglądarce plików", "Zarządzaj czynnościami…")
            case "ar": return ("فتح في متصفح الملفات", "إدارة الإجراءات…")
            case "hi": return ("फ़ाइल ब्राउज़र में खोलें", "कार्रवाइयाँ प्रबंधित करें…")
            case "th": return ("เปิดในหน้าต่างเลือกดูไฟล์", "จัดการการทำงาน…")
            case "vi": return ("Mở trong trình duyệt tệp", "Quản lý tác vụ…")
            case "id", "in": return ("Buka di penelusur file", "Kelola tindakan…")
            default: continue
            }
        }
        return english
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
        let labels = Self.labels
        add("browse", labels.browse, "rectangle.split.2x1")
        if let data = try? Data(contentsOf: FinderMenuMessage.configuration),
           let entries = try? JSONDecoder().decode([FinderMenuMessage.Action].self, from: data) {
            for create in [true, false] where !create || folder {
                let group = entries.filter { $0.folderOnly == create }
                if !group.isEmpty { actions.addItem(.separator()) }
                for entry in group { add(entry.id, entry.title, entry.icon) }
            }
        }
        actions.addItem(.separator())
        add("manage", labels.manage, "gearshape")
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
