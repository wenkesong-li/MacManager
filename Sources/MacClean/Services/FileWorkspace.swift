import AppKit
import Observation
import MacCleanKit

// Check the mounted volume, including when the pane was opened through a symlink.
// Never reuse a cached resource value after a remount.
private func isReadOnlyVolume(_ folder: URL) async -> Bool {
    var resolved = folder.resolvingSymlinksInPath()
    resolved.removeCachedResourceValue(forKey: .volumeIsReadOnlyKey)
    return (try? resolved.resourceValues(forKeys: [.volumeIsReadOnlyKey]).volumeIsReadOnly) == true
}

struct BrowserFile: Identifiable, Hashable, Sendable {
    let id: URL
    let folder: Bool
    let link: Bool
    let modified: Date?
    let size: Int64
    var name: String { id.lastPathComponent }
    var byteLabel: String { folder ? "" : FileSizeFormatter.format(size) }

    static func read(_ directory: URL, hidden: Bool) async throws -> [Self] {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey, .contentModificationDateKey, .fileSizeKey]
        let entries = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: keys,
                                                                  options: hidden ? [] : .skipsHiddenFiles)
        let requested = Set(keys)
        return try entries.map { url in
            try Task.checkCancellation()
            let meta = try? url.resourceValues(forKeys: requested)
            return Self(id: url, folder: meta?.isDirectory == true && meta?.isPackage != true,
                        link: meta?.isSymbolicLink == true, modified: meta?.contentModificationDate,
                        size: Int64(meta?.fileSize ?? 0))
        }
    }
}

struct FileRequest: Identifiable, Sendable {
    enum Action: Sendable { case copy, move, folder, text, rename, trash }
    let id = UUID()
    let action: Action
    let urls: [URL]
    let destination: URL
    var title: String {
        switch action {
        case .move: L10n.format("移动 \(urls.count) 项", "Move \(urls.count) items")
        case .copy: L10n.format("复制 \(urls.count) 项", "Copy \(urls.count) items")
        case .folder: L10n.tr("新建文件夹", "New folder")
        case .text: L10n.tr("新建文本文件", "New text file")
        case .rename: L10n.tr("重命名", "Rename")
        case .trash: L10n.format("将 \(urls.count) 项移到废纸篓", "Move \(urls.count) items to Trash")
        }
    }
    var initialName: String? {
        switch action {
        case .folder: L10n.tr("未命名文件夹", "Untitled folder")
        case .text: L10n.tr("未命名", "Untitled") + ".txt"
        case .rename: urls.first?.lastPathComponent
        default: nil
        }
    }

    private func nextName(_ source: URL) throws -> URL {
        let fm = FileManager.default
        let ext = source.pathExtension
        let stem = source.deletingPathExtension().lastPathComponent
        for index in 1...10000 {
            let name = index == 1 ? source.lastPathComponent : "\(stem) (\(index))" + (ext.isEmpty ? "" : ".\(ext)")
            let next = destination.appendingPathComponent(name)
            if !fm.fileExists(atPath: next.path), (try? fm.destinationOfSymbolicLink(atPath: next.path)) == nil { return next }
        }
        throw CocoaError(.fileWriteFileExists)
    }

    func readOnlyLocation() async -> URL? {
        if await isReadOnlyVolume(destination) { return destination }
        // A copy only modifies its destination. A move also removes source entries.
        if action == .move {
            for parent in Set(urls.map { $0.deletingLastPathComponent() }) {
                if await isReadOnlyVolume(parent) { return parent }
            }
        }
        return nil
    }

