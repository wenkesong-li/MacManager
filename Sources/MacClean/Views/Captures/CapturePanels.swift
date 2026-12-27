import MacCleanKit
import SwiftUI

/// A cancellable overlay that never needs the main window or keyboard focus.
@MainActor
final class CaptureCountdown: NSObject {
    private var cancelled = false

    @objc private func cancel() { cancelled = true }

    static func wait(_ seconds: Int, recording: Bool = false) async throws {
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
        let button = NSButton(image: NSImage(systemSymbolName: "xmark.circle.fill",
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
            label.stringValue = recording ? L10n.tr("\(seconds - n) 秒后录屏", "Record in \(seconds - n)s") : L10n.tr("\(seconds - n) 秒后截图", "Capture in \(seconds - n)s")
            // Poll cancellation without retaining the overlay after the deadline.
            for tick in 1...10 {
                try await clock.sleep(until: start.advanced(by: .milliseconds(n * 1_000 + tick * 100)))
                if token.cancelled { throw CancellationError() }
            }
        }
    }
}

/// Results stay in memory and can be edited before explicitly copying them.
@MainActor
final class CaptureTextResult: NSObject, NSWindowDelegate {
    static let shared = CaptureTextResult()
    private var results: [NSPanel] = []

    func show(_ image: CGImage) {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 480, height: 345),
                            styleMask: [.nonactivatingPanel, .titled, .closable, .resizable],
                            backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.isRestorable = false
        panel.identifier = CaptureManager.overlayID
        panel.title = L10n.tr("识别文字", "Recognized text")
        panel.delegate = self
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.collectionBehavior = [.fullScreenAuxiliary, .moveToActiveSpace]
        panel.contentView = NSHostingView(rootView: TranscriptEditor(image: image) { [weak panel] in panel?.close() })
        panel.setContentSize(NSSize(width: 480, height: 345))
        if let bounds = (NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main)?.visibleFrame {
            let offset = CGFloat(results.count % 5) * 18
            panel.setFrameOrigin(NSPoint(x: bounds.midX - panel.frame.width / 2 + offset,
                                         y: bounds.midY - panel.frame.height / 2 - offset))
        }
        results.append(panel)
        panel.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        guard let panel = notification.object as? NSPanel else { return }
        results.removeAll { $0 === panel }
    }
}

private struct TranscriptEditor: View {
    @State var image: CGImage?
    let close: () -> Void
    @State private var text = ""
    @State private var recognitionError: String?
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(L10n.tr("本机识别", "On-device recognition"), systemImage: "text.viewfinder")
                    .font(.headline)
                Spacer()
                Text(L10n.tr("\(text.count) 个字符", "\(text.count) characters"))
                    .monospacedDigit().foregroundStyle(.secondary)
            }
            TextEditor(text: $text)
                .font(.body)
                .disabled(image != nil)
                .scrollContentBackground(.hidden)
                .padding(11).toolSurface()
                .overlay {
                    if image != nil {
                        ProgressView(L10n.tr("正在本机识别文字…", "Recognizing text on this Mac…"))
                    } else if text.isEmpty {
                        Text(recognitionError ?? L10n.tr("没有识别到文字", "No text detected"))
                            .foregroundStyle(.secondary).padding().allowsHitTesting(false)
                    }
                }
            HStack {
                if failed { Text(L10n.tr("复制失败", "Unable to copy")).foregroundStyle(.red) }
                Spacer()
                Button(L10n.tr("关闭", "Close"), action: close)
                    .buttonStyle(ToolActionStyle(.secondary)).keyboardShortcut(.cancelAction)
                Button {
                    let board = NSPasteboard.general
                    board.clearContents()
                    if board.setString(text, forType: .string) { close() } else { failed = true }
                } label: {
                    Label(L10n.tr("复制全文", "Copy all"), systemImage: "doc.on.doc")
                }
                .buttonStyle(ToolActionStyle(.primary))
                .keyboardShortcut("c", modifiers: [.command, .shift]).disabled(text.isEmpty)
            }
        }
        .padding(17).frame(minWidth: 370, minHeight: 225)
        .task {
            guard let source = image else { return }
            do {
                text = try await CaptureLibrary.shared.recognize(source)
            } catch is CancellationError {
                return
            } catch {
                recognitionError = error.localizedDescription
            }
            image = nil
        }
    }
}
