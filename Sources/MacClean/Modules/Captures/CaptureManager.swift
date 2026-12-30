import AppKit
import Observation
import UniformTypeIdentifiers
import MacCleanKit

@MainActor
@Observable
final class CaptureManager {
    static let shared = CaptureManager()

    static let hideWindowsKey = "captures.hideAppWindows"
    static var hideWindows: Bool { UserDefaults.standard.bool(forKey: hideWindowsKey) }
    private(set) var capturingVisibleWindows = false
    static let editKey = "captureEditAfterSelection"
    static let saveKey = "captureSaveToFile"
    static let pathKey = "captureFolderPath"
    static let copyKey = "captureCopyToClipboard"
    static let delayKey = "captureDelaySeconds"
    static let delayChoices = [0, 3, 5, 10]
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
    static let overlayID = NSUserInterfaceItemIdentifier("MacManager.captureOverlay")
    private(set) var failure = ""
    private(set) var notice = ""
    private(set) var source: CaptureSource?
    @ObservationIgnored private var monitor: DispatchSourceFileSystemObject?
    @ObservationIgnored private var scan: Task<Void, Never>?
    @ObservationIgnored private var clearNotice: Task<Void, Never>?

    static var savedDirectory: URL {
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
    }

    func observe(_ next: CaptureSource?) {
        source = next
        monitor?.cancel()
        monitor = nil
        scan?.cancel()
        scan = nil
        files = []
        scanning = false
        failure = ""
        if next != nil { refresh() }
    }

    func chooseFolder(forHistory: ((URL) -> Void)? = nil) {
        guard !busy, let directory = directory ?? source?.directory else { return }
        let panel = NSOpenPanel()
        panel.directoryURL = directory
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = L10n.tr("选择截图目录", "Choose screenshot folder")
        if panel.runModal() == .OK, let folder = panel.url {
            if let forHistory { forHistory(folder.resolvingSymlinksInPath()) }
            else { changeFolder(folder) }
        }
    }

    func changeFolder(_ folder: URL?) {
        guard !busy, directory != nil else { return }
        UserDefaults.standard.set(folder?.path, forKey: Self.pathKey)
        directory = (folder ?? Self.systemDirectory).resolvingSymlinksInPath()
    }

