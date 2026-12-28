import AppKit
import MacCleanKit
import Observation
@preconcurrency import AVFoundation
@preconcurrency import ScreenCaptureKit

enum RecordingSound: String, CaseIterable, Identifiable {
    case silent, system, microphone
    var id: String { rawValue }
    var title: String {
        switch self {
        case .silent: L10n.tr("静音", "Mute")
        case .system: L10n.tr("系统声音", "System audio")
        case .microphone: L10n.tr("麦克风", "Microphone")
        }
    }
    var icon: String {
        switch self {
        case .silent: "speaker.slash"
        case .system: "speaker.wave.2"
        case .microphone: "mic"
        }
    }
    static var choices: [Self] {
        if #available(macOS 15, *) { return allCases }
        return [.silent, .system]
    }
}

@MainActor @Observable
final class ScreenRecorder {
    static let shared = ScreenRecorder()
    enum Phase { case idle, preparing, recording, paused, finishing }
    private(set) var phase = Phase.idle
    private(set) var elapsed = 0
    private(set) var lastSaved: URL?
    private(set) var location = UserDefaults.standard.url(forKey: "recorder.folder")?.resolvingSymlinksInPath() ?? defaultLocation
    static var defaultLocation: URL { URL.moviesDirectory.appending(path: "Mac Manager", directoryHint: .isDirectory) }
    var gif = UserDefaults.standard.bool(forKey: "recorder.gif") {
        didSet { UserDefaults.standard.set(gif, forKey: "recorder.gif") }
    }
    static let movieRates = [15, 30, 60]
    static let gifRates = [10, 15, 20, 25, 30]
    private var gifFPS = gifRates.first { $0 == UserDefaults.standard.integer(forKey: "recorder.gifFPS") } ?? 30 {
        didSet { UserDefaults.standard.set(gifFPS, forKey: "recorder.gifFPS") }
    }
    private var movieFPS = movieRates.first { $0 == UserDefaults.standard.integer(forKey: "recorder.fps") } ?? 30 {
        didSet { UserDefaults.standard.set(movieFPS, forKey: "recorder.fps") }
    }
    var frameRates: [Int] { gif ? Self.gifRates : Self.movieRates }
    var fps: Int {
        get { gif ? gifFPS : movieFPS }
        set {
            guard phase == .idle, frameRates.contains(newValue) else { return }
            if gif { gifFPS = newValue } else { movieFPS = newValue }
        }
    }
    var longestEdge = [1280, 1920, 3840].first { $0 == UserDefaults.standard.integer(forKey: "recorder.resolution") } ?? 3840 {
        didSet { UserDefaults.standard.set(longestEdge, forKey: "recorder.resolution") }
    }
    var cursor = UserDefaults.standard.object(forKey: "recorder.cursor") as? Bool ?? true {
        didSet { UserDefaults.standard.set(cursor, forKey: "recorder.cursor") }
    }
    var clicks = UserDefaults.standard.bool(forKey: "recorder.clicks") {
        didSet { UserDefaults.standard.set(clicks, forKey: "recorder.clicks") }
    }
    var sound = RecordingSound.choices.first { $0.rawValue == UserDefaults.standard.string(forKey: "recorder.audio") } ?? .silent {
        didSet { UserDefaults.standard.set(sound.rawValue, forKey: "recorder.audio") }
    }
    var countdown = UserDefaults.standard.object(forKey: "recorder.countdown") as? Bool ?? true {
        didSet { UserDefaults.standard.set(countdown, forKey: "recorder.countdown") }
    }
    var copyAfterRecording = UserDefaults.standard.object(forKey: "recorder.copyAfterRecording") as? Bool ?? true {
        didSet { UserDefaults.standard.set(copyAfterRecording, forKey: "recorder.copyAfterRecording") }
    }
    private(set) var targetName = ""
    private(set) var warning = ""
    private(set) var recordingPage = false
    var active: Bool { phase == .recording || phase == .paused }
    var paused: Bool { phase == .paused }
    var elapsedLabel: String { String(format: "%02d:%02d:%02d", elapsed/3600, (elapsed/60)%60, elapsed%60) }
    var audio: RecordingSound { gif ? .silent : sound }
    var format: String { gif ? "GIF" : "MP4" }
    @ObservationIgnored private var pendingStop: CheckedContinuation<Void, Never>?
    @ObservationIgnored private var encoder: RecordingWriter?
    @ObservationIgnored private var interrupt: String?
    @ObservationIgnored private var cancelledBeforeStart = false
    @ObservationIgnored private var session: UUID?
    @ObservationIgnored private var activity: NSObjectProtocol?
    private var start = 0.0
    private var duration = 0.0

