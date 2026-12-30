import MacCleanKit
import SwiftUI

/// A cancellable overlay that never needs the main window or keyboard focus.
@MainActor
final class CaptureCountdown: NSObject {
    private var cancelled = false

    @objc private func cancel() { cancelled = true }

    static func wait(_ seconds: Int) async throws {
        let token = CaptureCountdown()
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 180, height: 44),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hidesOnDeactivate = false
        panel.isRestorable = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        let background = NSVisualEffectView(frame: panel.contentRect(forFrameRect: panel.frame))
        background.material = .popover
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = 14
        panel.contentView = background
        let label = NSTextField(labelWithString: "")
        label.frame = NSRect(x: 15, y: 13, width: 120, height: 18)
        label.font = .monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
        background.addSubview(label)
        let button = NSButton(image: NSImage.managerSymbol("xmark.circle.fill",
            accessibilityDescription: L10n.tr("取消截图", "Cancel capture")) ?? NSImage(), target: token, action: #selector(cancel))
        button.frame = NSRect(x: 139, y: 7, width: 30, height: 30)
        button.isBordered = false
        background.addSubview(button)
        if let frame = (NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main)?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: frame.midX - 90, y: frame.maxY - 63))
        }
        panel.orderFrontRegardless()
        defer { panel.orderOut(nil) }
        let clock = ContinuousClock()
        let start = clock.now
        for n in 0..<seconds {
            label.stringValue = L10n.format("\(seconds - n) 秒后截图", "Capture in \(seconds - n)s")
            // Poll cancellation without retaining the overlay after the deadline.
            for tick in 1...10 {
                try await clock.sleep(until: start.advanced(by: .milliseconds(n * 1_000 + tick * 100)))
                if token.cancelled { throw CancellationError() }
            }
        }
    }
    /// Position the countdown on the selected display, even if the pointer
    /// has moved to the recording controls on a different one.
    static func beforeRecording(_ target: CaptureTarget, cancelled: () -> Bool) async throws {
        guard let screen = NSScreen.screens.first(where: {
            ($0.deviceDescription[.init("NSScreenNumber")] as? NSNumber)?.uint32Value == target.display
        }) else { throw CaptureError(L10n.tr("显示器已断开，请重新框选。", "Display disconnected. Select again.")) }
        let area = screen.visibleFrame
        let center = target.rect.map {
            CGPoint(x: screen.frame.minX + $0.midX, y: screen.frame.maxY - $0.midY)
        } ?? CGPoint(x: area.midX, y: area.midY)
        let size = RecordingCountdownView.size
        let frame = NSRect(x: min(max(center.x - size.width/2, area.minX), area.maxX - size.width),
                           y: min(max(center.y - size.height/2, area.minY), area.maxY - size.height),
                           width: size.width, height: size.height)
        let panel = RecordingCountdownPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                                             backing: .buffered, defer: false)
        panel.title = L10n.tr("录屏倒计时", "Recording countdown")
        panel.animationBehavior = .none
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hidesOnDeactivate = false
        panel.isRestorable = false
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        let cancel: () -> Void = { [weak panel] in panel?.cancelled = true }
        let view = NSHostingView(rootView: RecordingCountdownView(seconds: 3, cancel: cancel))
        panel.contentView = view
        panel.makeKeyAndOrderFront(nil)
        defer { panel.orderOut(nil) }
        let clock = ContinuousClock()
        let start = clock.now
        for n in 0..<3 {
            if n > 0 { view.rootView = RecordingCountdownView(seconds: 3 - n, cancel: cancel) }
            for tick in 1...20 {
                try await clock.sleep(until: start.advanced(by: .milliseconds(n * 1_000 + tick * 50)))
                if panel.cancelled || cancelled() { throw CancellationError() }
            }
        }
    }
}

private final class RecordingCountdownPanel: NSPanel {
    var cancelled = false
    nonisolated override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { cancelled = true }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { cancelled = true; return }
        super.keyDown(with: event)
    }
}

private struct RecordingCountdownView: View {
    static let size = CGSize(width: 280, height: 214)
    let seconds: Int
    let cancel: () -> Void

