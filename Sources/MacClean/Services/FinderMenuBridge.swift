import AppKit
import MacCleanKit

@MainActor
enum FinderMenuBridge {
    private typealias Entry = FinderMenuMessage.Action
    private static let fm = FileManager.default

    static func publish(_ store: FinderActionStore) throws {
        guard Bundle.main.bundleIdentifier == MCConstants.bundleIdentifier else { return }
        let root = FinderMenuMessage.directory
        try fm.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard try root.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true else {
            throw CocoaError(.fileWriteNoPermission)
        }
        // Finder does not have access to the main app's preferences suite.
        // Publish the user's choice, not the resolved locale, so "system"
        // still tracks macOS if Finder outlives the main application.
        let preference = Data(AppLanguage.current.rawValue.utf8)
        if (try? Data(contentsOf: FinderMenuMessage.language)) != preference {
            try preference.write(to: FinderMenuMessage.language, options: .atomic)
        }
        var menu = FinderAction.allCases.filter(store.enabled.contains).map {
            Entry(id: $0.id, title: $0.title, icon: $0.icon, folderOnly: $0.fileExtension != nil)
        }
        for item in store.existing where item.enabled {
            if let id = item.templateID {
                menu.append(Entry(id: "template." + id.uuidString, title: item.title, icon: "doc.badge.plus",
                                  folderOnly: true, displayName: item.templateName))
            } else if let id = item.applicationID {
                let name = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
                    .map { $0.deletingPathExtension().lastPathComponent } ?? id
                menu.append(Entry(id: "open." + id, title: item.title, icon: "app",
                                  folderOnly: false, displayName: name))
            }
        }
        let data = try JSONEncoder().encode(menu)
        if (try? Data(contentsOf: FinderMenuMessage.configuration)) != data {
            try data.write(to: FinderMenuMessage.configuration, options: .atomic)
        }
        // Clean up only expired, UUID-named requests left by an interrupted launch.
        for file in (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [] {
            guard file.pathExtension == "json", UUID(uuidString: file.deletingPathExtension().lastPathComponent) != nil,
                  let values = try? file.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey]),
                  values.isRegularFile == true, let date = values.contentModificationDate, date.timeIntervalSinceNow < -120 else { continue }
            try? fm.removeItem(at: file)
        }
    }

    static func consume(_ token: UUID) {
        guard Bundle.main.bundleIdentifier == MCConstants.bundleIdentifier else { return }
        let file = FinderMenuMessage.request(token)
        guard let properties = try? file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
              properties.isRegularFile == true, properties.isSymbolicLink != true,
              let count = properties.fileSize, count <= FinderMenuMessage.sizeLimit,
              let data = try? Data(contentsOf: file) else { return }
        do {
            try fm.removeItem(at: file)
            let request = try JSONDecoder().decode(FinderMenuMessage.Request.self, from: data)
            guard abs(request.created.timeIntervalSinceNow) < 90, !request.paths.isEmpty,
                  request.paths.allSatisfy({ $0.hasPrefix("/") && !$0.utf8.contains(0) }) else { return }
            let urls = request.paths.map { URL(fileURLWithPath: $0) }
            let store = FinderActionStore()
            store.refresh()
            try perform(request.action, on: urls, store: store)
        } catch { present(error) }
    }

    private static func perform(_ id: String, on urls: [URL], store: FinderActionStore) throws {
        guard let first = urls.first else { return }
        if id == "browse" {
            FileWorkspace.shared.browse(urls)
            return
        }
        if let action = FinderAction(rawValue: id), store.enabled.contains(action) {
            switch action {
            case .paths, .names, .basename, .quotedPaths:
                let text = urls.map { url in
                    switch action {
                    case .names: return url.lastPathComponent
                    case .basename: return url.hasDirectoryPath ? url.lastPathComponent : url.deletingPathExtension().lastPathComponent
                    case .quotedPaths: return "'" + url.path.replacingOccurrences(of: "'", with: "'\\''") + "'"
                    default: return url.path
                    }
                }.joined(separator: action == .quotedPaths ? " " : "\n")
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
            case .archive:
                ManagerStatus.shared.openTool(.archives) { $0.incomingFiles = urls }
            case .terminal:
                try open([first.hasDirectoryPath ? first : first.deletingLastPathComponent()], with: "com.apple.Terminal")
            case .text, .markdown, .csv, .json:
                guard let suffix = action.fileExtension else { return }
                try create(in: first, suffix: suffix, content: action == .json ? "{}" : "")
            }
            return
        }
        for entry in store.existing where entry.enabled {
            if let app = entry.applicationID, id == "open." + app {
                try open(urls, with: app)
                return
            }
            if let uuid = entry.templateID, id == "template." + uuid.uuidString {
                // Run the installed template with a single argv value. Never
                // evaluate a command or a workflow path provided by the caller.
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/automator")
                process.arguments = ["-i", first.path, entry.url.path]
                process.standardOutput = FileHandle.nullDevice
                process.terminationHandler = { job in
                    if job.terminationStatus != 0 { Task { @MainActor in present(CocoaError(.fileWriteUnknown)) } }
                }
                try process.run()
                return
            }
        }
        throw CocoaError(.fileNoSuchFile)
    }

    private static func open(_ urls: [URL], with bundleID: String) throws {
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            throw CocoaError(.fileNoSuchFile)
        }
        NSWorkspace.shared.open(urls, withApplicationAt: app, configuration: .init()) { _, error in
            if let error { Task { @MainActor in present(error) } }
        }
    }

    private static func create(in folder: URL, suffix: String, content: String) throws {
        guard try folder.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        let name = L10n.tr("未命名", "Untitled")
        for index in 1...1000 {
            let stem = index == 1 ? name : "\(name) (\(index))"
            let target = folder.appendingPathComponent(stem + "." + suffix)
            do {
                try Data(content.utf8).write(to: target, options: .withoutOverwriting)
                NSWorkspace.shared.activateFileViewerSelecting([target])
                return
            } catch CocoaError.fileWriteFileExists { continue }
        }
        throw CocoaError(.fileWriteFileExists)
    }

    private static func present(_ error: Error) {
        ManagerStatus.shared.foreground()
        let alert = NSAlert(error: error)
        alert.messageText = L10n.tr("无法完成访达操作", "Could not complete Finder action")
        alert.runModal()
    }
}