    func showPage(_ recording: Bool) { recordingPage = recording }

    func chooseFolder() {
        guard phase == .idle else { return }
        let picker = NSOpenPanel()
        picker.canChooseFiles = false
        picker.canChooseDirectories = true
        picker.canCreateDirectories = true
        picker.directoryURL = location
        picker.prompt = L10n.tr("选择录屏目录", "Select recording folder")
        if picker.runModal() == .OK, let folder = picker.url {
            location = folder.resolvingSymlinksInPath()
            UserDefaults.standard.set(folder, forKey: "recorder.folder")
        }
    }

    func pauseOrResume() {
        guard active else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if !paused {
            duration += now - start
            phase = .paused
        } else {
            start = now
            phase = .recording
        }
        encoder?.setPaused(paused)
    }

    func stop() {
        if phase == .preparing { cancelledBeforeStart = true; return }
        guard active else { return }
        encoder?.markStopped()
        phase = .finishing
        pendingStop?.resume()
        pendingStop = nil
    }

    private func startTimer() -> Task<Void, Never> {
        Task {
            while active && !Task.isCancelled {
                elapsed = Int(duration + (paused ? 0 : ProcessInfo.processInfo.systemUptime - start))
                if gif && elapsed >= AnimatedRecording.limit { stop(); return }
                do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
            }
        }
    }

