import AppKit
import UniformTypeIdentifiers
import MacCleanKit

enum FinderAction: String, CaseIterable, Identifiable {
    case archive, paths, names, basename, quotedPaths, terminal, text, markdown, csv, json

    var fileExtension: String? {
        switch self {
        case .text: "txt"
        case .markdown: "md"
        case .csv: "csv"
        case .json: "json"
        default: nil
        }
    }

    var id: String { rawValue }
    var fileName: String { "Mac Manager - \(rawValue).workflow" }
    var identifier: String { MCConstants.bundleIdentifier + ".finder." + rawValue }

    var title: String {
        if let label = FinderWorkflow.localizedTitle(rawValue) { return label }
        return switch self {
        case .archive: L10n.tr("压缩或解压", "Compress or extract")
        case .paths: L10n.tr("复制完整路径", "Copy paths")
        case .basename: L10n.tr("复制名称（不带扩展名）", "Copy names without extensions")
        case .quotedPaths: L10n.tr("复制终端路径", "Copy paths for Terminal")
        case .names: L10n.tr("复制文件名", "Copy file names")
        case .terminal: L10n.tr("在终端中打开", "Open in Terminal")
        case .text: L10n.tr("新建文本文件", "New text file")
        case .markdown: L10n.tr("新建 Markdown", "New Markdown file")
        case .csv: L10n.tr("新建 CSV 表格", "New CSV file")
        case .json: L10n.tr("新建 JSON", "New JSON file")
        }
    }
    var detail: String {
        switch self {
        case .archive: L10n.tr("单包预览，多包批量解压，其他文件送到压缩页", "Preview one archive, batch extract several or compress other files")
        case .paths: L10n.tr("多个文件或文件夹的路径按行分隔", "One full path per line")
        case .basename: L10n.tr("去掉文件的最后一个扩展名，保留文件夹名称", "Remove the final file extension and keep directory names intact")
        case .quotedPaths: L10n.tr("为特殊字符加转义符，多个路径用空格分隔", "Escape special characters and separate paths with spaces")
        case .names: L10n.tr("保留扩展名，省略上级目录", "Include extensions without parent folders")
        case .terminal: L10n.tr("进入所选文件夹或首个文件的所在目录", "Start in the selected folder or the first file’s parent")
        case .text, .markdown, .csv, .json:
            L10n.format("在所选文件夹中创建 .\(fileExtension ?? "") 文件，重名自动编号", "Create a uniquely named .\(fileExtension ?? "") file in the selected folder")
        }
    }
    var icon: String {
        switch self {
        case .archive: "archivebox"
        case .paths: "link"
        case .names: "doc.on.doc"
        case .basename: "character.cursor.ibeam"
        case .quotedPaths: "chevron.left.forwardslash.chevron.right"
        case .terminal: "terminal"
        case .text: "doc.badge.plus"
        case .markdown: "text.justify.leading"
        case .csv: "tablecells"
        case .json: "curlybraces"
        }
    }