    func apply(_ name: String) async -> (count: Int, failures: [String]) {
        if let blocked = await readOnlyLocation() {
            return (0, [L10n.tr("只读", "Read only") + " · " + blocked.path])
        }
        let fm = FileManager.default
        let folder = destination.resolvingSymlinksInPath().standardizedFileURL
        if initialName != nil {
            let component = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !component.isEmpty, ![".", ".."].contains(component), !component.contains("/"),
                  !component.contains(":"), !component.contains("\0") else {
                return (0,[L10n.tr("文件名无效。", "Invalid file name.")])
            }
            let target = folder.appendingPathComponent(component)
            do {
                switch action {
                case .folder: try fm.createDirectory(at: target, withIntermediateDirectories: false)
                case .text: try Data().write(to: target, options: .withoutOverwriting)
                case .rename:
                    guard let url = urls.first, url.deletingLastPathComponent().resolvingSymlinksInPath().path == folder.path else {
                        throw CocoaError(.fileNoSuchFile)
                    }
                    if url.path != target.path { try fm.moveItem(at: url, to: target) }
                default: break
                }
                return (1, [])
            } catch { return (0, [error.localizedDescription]) }
        }
        var count = 0, failures = [String]()
        for url in urls where url.isFileURL {
            do {
                guard !url.lastPathComponent.isEmpty, url.path != "/" else { throw CocoaError(.fileWriteInvalidFileName) }
                if action == .trash {
                    try fm.trashItem(at: url, resultingItemURL: nil)
                } else {
                    let source = url.resolvingSymlinksInPath().standardizedFileURL
                    guard !folder.pathComponents.starts(with: source.pathComponents) else {
                        throw CocoaError(.fileWriteInvalidFileName)
                    }
                    if action == .move && url.deletingLastPathComponent().resolvingSymlinksInPath().path == folder.path { continue }
                    let out = try nextName(url)
                    if action == .move { try fm.moveItem(at: url, to: out) }
                    else { try fm.copyItem(at: url, to: out) }
                }
                count += 1
            } catch { failures.append(url.lastPathComponent + " · " + error.localizedDescription) }
        }
        return (count, failures)
    }
}

@MainActor @Observable
final class FilePane: Identifiable {
    enum Order: String, CaseIterable {
        case name, newest, largest
        var title: String {
            switch self {
            case .name: L10n.tr("名称", "Name")
            case .newest: L10n.tr("最近修改", "Date modified")
            case .largest: L10n.tr("文件大小", "Size")
            }
        }
    }

    struct Tab: Identifiable {
        let id = UUID()
        var location: URL
        var back: [URL] = []
        var next: [URL] = []
    }

    let id: Int
    var tabs: [Tab]
    private(set) var index = 0
    private(set) var items: [BrowserFile] = []
    private(set) var loading = false
    private(set) var error = ""
    private(set) var isReadOnly = false
    var canWrite: Bool { !loading && error.isEmpty && !isReadOnly }
    var order = Order.name { didSet { sort() } }
    var hidden = false { didSet { reload() } }
    var selection = Set<URL>()
    var query = "" { didSet { selection.formIntersection(matches.map(\.id)) } }
    var folder: URL { tabs[index].location }
    var matches: [BrowserFile] { query.isEmpty ? items : items.filter { $0.name.localizedCaseInsensitiveContains(query) } }
    var selected: [URL] { matches.compactMap { selection.contains($0.id) ? $0.id : nil } }
    @ObservationIgnored private var job: Task<Void, Never>?
    @ObservationIgnored private var monitor: DispatchSourceFileSystemObject?

    init(_ id: Int, _ url: URL) {
        self.id = id
        tabs = [Tab(location: url)]
    }

    func stop() {
        job?.cancel()
        job = nil
        monitor?.cancel()
        monitor = nil
        loading = false
    }