    // Never turn losing a window into a full-display recording.
    private func source(_ target: CaptureTarget) async throws -> (SCContentFilter, SCStreamConfiguration, CGSize, CGRect?) {
        let content = try await CapturePermission.shared.content()
        let filter: SCContentFilter
        let config = SCStreamConfiguration()
        var crop: CGRect?
        if let selected = target.window {
            guard let window = content.windows.first(where: {
                $0.windowID == selected.id && $0.owningApplication?.processID == selected.pid
            }) else { throw CaptureError(L10n.tr("录制窗口已关闭，请重新选择。", "The selected window has closed.")) }
            filter = SCContentFilter(desktopIndependentWindow: window)
            config.ignoreShadowsSingleWindow = true
            if let box = target.rect, box != selected.frame {
                let source = selected.frame
                guard source.contains(box) else { throw CaptureError(L10n.tr("选区超出窗口。", "Selection outside the window.")) }
                crop = CGRect(x: (box.minX-source.minX)/source.width, y: (box.minY-source.minY)/source.height,
                              width: box.width/source.width, height: box.height/source.height)
            }
        } else {
            guard let display = content.displays.first(where: { $0.displayID == target.display }) else {
                throw CaptureError(L10n.tr("显示器已断开，请重新选择。", "The display has disconnected."))
            }
            let own = content.applications.filter { $0.processID == getpid() }
            let allowed = Set(ManagerStatus.shared.captureWindows.map { CGWindowID($0.windowNumber) })
            let ours = content.windows.filter { $0.owningApplication?.processID == getpid() }
            if own.isEmpty {
                filter = SCContentFilter(display: display, excludingWindows: ours.filter { !allowed.contains($0.windowID) })
            } else {
                filter = SCContentFilter(display: display, excludingApplications: own,
                                         exceptingWindows: ours.filter { allowed.contains($0.windowID) })
            }
            if let rect = target.rect {
                guard CGRect(origin: .zero, size: filter.contentRect.size).contains(rect) else {
                    throw CaptureError(L10n.tr("显示器尺寸已变化，请重新框选。", "The display changed size. Select again."))
                }
                config.sourceRect = rect
            }
        }
        let frame = (target.window == nil ? target.rect?.size : nil) ?? filter.contentRect.size
        let native = CGFloat(filter.pointPixelScale)
        let region = crop?.size ?? CGSize(width: 1, height: 1)
        let longest = max(frame.width*region.width, frame.height*region.height)
        guard min(frame.width*region.width, frame.height*region.height) >= 8 else {
            throw CaptureError(L10n.tr("录制区域太小，请重新框选。", "Choose a larger recording area."))
        }
        let scale = min(native, CGFloat(gif ? 960 : longestEdge)/longest, 6144/max(frame.width, frame.height))
        func even(_ n: CGFloat) -> Int { max(2, Int(n/2)*2) }
        config.width = even(frame.width*scale)
        config.height = even(frame.height*scale)
        let output = CGSize(width: even(CGFloat(config.width)*region.width), height: even(CGFloat(config.height)*region.height))
        config.minimumFrameInterval = CMTime(value: 1, timescale: Int32(fps))
        config.queueDepth = 5
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.showsCursor = cursor
        config.capturesAudio = audio == .system
        config.excludesCurrentProcessAudio = true
        config.sampleRate = 48000
        config.channelCount = 2
        if #available(macOS 15, *) {
            config.showMouseClicks = clicks
            config.captureMicrophone = audio == .microphone
        }
        return (filter, config, output, crop)
    }

    func run(_ target: CaptureTarget) async throws -> URL {
        guard phase == .idle else { throw CancellationError() }
        phase = .preparing
        cancelledBeforeStart = false
        lastSaved = nil
        if !CaptureManager.shared.capturingVisibleWindows { recordingPage = true }
        warning = ""
        interrupt = nil
        targetName = target.label
        elapsed = 0
        let token = UUID()
        session = token
        defer {
            if let activity { ProcessInfo.processInfo.endActivity(activity) }
            activity = nil
            encoder = nil
            session = nil
            phase = .idle
            ShortcutCenter.shared.enableRecordingStop(false)
            RecordingControls.shared.hide()
        }
        if audio == .microphone {
            guard await AVCaptureDevice.requestAccess(for: .audio) else {
                throw CaptureError(L10n.tr("未获得麦克风权限，请在系统设置中允许，或选择静音。", "Allow microphone access in System Settings or use Mute."))
            }
        }
        if location == Self.defaultLocation {
            try FileManager.default.createDirectory(at: location, withIntermediateDirectories: true)
        }
        guard FileManager.default.isWritableFile(atPath: location.path) else {
            throw CaptureError(L10n.tr("无法写入录屏目录，请重新选择文件夹。", "Choose a writable recording folder."))
        }
        ShortcutCenter.shared.enableRecordingStop(true)
        if countdown {
            try await CaptureCountdown.beforeRecording(target) { self.cancelledBeforeStart }
        }
        guard !cancelledBeforeStart else { throw CancellationError() }
        RecordingControls.shared.show(on: target.display)
        let (filter, config, size, crop) = try await source(target)
        guard !cancelledBeforeStart else { throw CancellationError() }
        let work = location.appendingPathComponent(".record-\(token.uuidString).mp4")
        let animation = work.deletingPathExtension().appendingPathExtension("gif")
        let writer = try RecordingWriter(url: work, size: size, crop: crop, fps: fps,
                                         channels: audio == .silent ? 0 : (audio == .system ? 2 : 1)) { [weak self] message in
            Task { @MainActor in
                guard let self, self.session == token, self.phase != .finishing else { return }
                self.interrupt = message
                self.stop()
            }
        }
        encoder = writer
        let stream = SCStream(filter: filter, configuration: config, delegate: writer)
        do {
            try stream.addStreamOutput(writer, type: .screen, sampleHandlerQueue: writer.queue)
            if audio == .system { try stream.addStreamOutput(writer, type: .audio, sampleHandlerQueue: writer.queue) }
            if #available(macOS 15, *), audio == .microphone {
                try stream.addStreamOutput(writer, type: .microphone, sampleHandlerQueue: writer.queue)
            }
            try await stream.startCapture()
            if cancelledBeforeStart {
                try? await stream.stopCapture()
                throw CancellationError()
            }
        } catch {
            writer.discard()
            try? FileManager.default.removeItem(at: work)
            throw error
        }
        activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], reason: "Screen recording")
        start = ProcessInfo.processInfo.systemUptime
        duration = 0
        phase = .recording
        let timer = startTimer()
        if interrupt == nil { await withCheckedContinuation { pendingStop = $0 } }
        timer.cancel()
        phase = .finishing
        ShortcutCenter.shared.enableRecordingStop(false)
        try? await stream.stopCapture()
        do { try await writer.finish() }
        catch {
            try? FileManager.default.removeItem(at: work)
            throw error
        }
        if let interrupt { warning = L10n.tr("录屏中断，已保留可用片段。", "Recording interrupted. Partial video saved.") + " " + interrupt }
        var result = work
        if gif {
            do {
                try await AnimatedRecording.convert(work, to: animation)
                result = animation
            } catch {
                try? FileManager.default.removeItem(at: animation)
                warning = L10n.tr("GIF 转换失败，已保留 MP4。", "GIF export failed. Kept the MP4.")
            }
        }
        let date = Date.now.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false))
            .replacingOccurrences(of: ":", with: "-")
        let destination = location.appendingPathComponent("Mac Manager \(date) \(token.uuidString.prefix(5)).\(result.pathExtension)")
        do { try FileManager.default.moveItem(at: result, to: destination) }
        catch {
            lastSaved = result
            throw CaptureError(L10n.tr("无法重命名，原片保留在 ", "Could not rename. File kept at ") + result.path)
        }
        if result == animation { try? FileManager.default.removeItem(at: work) }
        lastSaved = destination
        return destination
    }
}
