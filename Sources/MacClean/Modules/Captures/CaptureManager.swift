import AppKit
import Observation
import MacCleanKit

@MainActor
@Observable
final class CaptureManager {
    static let shared = CaptureManager()

    static let saveKey = "captureSaveToFile"
    static let pathKey = "captureFolderPath"
    static let copyKey = "captureCopyToClipboard"
    private static var systemDirectory: URL {
        let system = UserDefaults.standard.persistentDomain(forName: "com.apple.screencapture")
        if let location = system?["location"] as? String, !location.isEmpty {
            let path = (location as NSString).expandingTildeInPath
            if path.hasPrefix("/") { return URL(fileURLWithPath: path, isDirectory: true) }
        }
        return URL.desktopDirectory
    }

    // A nil destination is clipboard-only. In this mode even resolving a
    // remembered directory could touch a protected or unavailable volume.
    private(set) var directory: URL?
    private(set) var files: [CaptureFile] = []
    private(set) var scanning = false
    private(set) var busy = false
    private(set) var needsPermission = false
    private(set) var failure = ""
    private(set) var notice = ""
    private var visible = false
    @ObservationIgnored private var monitor: DispatchSourceFileSystemObject?
    @ObservationIgnored private var scan: Task<Void, Never>?
    @ObservationIgnored private var clearNotice: Task<Void, Never>?

    private static var savedDirectory: URL {
        let path = UserDefaults.standard.string(forKey: pathKey)
        return (path.map { URL(fileURLWithPath: $0, isDirectory: true) } ?? systemDirectory)
            .resolvingSymlinksInPath()
    }

    private init() {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: Self.saveKey) == nil || defaults.bool(forKey: Self.saveKey) {
            directory = Self.savedDirectory
        }
    }

    func setSaving(_ enabled: Bool) {
        guard !busy, enabled != (directory != nil) else { return }
        UserDefaults.standard.set(enabled, forKey: Self.saveKey)
        directory = enabled ? Self.savedDirectory : nil
        notice = ""
        setVisible(visible)
    }

    func setVisible(_ show: Bool) {
        visible = show
        monitor?.cancel()
        monitor = nil
        scan?.cancel()
        scan = nil
        files = []
        scanning = false
        failure = ""
        if show, directory != nil { refresh() }
    }

    func chooseFolder() {
        guard !busy, let directory else { return }
        let panel = NSOpenPanel()
        panel.directoryURL = directory
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = L10n.tr("选择截图目录", "Choose screenshot folder")
        if panel.runModal() == .OK, let folder = panel.url {
            changeFolder(folder)
        }
    }

    func changeFolder(_ folder: URL?) {
        guard !busy, directory != nil else { return }
        UserDefaults.standard.set(folder?.path, forKey: Self.pathKey)
        directory = (folder ?? Self.systemDirectory).resolvingSymlinksInPath()
        setVisible(visible)
    }

    // ContentView retains hidden pages. Watch only the selected directory,
    // and only while its gallery is visible.
    private func watchIfNeeded() {
        guard monitor == nil, visible, let directory else { return }
        let fd = open(directory.path, O_EVTONLY | O_CLOEXEC)
        guard fd >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd, eventMask: [.write, .rename, .delete, .revoke], queue: .main)
        source.setCancelHandler { close(fd) }
        source.setEventHandler { [weak self] in
            guard let self, !self.busy else { return }
            if let event = self.monitor?.data, !event.intersection([.rename, .delete, .revoke]).isEmpty {
                self.monitor?.cancel()
                self.monitor = nil
            }
            self.refresh(debounce: true)
        }
        source.resume()
        monitor = source
    }

    func refresh(debounce: Bool = false) {
        guard visible, let directory else { return }
        scan?.cancel()
        scanning = true
        scan = Task {
            do {
                if debounce { try await Task.sleep(for: .milliseconds(350)) }
                let results = try await CaptureLibrary.shared.images(in: directory)
                try Task.checkCancellation()
                files = results
                failure = ""
                watchIfNeeded()
            } catch {
                guard !Task.isCancelled else { return }
                failure = error.localizedDescription
                files = []
            }
            scanning = false
        }
    }

    private func notify(_ text: String) {
        notice = text
        clearNotice?.cancel()
        clearNotice = Task {
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { notice = "" }
        }
    }

    func capture(_ mode: CaptureMode) {
        guard !busy else { return }
        needsPermission = !(CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess())
        guard !needsPermission else { return }
        busy = true
        let target = directory
        let restore = !NSApp.isHidden
        let wasActive = NSApp.isActive
        if restore { NSApp.hide(nil) }
        Task {
            defer {
                busy = false
                if restore {
                    if wasActive { NSApp.unhide(nil) } else { NSApp.unhideWithoutActivation() }
                }
                if target != nil { refresh() }
            }
            do {
                try await Task.sleep(for: .milliseconds(320))
                guard let target else {
                    // Escape can exit successfully without writing a screenshot.
                    // Compare only the change counter, never clear the previous item.
                    let previous = NSPasteboard.general.changeCount
                    let finished = try await CaptureLibrary.shared.captureToClipboard(mode)
                    if finished, NSPasteboard.general.changeCount != previous {
                        notify(L10n.tr("截图已复制", "Screenshot copied"))
                    } else if mode == .screen {
                        notify(L10n.tr("截图失败，请检查屏幕录制权限。", "Capture failed. Check screen recording permission."))
                    } else {
                        notify(L10n.tr("已取消截图", "Screenshot cancelled"))
                    }
                    return
                }
                if let file = try await CaptureLibrary.shared.capture(mode, in: target) {
                    if UserDefaults.standard.bool(forKey: Self.copyKey) {
                        let copied = (try? await putOnClipboard(file)) == true
                        notify(copied
                            ? L10n.tr("截图已保存并复制", "Screenshot saved and copied")
                            : L10n.tr("截图已保存，复制失败", "Screenshot saved, but copying failed"))
                    } else {
                        notify(L10n.tr("已保存 ", "Saved ") + file.name)
                    }
                } else {
                    notify(L10n.tr("未生成截图文件", "No screenshot file created"))
                }
            } catch { notify(error.localizedDescription) }
        }
    }

    func copyImage(_ file: CaptureFile) {
        guard !busy, directory != nil else { return }
        busy = true
        Task {
            defer { busy = false }
            do {
                if try await putOnClipboard(file) {
                    notify(L10n.tr("图片已复制", "Image copied"))
                } else {
                    notify(L10n.tr("复制失败", "Could not copy the image"))
                }
            } catch { notify(error.localizedDescription) }
        }
    }

    private func putOnClipboard(_ file: CaptureFile) async throws -> Bool {
        let data = try await CaptureLibrary.shared.copyData(file)
        guard let image = NSImage(data: data) else { throw CocoaError(.fileReadCorruptFile) }
        NSPasteboard.general.clearContents()
        return NSPasteboard.general.writeObjects([image])
    }

    func trash(_ selected: [CaptureFile]) {
        guard !busy, !selected.isEmpty, let folder = directory else { return }
        busy = true
        Task {
            let count = await CaptureLibrary.shared.trash(selected, from: folder)
            busy = false
            notify(L10n.tr("已移到废纸篓 \(count) 项，跳过 \(selected.count - count) 项",
                           "Moved \(count) to Trash, skipped \(selected.count - count)"))
            refresh()
        }
    }
}