    // ContentView retains hidden pages. Watch only the selected directory,
    // and only while its gallery is visible.
    private func watchIfNeeded() {
        guard monitor == nil, let directory = source?.directory else { return }
        let fd = open(directory.path, O_EVTONLY | O_CLOEXEC)
        guard fd >= 0 else { return }
        let watcher = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd, eventMask: [.write, .rename, .delete, .revoke], queue: .main)
        watcher.setCancelHandler { close(fd) }
        watcher.setEventHandler { [weak self] in
            guard let self, self.source?.directory == directory else { return }
            if let event = self.monitor?.data, !event.intersection([.rename, .delete, .revoke]).isEmpty {
                self.monitor?.cancel()
                self.monitor = nil
            }
            if !self.busy { self.refresh(debounce: true) }
        }
        watcher.resume()
        monitor = watcher
    }

    func refresh(debounce: Bool = false) {
        guard let source else { return }
        scan?.cancel()
        scanning = true
        scan = Task {
            do {
                if debounce { try await Task.sleep(for: .milliseconds(350)) }
                let results = try await CaptureLibrary.shared.items(in: source)
                try Task.checkCancellation()
                files = results
                failure = ""
                watchIfNeeded()
            } catch {
                guard !Task.isCancelled else { return }
                // The default Movies subfolder is created only by the first recording.
                let nsError = error as NSError
                if source.recordings, source.directory == ScreenRecorder.defaultLocation,
                   nsError.domain == NSCocoaErrorDomain, nsError.code == NSFileReadNoSuchFileError {
                    failure = ""
                } else { failure = error.localizedDescription }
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

    func recheckPermission() async {
        let permission = CapturePermission.shared
        await permission.request()
        if let failure = permission.failure {
            notify(failure)
        } else if permission.granted {
            notify(L10n.tr("已确认可使用屏幕录制。", "Screen capture access verified."))
        }
    }

    func capture(_ mode: CaptureMode, edit: Bool? = nil, tool: MarkupTool? = nil, fromShortcut: Bool = false) {
        let annotate = edit ?? (UserDefaults.standard.object(forKey: Self.editKey) as? Bool ?? true)
        beginCapture(fromShortcut: fromShortcut) { selection in
            if mode == .region && annotate {
                try await self.selectAndEdit(selection, tool: tool, recording: false)
                return
            }
            let image = try await selection.image(mode)
            if annotate { CaptureEditor.shared.show(image) }
            else { try await self.output(image) }
        }
    }

    /// Explicit self-capture always previews in the editor. The selected ID
    /// must still be available after a delay. Never fall back to the display.
    func captureAppWindow() {
        guard !busy else { return }
        guard let window = ManagerStatus.shared.captureWindows.first else {
            ManagerStatus.shared.open()
            notify(L10n.tr("窗口已打开，请再次截取。", "Window opened. Capture it again."))
            return
        }
        let id = CGWindowID(window.windowNumber)
        beginCapture(keepWindows: true) { selection in
            let image = try await selection.appWindow(id)
            CaptureEditor.shared.show(image)
        }
    }

    func record(_ mode: CaptureMode) {
        guard !busy else { return }
        if Self.hideWindows || ManagerStatus.shared.captureWindows.isEmpty {
            ScreenRecorder.shared.showPage(true)
        }
        beginCapture(forRecording: true) { selection in
            if mode == .region {
                try await self.selectAndEdit(selection, tool: nil, recording: true)
            } else {
                let target = try await selection.videoTarget(mode)
                try await self.record(target)
            }
        }
    }

    private func selectAndEdit(_ selection: CaptureSelection, tool: MarkupTool?, recording: Bool) async throws {
        let (document, action, target) = try await selection.annotate(tool: tool, recording: recording)
        if action == .record {
            do { try await record(target) }
            catch where CapturePermission.isCancelled(error) {
                notify(L10n.tr("已取消录屏", "Recording cancelled"))
            }
        } else {
            await completeSelection(document, action: action)
        }
    }

    private func record(_ target: CaptureTarget) async throws {
        let recorder = ScreenRecorder.shared
        let url = try await recorder.run(target)
        // A partial recording or a failed GIF conversion can also return a URL.
        // Leave the clipboard alone unless the requested export finished cleanly.
        if recorder.copyAfterRecording, recorder.warning.isEmpty, !Task.isCancelled {
            guard let file = CaptureFile(url, recording: true), Self.writeRecording(file) else {
                notify(L10n.tr("录屏已保存，复制失败，可在录屏文件中重新复制。", "Recording saved. Copy failed. Retry from Recordings."))
                ManagerStatus.shared.open(.captures)
                return
            }
            notify(L10n.tr("录屏已保存并复制，可按 ⌘V 粘贴文件。", "Recording saved and copied. Press ⌘V to paste the file."))
        } else {
            notify(L10n.tr("录屏已保存 ", "Recording saved ") + url.lastPathComponent)
            if !recorder.warning.isEmpty { ManagerStatus.shared.open(.captures) }
        }
    }

    func copyRecording(_ file: CaptureFile) {
        guard !busy else { return }
        notify(Self.writeRecording(file)
            ? L10n.tr("录屏文件已复制，可按 ⌘V 粘贴。", "Recording copied. Press ⌘V to paste the file.")
            : L10n.tr("复制失败，请确认文件仍可读取。", "Could not copy. Check that the file is still readable."))
    }

    // Publish the same file URL as Finder without loading video bytes or flattening GIFs.
    static func writeRecording(_ file: CaptureFile, to board: NSPasteboard = .general) -> Bool {
        guard file.recording, file.url.isFileURL, file.unchanged,
              FileManager.default.isReadableFile(atPath: file.url.path) else { return false }
        board.prepareForNewContents(with: [.currentHostOnly])
        return board.writeObjects([file.url as NSURL])
    }

    private func completeSelection(_ doc: MarkupDocument, action: SelectionToolbar.Action) async {
        let image = doc.image
        do {
            switch action {
            case .cancel, .move, .record: return
            case .done: try await output(image)
            case .copy:
                guard copyToClipboard(image) else {
                    throw CaptureError(L10n.tr("写入剪贴板失败。", "Could not copy the image."))
                }
                notify(L10n.tr("截图已复制", "Screenshot copied"))
            case .save:
                guard let url = CaptureEditor.saveDestination() else {
                    CaptureEditor.shared.show(doc)
                    return
                }
                try await CaptureLibrary.shared.export(image, to: url)
                notify(L10n.tr("截图已保存", "Screenshot saved"))
            case .pin: CapturePins.shared.show(image)
            case .palette: CaptureColors.shared.show(CaptureSwatch.palette(image))
            case .ocr, .translate: CaptureTextResult.shared.show(image, translate: action == .translate)
            }
        } catch {
            // Keep edits available for another output method on a write failure.
            doc.message = error.localizedDescription
            CaptureEditor.shared.show(doc)
        }
    }

    func edit(_ file: CaptureFile) {
        process(file) { image in CaptureEditor.shared.show(image) }
    }

    func palette(_ file: CaptureFile? = nil, fromShortcut: Bool = false) {
        process(file, fromShortcut: fromShortcut) { image in
            let colors = CaptureSwatch.palette(image)
            if !colors.isEmpty { CaptureColors.shared.show(colors) }
            else { self.notify(L10n.tr("没有找到可用的色彩。", "No visible colors found.")) }
        }
    }

    func openImage() {
        guard !busy else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .heic, .tiff, .webP]
        panel.prompt = L10n.tr("标注", "Annotate")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        editURL(url)
    }

    func editURL(_ url: URL) {
        guard url.isFileURL, let file = CaptureFile(url.resolvingSymlinksInPath()) else {
            notify(L10n.tr("无法打开此图片。", "Could not open this image."))
            return
        }
        edit(file)
    }

    func pinClipboard() { clipboardImage { CapturePins.shared.show($0) } }
    func editClipboard() { clipboardImage { CaptureEditor.shared.show($0) } }

    private func clipboardImage(_ show: (CGImage) -> Void) {
        guard let image = NSImage(pasteboard: .general),
              let bitmap = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            ManagerStatus.shared.open(.captures)
            notify(L10n.tr("剪贴板中没有可用的图片。", "No image on the clipboard."))
            return
        }
        show(bitmap)
    }

    func pin(_ file: CaptureFile? = nil, fromShortcut: Bool = false) {
        process(file, fromShortcut: fromShortcut) { image in CapturePins.shared.show(image) }
    }

    func recognize(_ file: CaptureFile? = nil, translate: Bool = false, fromShortcut: Bool = false) {
        guard !busy else { return }
        Task(priority: .utility) { await CaptureOCR.shared.prepare() }
        process(file, fromShortcut: fromShortcut) { image in
            CaptureTextResult.shared.show(image, translate: translate)
        }
    }

    private typealias ImageAction = @MainActor (CGImage) -> Void

    private func process(_ file: CaptureFile?, fromShortcut: Bool = false, action: @escaping ImageAction) {
        guard !busy else { return }
        guard let file else {
            beginCapture(fromShortcut: fromShortcut) { selection in
                let image = try await selection.image()
                action(image)
            }
            return
        }
        busy = true
        Task {
            defer { busy = false }
            do {
                let image = try await CaptureLibrary.shared.fullImage(file)
                action(image)
            } catch { notify(error.localizedDescription) }
        }
    }

    // Pins and editor panels are temporary overlays. Product windows stay
    // visible unless the user explicitly opts into hiding them.
    private func beginCapture(forRecording: Bool = false, fromShortcut: Bool = false, keepWindows: Bool = false,
                              _ action: @escaping @MainActor (CaptureSelection) async throws -> Void) {
        guard !busy, !CapturePermission.shared.checking else { return }
        busy = true
        notice = ""
        let shelfVisible = MenuShelf.shared.popupIsOpen
        MenuShelf.shared.dismiss()
        let visible = ManagerStatus.shared.captureWindows
        let keep = keepWindows || !Self.hideWindows
        capturingVisibleWindows = keep && !visible.isEmpty
        let menu = fromShortcut ? ShortcutCenter.shared.trackingMenu : nil
        let popover = fromShortcut && keep ? (DeveloperStatusItem.shared.visiblePopover ?? KeepAwake.shared.visiblePopover) : nil
        let selection = CaptureSelection(menu: keep ? menu : nil, popover: popover)
        if !keep { menu?.cancelTrackingWithoutAnimation() }
        let windows = NSApp.windows.filter {
            $0.isVisible && $0 !== popover &&
                ($0.identifier == Self.overlayID || (!keep && !($0 is NSPanel) && $0.level == .normal))
        }
        let wasKey = windows.first(where: \.isKeyWindow)
        windows.forEach { $0.orderOut(nil) }
        Task {
            defer {
                busy = false
                capturingVisibleWindows = false
                // Transient popovers release their owner on dismissal. Showing
                // them again would leave an orphan over the desktop.
                for window in windows where !window.isVisible && !window.collectionBehavior.contains(.transient) {
                    window.orderFront(nil)
                }
                if NSApp.isActive && NSApp.keyWindow == nil && wasKey?.isVisible == true { wasKey?.makeKey() }
                refresh()
            }
            do {
                let seconds = UserDefaults.standard.integer(forKey: Self.delayKey)
                let delayed = !forRecording && Self.delayChoices.contains(seconds) && seconds > 0
                if delayed { try await CaptureCountdown.wait(seconds) }
                // A background hotkey has no menu or window transition to wait for.
                if !fromShortcut || shelfVisible || !windows.isEmpty || delayed || (!keep && menu != nil) {
                    try await Task.sleep(for: .milliseconds(300))
                }
                try await action(selection)
            } catch {
                selection.dismissStatusMenu()
                if CapturePermission.isCancelled(error) {
                    notify(forRecording ? L10n.tr("已取消录屏", "Recording cancelled") : L10n.tr("已取消截图", "Screenshot cancelled"))
                    return
                }
                if !CapturePermission.shared.recordDenial(error) {
                    notify(error.localizedDescription)
                }
                if source == nil || visible.isEmpty {
                    ManagerStatus.shared.open(.captures)
                }
            }
        }
    }

    func output(_ image: CGImage) async throws {
        if let directory {
            let file = try await CaptureLibrary.shared.save(image, in: directory)
            if UserDefaults.standard.bool(forKey: Self.copyKey) {
                notify(copyToClipboard(image)
                    ? L10n.tr("截图已保存并复制", "Screenshot saved and copied")
                    : L10n.tr("截图已保存，复制失败", "Screenshot saved, but copying failed"))
            } else {
                notify(L10n.tr("已保存 ", "Saved ") + file.name)
            }
        } else {
            guard copyToClipboard(image) else {
                throw CaptureError(L10n.tr("已截图，但写入剪贴板失败。", "Screenshot captured, but could not write to the clipboard."))
            }
            notify(L10n.tr("截图已复制", "Screenshot copied"))
        }
    }

    // Nothing touches the pasteboard until a real image is available.
    func copyToClipboard(_ image: CGImage) -> Bool {
        let board = NSPasteboard.general
        board.clearContents()
        return board.writeObjects([NSImage(cgImage: image, size: .zero)])
    }

    func copyImage(_ file: CaptureFile) {
        guard !busy, !file.recording else { return }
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

    func trash(_ selected: [CaptureFile], from gallery: CaptureSource) {
        guard !busy, !selected.isEmpty, source == gallery else { return }
        busy = true
        Task {
            let count = await CaptureLibrary.shared.trash(selected, from: gallery)
            busy = false
            notify(L10n.format("已移到废纸篓 \(count) 项，跳过 \(selected.count - count) 项",
                           "Moved \(count) to Trash, skipped \(selected.count - count)"))
            refresh()
        }
    }
}
