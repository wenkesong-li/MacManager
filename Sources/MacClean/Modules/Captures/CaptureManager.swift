import AppKit
import Observation
import UniformTypeIdentifiers
import MacCleanKit

@MainActor
@Observable
final class CaptureManager {
    static let shared = CaptureManager()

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

    func capture(_ mode: CaptureMode, edit: Bool? = nil, tool: MarkupTool? = nil) {
        let annotate = edit ?? (UserDefaults.standard.object(forKey: Self.editKey) as? Bool ?? true)
        beginCapture {
            if mode == .region && annotate {
                try await self.selectAndEdit(tool: tool, recording: false)
                return
            }
            let image = try await CaptureSelection().image(mode)
            if annotate { CaptureEditor.shared.show(image) }
            else { try await self.output(image) }
        }
    }

    func record(_ mode: CaptureMode) {
        guard !busy else { return }
        ScreenRecorder.shared.showPage(true)
        beginCapture(forRecording: true) {
            if mode == .region {
                try await self.selectAndEdit(tool: nil, recording: true)
            } else {
                let target = try await CaptureSelection().videoTarget(mode)
                try await self.record(target)
            }
        }
    }

    private func selectAndEdit(tool: MarkupTool?, recording: Bool) async throws {
        let (document, action, target) = try await CaptureSelection().annotate(tool: tool, recording: recording)
        if action == .record { try await record(target) }
        else { await completeSelection(document, action: action) }
    }

    private func record(_ target: CaptureTarget) async throws {
        let file = try await ScreenRecorder.shared.run(target)
        notify(L10n.tr("录屏已保存 ", "Recording saved ") + file.lastPathComponent)
        if !ScreenRecorder.shared.warning.isEmpty { ManagerStatus.shared.open(.captures) }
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
            case .ocr: CaptureTextResult.shared.show(image)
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

    func palette(_ file: CaptureFile? = nil) {
        process(file) { image in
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

    func pin(_ file: CaptureFile? = nil) {
        process(file) { image in CapturePins.shared.show(image) }
    }

    func recognize(_ file: CaptureFile? = nil) {
        process(file) { image in CaptureTextResult.shared.show(image) }
    }

    private typealias ImageAction = @MainActor (CGImage) -> Void

    private func process(_ file: CaptureFile?, action: @escaping ImageAction) {
        guard !busy else { return }
        guard let file else {
            beginCapture {
                let image = try await CaptureSelection().image()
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

    // Keep other apps usable during selection. Hide our main window, pins
    // and OCR results, and restore them without stealing focus on success.
    private func beginCapture(forRecording: Bool = false, _ action: @escaping @MainActor () async throws -> Void) {
        guard !busy, !CapturePermission.shared.checking else { return }
        busy = true
        notice = ""
        MenuShelf.shared.dismiss()
        let windows = NSApp.windows.filter {
            $0.isVisible && ($0.identifier == Self.overlayID || (!($0 is NSPanel) && $0.level == .normal))
        }
        let wasKey = windows.first(where: \.isKeyWindow)
        windows.forEach { $0.orderOut(nil) }
        Task {
            defer {
                busy = false
                for window in windows where !window.isVisible { window.orderFront(nil) }
                if NSApp.isActive && NSApp.keyWindow == nil { wasKey?.makeKey() }
                refresh()
            }
            do {
                let seconds = UserDefaults.standard.integer(forKey: Self.delayKey)
                if !forRecording, Self.delayChoices.contains(seconds), seconds > 0 {
                    try await CaptureCountdown.wait(seconds)
                }
                try await Task.sleep(for: .milliseconds(300))
                try await action()
            } catch {
                if CapturePermission.isCancelled(error) {
                    notify(forRecording ? L10n.tr("已取消录屏", "Recording cancelled") : L10n.tr("已取消截图", "Screenshot cancelled"))
                    return
                }
                if !CapturePermission.shared.recordDenial(error) {
                    notify(error.localizedDescription)
                }
                if source == nil || !windows.contains(where: { $0.identifier != Self.overlayID }) {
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
            notify(L10n.tr("已移到废纸篓 \(count) 项，跳过 \(selected.count - count) 项",
                           "Moved \(count) to Trash, skipped \(selected.count - count)"))
            refresh()
        }
    }
}