    func reload(delayed: Bool = false) {
        stop()
        let url = folder
        let show = hidden
        loading = true
        error = ""
        job = Task { [self] in
            do {
                if delayed { try await Task.sleep(for: .milliseconds(300)) }
                let readOnly = await isReadOnlyVolume(url)
                try Task.checkCancellation()
                isReadOnly = readOnly
                let list = try await BrowserFile.read(url, hidden: show)
                try Task.checkCancellation()
                items = list
                sort()
                selection.formIntersection(matches.map(\.id))
                let fd = Darwin.open(url.path, O_EVTONLY | O_CLOEXEC)
                if fd >= 0 {
                    let stream = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd,
                        eventMask: [.write, .rename, .delete, .revoke], queue: .main)
                    stream.setCancelHandler { Darwin.close(fd) }
                    stream.setEventHandler { [weak self] in self?.reload(delayed: true) }
                    monitor = stream
                    stream.resume()
                }
            } catch {
                guard !Task.isCancelled else { return }
                self.error = error.localizedDescription
                items = []
                selection = []
            }
            loading = false
        }
    }

    private func sort() {
        let sortBy = order
        items.sort { a,b in
            if a.folder != b.folder { return a.folder }
            if sortBy == .largest && a.size != b.size { return a.size > b.size }
            if sortBy == .newest && a.modified != b.modified { return (a.modified ?? .distantPast) > (b.modified ?? .distantPast) }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }

    func navigate(_ directory: URL, tab: Bool = false) {
        guard directory.isFileURL else { return }
        let path = directory.standardizedFileURL
        if tab {
            tabs.append(Tab(location: path))
            index = tabs.count-1
        } else if folder.path != path.path {
            let previous = folder
            tabs[index].back.append(previous)
            tabs[index].location = path
            tabs[index].next = []
        }
        reset()
    }

    func open(_ url: URL) {
        if items.first(where: { $0.id == url })?.folder == true { navigate(url) }
        else { NSWorkspace.shared.open(url) }
    }

    func travel(back: Bool) {
        let old = folder
        if back, let url = tabs[index].back.popLast() {
            tabs[index].location = url
            tabs[index].next.append(old)
        } else if !back, let url = tabs[index].next.popLast() {
            tabs[index].location = url
            tabs[index].back.append(old)
        }
        reset()
    }

    func selectTab(_ i: Int) { guard tabs.indices.contains(i) else { return }; index = i; reset() }
    func closeTab(_ i: Int) {
        guard tabs.count > 1, tabs.indices.contains(i) else { return }
        let wasSelected = i == index
        tabs.remove(at: i)
        if index > i || index == tabs.count { index -= 1 }
        if wasSelected { reset() }
    }

    private func reset() {
        selection = []
        items = []
        isReadOnly = false
        query = ""
        reload()
    }
}

@MainActor @Observable
final class FileWorkspace: NSObject {
    static let shared = FileWorkspace()
    let panes = [FilePane(0, .homeDirectory), FilePane(1, URL(fileURLWithPath: "/Applications")),
                 FilePane(2, URL(fileURLWithPath: "/Volumes")), FilePane(3, .homeDirectory)]
    var layout = [1,2,4].first { $0 == UserDefaults.standard.integer(forKey: "finder.panes") } ?? 2 {
        didSet {
            UserDefaults.standard.set(layout, forKey: "finder.panes")
            if focused >= layout { focused = 0 }
            refresh()
        }
    }
    var focused = 0
    var active: FilePane { panes[focused] }
    var bookmarks = UserDefaults.standard.stringArray(forKey: "finder.bookmarks") ?? []
    var request: FileRequest?
    var preview: URL?
    var busy = false
    var message = ""
    var failures = [String]()
    var visible = false { didSet { refresh() } }

    func refresh() {
        for pane in panes {
            if visible && pane.id < layout { pane.reload() }
            else { pane.stop() }
        }
    }

    func bookmark(_ directory: URL) {
        if bookmarks.contains(directory.path) { bookmarks.removeAll { $0 == directory.path } }
        else { bookmarks.append(directory.path) }
        UserDefaults.standard.set(bookmarks, forKey: "finder.bookmarks")
    }

    func perform(_ request: FileRequest, name: String) {
        guard !busy else { return }
        self.request = nil
        busy = true
        message = ""
        failures = []
        Task {
            defer { busy = false }
            guard let token = try? await AppOperationActivity.shared.begin() else { return }
            defer { AppOperationActivity.shared.end(token) }
            let result = await request.apply(name)
            failures = result.failures
            message = L10n.format("完成 \(result.count) 项", "\(result.count) completed")
            if !failures.isEmpty { message += L10n.format("，失败 \(failures.count) 项", ", \(failures.count) failed") }
            refresh()
        }
    }

    // Finder sends file URLs directly via Services. No shell interpolation,
    // permanent service installation or changes to the default file manager.
    @objc func browseSelection(_ pasteboard: NSPasteboard, userData: String?,
                               error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        guard let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
              !urls.isEmpty else {
            error.pointee = L10n.tr("请选择文件夹。", "Select a folder.") as NSString
            return
        }
        browse(urls)
    }

    func browse(_ urls: [URL]) {
        let folders = urls.prefix(4).map { url in
            (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true ? url : url.deletingLastPathComponent()
        }
        if folders.count > layout { layout = folders.count > 2 ? 4 : 2 }
        for (i,url) in folders.enumerated() { panes[i].navigate(url, tab: panes[i].folder.path != url.path) }
        focused = 0
        ManagerStatus.shared.open(.fileBrowser)
    }
}