    var body: some View {
        VStack(spacing: 11) {
            Label(L10n.tr("即将开始录屏", "Recording starts in"), managerSymbol: "video.fill")
                .font(.system(size: 14, weight: .semibold))
            ZStack {
                Circle().stroke(.white.opacity(0.15), lineWidth: 4)
                Circle().trim(from: 0, to: CGFloat(seconds) / 3)
                    .stroke(Color.red, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(verbatim: String(seconds)).font(.system(size: 44, weight: .bold, design: .rounded))
            }.frame(width: 78, height: 78).padding(.vertical, 2)
            RecordingStopHint()
            Button(action: cancel) {
                Text(L10n.tr("Esc 取消", "Esc to cancel")).font(.system(size: 12, weight: .medium))
                    .padding(.horizontal, 14).frame(height: 28)
                    .background(.white.opacity(0.14), in: Capsule())
                    .contentShape(Capsule())
            }.buttonStyle(.plain).keyboardShortcut(.cancelAction)
        }
        .foregroundStyle(.white)
        .frame(width: Self.size.width, height: Self.size.height)
        .background(Color(red: 0.07, green: 0.09, blue: 0.14, opacity: 0.96), in: RoundedRectangle(cornerRadius: 22))
        .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(.white.opacity(0.22)))
    }
}

/// Results stay in memory and can be edited before explicitly copying them.
@MainActor
final class CaptureTextResult: NSObject, NSWindowDelegate {
    static let shared = CaptureTextResult()
    private var results: [NSPanel] = []

    func show(_ image: CGImage, translate: Bool = false, filename: String? = nil) {
        let translating = translate && DesktopShortcut.textActions.contains(.translate)
        let screen = (NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main)?.visibleFrame
        let size = NSSize(width: min(translating ? 756 : 548, (screen?.width ?? 800) - 20),
                          height: min(translating ? 420 : 380, (screen?.height ?? 600) - 64))
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                            styleMask: [.nonactivatingPanel, .titled, .closable, .resizable],
                            backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.isRestorable = false
        panel.identifier = CaptureManager.overlayID
        let suffix = filename.map { " — " + $0 } ?? ""
        let translationTitle = filename == nil ? L10n.tr("截图翻译", "Screenshot translation") :
            L10n.tr("图片翻译", "Image translation") + suffix
        panel.title = translating ? translationTitle : L10n.tr("提取文字", "Extract text") + suffix
        panel.delegate = self
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.collectionBehavior = [.fullScreenAuxiliary, .moveToActiveSpace]
        panel.contentView = NSHostingView(rootView: TranscriptEditor(image: image, translating: translating, expand: { [weak panel] in
            guard let panel, let area = panel.screen?.visibleFrame ?? screen else { return }
            panel.title = translationTitle
            let width = min(max(756, panel.frame.width), area.width - 20)
            var frame = panel.frame
            frame.origin.x = max(area.minX, min(area.maxX - width, frame.midX - width / 2))
            frame.size.width = width
            panel.setFrame(frame, display: true)
        }, close: { [weak panel] in panel?.close() }))
        panel.setContentSize(size)
        if let bounds = screen {
            let offset = CGFloat(results.count % 5) * 18
            panel.setFrameOrigin(NSPoint(x: min(bounds.maxX - panel.frame.width, bounds.midX - panel.frame.width / 2 + offset),
                                         y: max(bounds.minY, bounds.midY - panel.frame.height / 2 - offset)))
        }
        results.append(panel)
        panel.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        guard let panel = notification.object as? NSPanel else { return }
        panel.contentView = nil
        results.removeAll { $0 === panel }
    }
}

private struct TranscriptEditor: View {
    let image: CGImage
    @State var translating: Bool
    let expand: () -> Void
    let close: () -> Void
    @State private var translation = ""
    @State private var mode = TextEngine.quick
    @State private var results: [TextEngine: Transcript] = [:]
    @State private var recognitionError: String?
    @State private var failed = false