    // Automator passes the selection as individual argv entries. Never insert
    // a file name into the script or interpret it as source code.
    var script: String {
        let prefix = "set -eo pipefail\n[ \"$#\" -gt 0 ] || exit 0\n"
        switch self {
        case .archive:
            return prefix + "/usr/bin/open -b " + MCConstants.bundleIdentifier + " \"$@\""
        case .paths, .names, .basename, .quotedPaths:
            let operation: String = switch self {
            case .paths: #"printf '%s' "$item""#
            case .basename: #"""
                name="${item##*/}"
                stem="${name%.*}"
                if [ -d "$item" ] || [ -z "$stem" ]; then stem="$name"; fi
                printf '%s' "$stem"
                """#
            case .quotedPaths: #"""
                quote="'"
                escaped="'\\''"
                printf "'%s'" "${item//$quote/$escaped}"
                """#
            default: #"printf '%s' "${item##*/}""#
            }
            let separator = self == .quotedPaths ? "' '" : #"$'\n'"#
            return prefix + """
                separator=''
                for item in "$@"; do
                    printf '%s' "$separator"
                    \(operation)
                    separator=\(separator)
                done | /usr/bin/pbcopy
                """
        case .terminal:
            return prefix + #"""
                folder="$1"
                if [ ! -d "$folder" ]; then folder="$(/usr/bin/dirname "$folder")"; fi
                /usr/bin/open -b com.apple.Terminal "$folder"
                """#
        case .text, .markdown, .csv, .json:
            guard let fileExtension else { return "" }
            let content = self == .json ? "{}" : ""
            let encoded = Data(L10n.tr("未命名", "Untitled").utf8).base64EncodedString()
            return prefix + #"""
                [ -d "$1" ] || exit 1
                set -C
                stem="$(printf '%s' '\#(encoded)' | /usr/bin/base64 -D)"
                for i in {1..1000}; do
                    suffix=""
                    if [ "$i" -gt 1 ]; then suffix=" ($i)"; fi
                    file="$1/$stem$suffix.\#(fileExtension)"
                    if [ -e "$file" ] || [ -L "$file" ]; then continue; fi
                    printf '%s' '\#(content)' > "$file"
                    /usr/bin/open -R "$file"
                    exit 0
                done
                exit 1
                """#
        }
    }

    func write(to package: URL) throws {
        try FinderWorkflow.write(to: package, identifier: identifier, title: title,
                                 key: rawValue, script: script, foldersOnly: fileExtension != nil)
    }
}

struct FinderTextTemplate {
    static let byteLimit = 64 * 1024
    let stem: String
    let suffix: String
    let body: String
    var fileName: String { stem + "." + suffix }
    var title: String {
        FinderWorkflow.localizedTitle("template", name: fileName) ?? (L10n.tr("新建 ", "New ") + fileName)
    }

    init(stem: String, suffix: String, body: String) {
        self.stem = stem.trimmingCharacters(in: .whitespacesAndNewlines)
        self.suffix = suffix.trimmingCharacters(in: .whitespacesAndNewlines)
        self.body = body
    }

    var validation: String? {
        if stem.isEmpty || stem.hasPrefix(".") || stem.contains("/") || stem.contains(":")
            || stem.rangeOfCharacter(from: .controlCharacters) != nil || stem.utf8.count > 160 {
            return L10n.tr("请输入有效文件名，不能以点开头或包含斜杠和冒号。", "Enter a name without a leading dot, slash or colon.")
        }
        guard suffix.range(of: #"\A[A-Za-z0-9][A-Za-z0-9_-]{0,15}\z"#, options: .regularExpression) != nil else {
            return L10n.tr("请输入扩展名，例如 md、swift 或 yaml，无需加点。", "Enter an extension like md, swift or yaml without the dot.")
        }
        if body.utf8.count > Self.byteLimit || body.utf8.contains(0) {
            return L10n.tr("仅支持 64 KB 以内的 UTF-8 文本。", "Use UTF-8 text up to 64 KB.")
        }
        return nil
    }

    // Only base64 data enters the workflow. Never run template text as a
    // shell expression. Use a private, non-executable file and preserve links.
    func write(to package: URL, id: UUID) throws {
        guard validation == nil else { throw CocoaError(.fileWriteInvalidFileName) }
        let name = Data(stem.utf8).base64EncodedString()
        let payload = Data(body.utf8).base64EncodedString()
        let script = #"""
            set -eo pipefail
            [ "$#" -gt 0 ] || exit 0
            [ -d "$1" ] || exit 1
            umask 077
            set -C
            stem="$(printf '%s' '\#(name)' | /usr/bin/base64 -D)"
            for i in {1..1000}; do
                suffix=""
                if [ "$i" -gt 1 ]; then suffix=" ($i)"; fi
                file="$1/$stem$suffix.\#(suffix)"
                if [ -e "$file" ] || [ -L "$file" ]; then continue; fi
                printf '%s' '\#(payload)' | /usr/bin/base64 -D > "$file"
                /usr/bin/open -R "$file"
                exit 0
            done
            exit 1
            """#
        try FinderWorkflow.write(to: package, identifier: Self.identifier(id), title: title,
                                 key: "template", name: fileName, script: script, foldersOnly: true)
    }

    static func identifier(_ id: UUID) -> String {
        MCConstants.bundleIdentifier + ".finder.template." + id.uuidString
    }
}

private enum FinderWorkflow {
    static func localizedTitle(_ key: String, name: String? = nil,
                               locale: String = AppLanguage.current.resolved.rawValue) -> String? {
        guard let url = Bundle.main.url(forResource: locale, withExtension: "lproj"),
              let language = Bundle(url: url) else { return nil }
        return FinderMenuMessage.title(for: key, name: name, in: language)
    }

    static func write(to package: URL, identifier: String, title: String, key: String, name: String? = nil,
                      script: String, foldersOnly: Bool) throws {
        let contents = package.appendingPathComponent("Contents")
        let resources = contents.appendingPathComponent("Resources")
        try FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)
        let label = "Mac Manager · " + title
        let finder = "com.apple.finder"
        let service: [String: Any] = [
            "NSMenuItem": ["default": label],
            "NSRequiredContext": ["NSApplicationIdentifier": finder],
            "NSMessage": "runWorkflowAsService",
            "NSSendFileTypes": foldersOnly ? ["public.folder"] : ["public.item"]
        ]
        var info: [String: Any] = [
            "CFBundleIdentifier": identifier, "CFBundleName": label, "CFBundlePackageType": "BNDL",
            "CFBundleVersion": "1", "CFBundleShortVersionString": "1.0", "NSServices": [service]
        ]
        if key == "template" { info["MacManagerTemplateName"] = name }
        // Services appear in Finder even if the extension is disabled. Resolve
        // labels in the calling app's locale, not the one used at installation.
        for language in AppLanguage.allCases where language != .system {
            guard let translation = localizedTitle(key, name: name, locale: language.rawValue) else { continue }
            let folder = resources.appendingPathComponent(language.rawValue + ".lproj", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let strings = try PropertyListSerialization.data(
                fromPropertyList: [label: "Mac Manager · " + translation], format: .binary, options: 0)
            try strings.write(to: folder.appendingPathComponent("ServicesMenu.strings"))
        }
        let parameters: [String: Any] = [
            "COMMAND_STRING": script, "CheckedForUserDefaultShell": true,
            "inputMethod": 1, "shell": "/bin/bash", "source": ""
        ]
        let action: [String: Any] = [
            "ActionBundlePath": "/System/Library/Automator/Run Shell Script.action",
            "ActionName": "Run Shell Script", "BundleIdentifier": "com.apple.RunShellScript",
            "Class Name": "RunShellScriptAction", "AMActionVersion": "2.0.3",
            "AMAccepts": ["Container": "List", "Optional": true, "Types": ["com.apple.cocoa.path"]] as [String: Any],
            "AMProvides": ["Container": "List", "Types": ["com.apple.cocoa.string"]] as [String: Any],
            "ActionParameters": parameters, "AMParameterProperties": parameters.mapValues { _ in [String: String]() },
            "InputUUID": UUID().uuidString, "OutputUUID": UUID().uuidString, "UUID": UUID().uuidString
        ]
        let metadata: [String: Any] = [
            "workflowTypeIdentifier": "com.apple.Automator.servicesMenu",
            "serviceApplicationBundleID": finder, "serviceApplicationPath": "/System/Library/CoreServices/Finder.app",
            "serviceInputTypeIdentifier": "com.apple.Automator.fileSystemObject" + (foldersOnly ? ".folder" : ""),
            "serviceOutputTypeIdentifier": "com.apple.Automator.nothing", "serviceProcessesInput": false
        ]
        let document: [String: Any] = [
            "AMDocumentVersion": "2", "actions": [["action": action]], "connectors": [String: Any](),
            "workflowMetaData": metadata
        ]
        let plist = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        try plist.write(to: contents.appendingPathComponent("Info.plist"))
        let workflow = try PropertyListSerialization.data(fromPropertyList: document, format: .xml, options: 0)
        try workflow.write(to: contents.appendingPathComponent("document.wflow"))
        try workflow.write(to: resources.appendingPathComponent("document.wflow"))
    }
}

struct FinderService: Identifiable {
    let url: URL
    let enabled: Bool
    var id: URL { url }
    let templateName: String?
    let templateID: UUID?

    init(url: URL, enabled: Bool) {
        self.url = url
        self.enabled = enabled
        let prefix = "Mac Manager - template."
        let stem = url.deletingPathExtension().lastPathComponent
        if stem.hasPrefix(prefix), url.pathExtension == "workflow",
           let uuid = UUID(uuidString: String(stem.dropFirst(prefix.count))),
           let data = try? Data(contentsOf: url.appendingPathComponent("Contents/Info.plist")),
           let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
           info["CFBundleIdentifier"] as? String == FinderTextTemplate.identifier(uuid),
           let name = info["MacManagerTemplateName"] as? String {
            templateID = uuid
            templateName = name
        } else {
            templateID = nil
            templateName = nil
        }
    }

    var title: String {
        if let templateName {
            return FinderWorkflow.localizedTitle("template", name: templateName)
                ?? (L10n.tr("新建 ", "New ") + templateName)
        }
        if let appID = applicationID {
            let name = NSWorkspace.shared.urlForApplication(withBundleIdentifier: appID)
                .map { $0.deletingPathExtension().lastPathComponent } ?? appID
            return FinderWorkflow.localizedTitle("open", name: name)
                ?? L10n.format("使用 \(name) 打开", "Open with \(name)")
        }
        return url.deletingPathExtension().lastPathComponent
    }

    var applicationID: String? {
        let name = url.deletingPathExtension().lastPathComponent
        let prefix = "Mac Manager - open."
        guard name.hasPrefix(prefix), url.pathExtension == "workflow" else { return nil }
        return String(name.dropFirst(prefix.count))
    }
}

@MainActor @Observable
final class FinderActionStore {
    private let files = FileManager.default
    private let active: URL
    private let inactive: URL
    private let publishMenu: Bool
    private(set) var enabled: Set<FinderAction> = []
    private(set) var existing: [FinderService] = []
    var error = ""

    init(library: URL = .libraryDirectory) {
        publishMenu = library == .libraryDirectory
        active = library.appendingPathComponent("Services")
        inactive = library.appendingPathComponent("Application Support/Mac Manager/Disabled Services")
    }

    private func contents(_ root: URL) throws -> [URL] {
        guard files.fileExists(atPath: root.path) else { return [] }
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey]
        return try files.contentsOfDirectory(at: root, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles).filter {
            guard ["workflow", "service"].contains($0.pathExtension.lowercased()),
                  let properties = try? $0.resourceValues(forKeys: keys) else { return false }
            return properties.isDirectory == true && properties.isSymbolicLink != true
        }
    }

    private func managedAction(_ url: URL) -> FinderAction? {
        guard let action = FinderAction.allCases.first(where: { $0.fileName == url.lastPathComponent }),
              let plist = try? Data(contentsOf: url.appendingPathComponent("Contents/Info.plist")),
              let info = try? PropertyListSerialization.propertyList(from: plist, format: nil) as? [String: Any],
              info["CFBundleIdentifier"] as? String == action.identifier else { return nil }
        return action
    }

    func refresh() {
        do {
            let on = try contents(active)
            let off = try contents(inactive)
            enabled = Set(on.compactMap(managedAction))
            existing = (on.filter { managedAction($0) == nil }.map { FinderService(url: $0, enabled: true) }
                + off.map { FinderService(url: $0, enabled: false) })
                .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
            if publishMenu { try FinderMenuBridge.publish(self) }
        } catch { self.error = error.localizedDescription }
    }

    func addApplication() {
        let panel = NSOpenPanel()
        panel.title = L10n.tr("添加右键打开方式", "Add an Open With action")
        panel.prompt = L10n.tr("添加到右键菜单", "Add action")
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        change { try installApplication(url) }
    }

    // Use the validated bundle ID only. Application and file names must never
    // be interpolated as shell source, even for an app chosen by the user.
    func installApplication(_ url: URL) throws {
        guard url.pathExtension.lowercased() == "app",
              let id = Bundle(url: url)?.bundleIdentifier,
              id.utf8.count <= 192,
              id.range(of: #"\A[A-Za-z0-9][A-Za-z0-9.-]+\z"#, options: .regularExpression) != nil
        else { throw CocoaError(.fileReadCorruptFile) }
        let name = "Mac Manager - open." + id + ".workflow"
        let target = active.appendingPathComponent(name)
        guard !files.fileExists(atPath: target.path),
              !files.fileExists(atPath: inactive.appendingPathComponent(name).path)
        else { throw CocoaError(.fileWriteFileExists) }
        try files.createDirectory(at: active, withIntermediateDirectories: true)
        let stage = active.appendingPathComponent(".manager-" + UUID().uuidString)
        defer { try? files.removeItem(at: stage) }
        let app = url.deletingPathExtension().lastPathComponent
        try FinderWorkflow.write(to: stage, identifier: MCConstants.bundleIdentifier + ".finder.open." + id,
            title: FinderWorkflow.localizedTitle("open", name: app) ?? L10n.format("使用 \(app) 打开", "Open with \(app)"),
            key: "open", name: app,
            script: "set -e\n[ \"$#\" -gt 0 ] || exit 0\n/usr/bin/open -b " + id + " \"$@\"", foldersOnly: false)
        try files.moveItem(at: stage, to: target)
    }

    func addTemplate(_ template: FinderTextTemplate) throws {
        try installTemplate(template)
        NSUpdateDynamicServices()
        refresh()
    }

    func installTemplate(_ template: FinderTextTemplate) throws {
        guard template.validation == nil else { throw CocoaError(.fileWriteInvalidFileName) }
        for folder in [active, inactive] {
            for url in try contents(folder) {
                if let name = FinderService(url: url, enabled: true).templateName,
                   name.localizedCaseInsensitiveCompare(template.fileName) == .orderedSame {
                    throw CocoaError(.fileWriteFileExists)
                }
            }
        }
        let id = UUID()
        let name = "Mac Manager - template." + id.uuidString + ".workflow"
        let stage = active.appendingPathComponent(".manager-" + UUID().uuidString)
        try files.createDirectory(at: active, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: stage) }
        try template.write(to: stage, id: id)
        try files.moveItem(at: stage, to: active.appendingPathComponent(name))
    }

    func removeCustomAction(_ entry: FinderService) {
        change {
            let source = entry.enabled ? active : inactive
            let expected = entry.templateID.map(FinderTextTemplate.identifier)
                ?? entry.applicationID.map { MCConstants.bundleIdentifier + ".finder.open." + $0 }
            guard let expected, try contents(source).contains(entry.url),
                  let data = try? Data(contentsOf: entry.url.appendingPathComponent("Contents/Info.plist")),
                  let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
                  let identifier = info["CFBundleIdentifier"] as? String,
                  identifier == expected
            else { throw CocoaError(.fileReadUnknown) }
            try files.trashItem(at: entry.url, resultingItemURL: nil)
        }
    }

    func set(_ action: FinderAction, enabled newValue: Bool) {
        change {
            let target = active.appendingPathComponent(action.fileName)
            if newValue {
                try files.createDirectory(at: active, withIntermediateDirectories: true)
                let stage = active.appendingPathComponent(".manager-" + UUID().uuidString)
                defer { try? files.removeItem(at: stage) }
                try action.write(to: stage)
                try files.moveItem(at: stage, to: target)
            } else {
                guard try contents(active).contains(where: { managedAction($0) == action }) else {
                    throw CocoaError(.fileReadUnknown)
                }
                try files.trashItem(at: target, resultingItemURL: nil)
            }
        }
    }

    // Preserve third-party bundles intact, including their signatures. Never
    // replace an item installed by someone else while a service was paused.
    func toggle(_ entry: FinderService) {
        change {
            let source = entry.enabled ? active : inactive
            let destination = entry.enabled ? inactive : active
            guard try contents(source).contains(entry.url), managedAction(entry.url) == nil else {
                throw CocoaError(.fileReadUnknown)
            }
            try files.createDirectory(at: destination, withIntermediateDirectories: true)
            try files.moveItem(at: entry.url, to: destination.appendingPathComponent(entry.url.lastPathComponent))
        }
    }

    private func change(_ work: () throws -> Void) {
        do {
            try work()
            NSUpdateDynamicServices()
        } catch { self.error = error.localizedDescription }
        refresh()
    }
}
