import AppKit
import MacCleanKit

enum FinderAction: String, CaseIterable, Identifiable {
    case archive, paths, names, terminal, text
    var id: String { rawValue }
    var fileName: String { "Mac Manager - \(rawValue).workflow" }
    var identifier: String { MCConstants.bundleIdentifier + ".finder." + rawValue }

    var title: String {
        switch self {
        case .archive: L10n.tr("压缩或解压", "Compress or extract")
        case .paths: L10n.tr("复制完整路径", "Copy paths")
        case .names: L10n.tr("复制文件名", "Copy file names")
        case .terminal: L10n.tr("在终端中打开", "Open in Terminal")
        case .text: L10n.tr("新建文本文件", "New text file")
        }
    }
    var detail: String {
        switch self {
        case .archive: L10n.tr("将所选项目送到压缩页，单个压缩包自动预览", "Review selected items or preview a single archive in Mac Manager")
        case .paths: L10n.tr("多个文件或文件夹的路径按行分隔", "One full path per line")
        case .names: L10n.tr("保留扩展名，省略上级目录", "Include extensions without parent folders")
        case .terminal: L10n.tr("进入所选文件夹或首个文件的所在目录", "Start in the selected folder or the first file’s parent")
        case .text: L10n.tr("在选中的文件夹内创建空白 TXT，重名自动编号", "Create a uniquely named TXT in the selected folder")
        }
    }
    var icon: String {
        switch self {
        case .archive: "archivebox"
        case .paths: "link"
        case .names: "doc.on.doc"
        case .terminal: "terminal"
        case .text: "doc.badge.plus"
        }
    }

    // Automator passes the selection as individual argv entries. Never insert
    // a file name into the script or interpret it as source code.
    var script: String {
        let prefix = "set -eo pipefail\n[ \"$#\" -gt 0 ] || exit 0\n"
        switch self {
        case .archive:
            return prefix + "/usr/bin/open -b " + MCConstants.bundleIdentifier + " \"$@\""
        case .paths, .names:
            let value = self == .paths ? "$item" : "${item##*/}"
            return prefix + """
                separator=''
                for item in "$@"; do
                    printf '%s%s' "$separator" "\(value)"
                    separator=$'\\n'
                done | /usr/bin/pbcopy
                """
        case .terminal:
            return prefix + #"""
                folder="$1"
                if [ ! -d "$folder" ]; then folder="$(/usr/bin/dirname "$folder")"; fi
                /usr/bin/open -b com.apple.Terminal "$folder"
                """#
        case .text:
            return prefix + #"""
                [ -d "$1" ] || exit 1
                set -C
                for i in {1..1000}; do
                    suffix=""
                    if [ "$i" -gt 1 ]; then suffix=" ($i)"; fi
                    file="$1/Untitled$suffix.txt"
                    if [ -e "$file" ] || [ -L "$file" ]; then continue; fi
                    : > "$file"
                    /usr/bin/open -R "$file"
                    exit 0
                done
                exit 1
                """#
        }
    }

    func write(to package: URL) throws {
        let contents = package.appendingPathComponent("Contents")
        let resources = contents.appendingPathComponent("Resources")
        try FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)
        let label = "Mac Manager · " + title
        let finder = "com.apple.finder"
        let service: [String: Any] = [
            "NSMenuItem": ["default": label],
            "NSRequiredContext": ["NSApplicationIdentifier": finder],
            "NSMessage": "runWorkflowAsService",
            "NSSendFileTypes": self == .text ? ["public.folder"] : ["public.item"]
        ]
        let info: [String: Any] = [
            "CFBundleIdentifier": identifier, "CFBundleName": label, "CFBundlePackageType": "BNDL",
            "CFBundleVersion": "1", "CFBundleShortVersionString": "1.0", "NSServices": [service]
        ]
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
            "serviceInputTypeIdentifier": "com.apple.Automator.fileSystemObject" + (self == .text ? ".folder" : ""),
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
    var title: String { url.deletingPathExtension().lastPathComponent }
}

@MainActor @Observable
final class FinderActionStore {
    private let files = FileManager.default
    private let active: URL
    private let inactive: URL
    private(set) var enabled: Set<FinderAction> = []
    private(set) var existing: [FinderService] = []
    var error = ""

    init(library: URL = .libraryDirectory) {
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
        } catch { self.error = error.localizedDescription }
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