    private var result: Transcript? { results[mode] }
    private var text: String { result?.text ?? "" }
    private var busy: Bool { result == nil && recognitionError == nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Label(translating ? L10n.tr("本机翻译", "On-device translation") : L10n.tr("本机识别", "On-device OCR"),
                      managerSymbol: translating ? DesktopShortcut.translate.icon : "text.viewfinder")
                    .font(.headline)
                Spacer()
                if #available(macOS 15, *) {
                    if !translating {
                        Button {
                            expand()
                            translating = true
                        } label: {
                            Label(L10n.tr("翻译", "Translate"), managerSymbol: DesktopShortcut.translate.icon)
                        }
                        .buttonStyle(ToolActionStyle(.secondary, compact: true))
                        .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    ToolFilter(title: L10n.tr("识别引擎", "OCR engine"), selection: $mode, options: [
                        .init(.quick, L10n.tr("快速", "Quick"), "bolt"),
                        .init(.system, L10n.tr("系统", "System"), "text.viewfinder")
                    ]).frame(width: 152)
                    .help(L10n.tr("快速模式优先使用 PaddleOCR。可切换至系统 Vision 复核，保留两份编辑结果。",
                                  "Quick uses PaddleOCR when possible. Switch to Vision to compare. Edits are kept separately."))
                }
            }
            if result?.partial == true {
                Label(L10n.tr("部分区域未识别，可切换到「系统」复核。", "Some regions were skipped. Choose System to review the full image."),
                      managerSymbol: "exclamationmark.triangle")
                    .font(.callout).foregroundStyle(.orange)
            }
            if #available(macOS 15, *), translating {
                CaptureTranslationPane(text: text, waiting: busy, translation: $translation, original: original)
            } else {
                original
            }
            HStack(spacing: 8) {
                if failed {
                    Text(L10n.tr("复制失败", "Unable to copy")).foregroundStyle(.red)
                } else if let result {
                    VStack(alignment: .leading, spacing: 3) {
                        let name = result.engine == .quick ? "PaddleOCR" : "Vision"
                        Text(verbatim: name + " · " + L10n.format("\(result.milliseconds) 毫秒", "\(result.milliseconds) ms"))
                        Text(L10n.format("\(text.count) 个字符", "\(text.count) characters"))
                    }
                    .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                }
                Spacer()
                Button(L10n.tr("关闭", "Close"), action: close)
                    .buttonStyle(ToolActionStyle(.secondary)).keyboardShortcut(.cancelAction)
                if translating {
                    Button(L10n.tr("复制原文", "Copy original")) { copy(text) }
                        .buttonStyle(ToolActionStyle(.secondary)).disabled(text.isEmpty)
                }
                Button { copy(translating ? translation : text) } label: {
                    Label(translating ? L10n.tr("复制译文", "Copy translation") : L10n.tr("复制全文", "Copy all"),
                          managerSymbol: "doc.on.doc")
                }
                .buttonStyle(ToolActionStyle(.primary))
                .keyboardShortcut("c", modifiers: [.command, .shift])
                .disabled(translating ? translation.isEmpty : text.isEmpty)
            }
        }
        .padding(17).frame(minWidth: translating ? 516 : 424, minHeight: translating ? 312 : 235)
        .task(id: mode) {
            let requested = mode
            recognitionError = nil
            failed = false
            guard results[requested] == nil else { return }
            do {
                let output = try await CaptureOCR.shared.recognize(image, using: requested)
                guard !Task.isCancelled, mode == requested else { return }
                results[requested] = output
                if requested == .quick && output.engine == .system && results[.system] == nil {
                    results[.system] = output
                }
            } catch {
                guard !Task.isCancelled, mode == requested else { return }
                recognitionError = error.localizedDescription
            }
        }
    }

    private func copy(_ value: String) {
        guard !value.isEmpty else { return }
        let board = NSPasteboard.general
        board.clearContents()
        if board.setString(value, forType: .string) { close() } else { failed = true }
    }

    private var original: some View {
        TextEditor(text: Binding(get: { text }, set: { results[mode]?.text = $0 }))
            .font(.body)
            .disabled(busy || recognitionError != nil)
            .scrollContentBackground(.hidden)
            .padding(11).toolSurface()
            .overlay {
                if busy {
                    TaskActivity(L10n.tr("正在本机识别文字…", "Recognizing text on this Mac…"))
                        .frame(maxWidth: 320).padding(.horizontal, 14)
                } else if text.isEmpty {
                    Text(recognitionError ?? L10n.tr("没有识别到文字", "No text detected"))
                        .foregroundStyle(.secondary).padding().allowsHitTesting(false)
                }
            }
            .taskStage(busy)
    }
}
