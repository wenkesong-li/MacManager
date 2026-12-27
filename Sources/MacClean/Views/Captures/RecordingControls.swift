import SwiftUI
import AppKit
import MacCleanKit

@MainActor
final class RecordingControls: NSObject {
    static let shared = RecordingControls()
    private var overlay: NSPanel?
    private var indicator: NSStatusItem?

    func show(on display: CGDirectDisplayID) {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 244, height: 48),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.title = L10n.tr("录屏控制", "Recording controls")
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isRestorable = false
        panel.level = .floating
        panel.contentView = NSHostingView(rootView: RecordingHUD())
        if let frame = (NSScreen.screens.first {
            ($0.deviceDescription[.init("NSScreenNumber")] as? NSNumber)?.uint32Value == display
        } ?? NSScreen.main)?.visibleFrame {
            panel.setFrameOrigin(CGPoint(x: frame.midX - 122, y: frame.maxY - 65))
        }
        overlay = panel
        panel.orderFrontRegardless()
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.target = self
        item.button?.action = #selector(stop)
        let title = L10n.tr("停止录屏", "Stop recording")
        item.button?.image = NSImage(systemSymbolName: "stop.circle.fill", accessibilityDescription: title)
        item.button?.contentTintColor = .systemRed
        item.button?.toolTip = title
        indicator = item
    }

    @objc private func stop() { ScreenRecorder.shared.stop() }

    func hide() {
        overlay?.orderOut(nil)
        overlay = nil
        if let indicator { NSStatusBar.system.removeStatusItem(indicator) }
        indicator = nil
    }
}

private struct RecordingHUD: View {
    private let recorder = ScreenRecorder.shared
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "line.3.horizontal").foregroundStyle(.secondary)
            if recorder.active {
                Circle().fill(recorder.paused ? Color.orange : .red).frame(width: 9, height: 9)
                Text(recorder.elapsedLabel).monospacedDigit().font(.system(size: 15, weight: .semibold))
                Divider().frame(height: 20)
                Button { recorder.pauseOrResume() } label: {
                    Image(systemName: recorder.paused ? "play.fill" : "pause.fill")
                        .frame(width: 30, height: 30).contentShape(Rectangle())
                }.accessibilityLabel(recorder.paused ? L10n.tr("继续录制", "Resume recording") : L10n.tr("暂停录制", "Pause recording"))
                Button { recorder.stop() } label: {
                    Image(systemName: "stop.fill").foregroundStyle(.white).frame(width: 30, height: 30)
                        .background(.red, in: Circle()).contentShape(Circle())
                }.accessibilityLabel(L10n.tr("停止录屏", "Stop recording"))
            } else {
                ProgressView().controlSize(.small)
                Text(recorder.phase == .finishing ? L10n.tr("正在保存录屏", "Saving recording") : L10n.tr("正在准备录屏", "Preparing recording"))
            }
        }
        .buttonStyle(.plain)
        .frame(width: 244, height: 48)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(.primary.opacity(0.09)))
    }
}

struct RecordingSoundPicker: View {
    @Bindable var recorder = ScreenRecorder.shared
    var body: some View {
        Menu {
            Picker(L10n.tr("声音来源", "Audio source"), selection: $recorder.sound) {
                ForEach(RecordingSound.choices) { option in
                    Label(option.title, systemImage: option.icon).tag(option)
                }
            }.pickerStyle(.inline)
        } label: {
            Label(recorder.audio.title, systemImage: recorder.audio.icon)
        }.fixedSize().disabled(recorder.gif)
    }
}

struct RecordingStrip: View {
    @Bindable var document: MarkupDocument
    let begin: () -> Void
    let cancel: () -> Void
    @Bindable private var recorder = ScreenRecorder.shared

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 9) {
                Button {
                    document.recording = false
                } label: {
                    Label(L10n.tr("截图", "Image"), systemImage: "chevron.left")
                }.buttonStyle(.plain).padding(.trailing, 6)
                Divider().frame(height: 18)
                Picker(L10n.tr("格式", "Format"), selection: $recorder.gif) {
                    Text("MP4").tag(false)
                    Text("GIF").tag(true)
                }.pickerStyle(.segmented).labelsHidden().frame(width: 112)
                RecordingSoundPicker()
                Toggle(isOn: $recorder.cursor) {
                    Image(systemName: "cursorarrow").frame(width: 18)
                }.toggleStyle(.button).help(L10n.tr("显示鼠标指针", "Show pointer"))
                    .accessibilityLabel(L10n.tr("显示鼠标指针", "Show pointer"))
                Toggle(isOn: $recorder.countdown) {
                    Label("3s", systemImage: "timer")
                }.toggleStyle(.button).help(L10n.tr("录制前倒计时", "Countdown before recording"))
                Spacer(minLength: 3)
                Button(action: cancel) {
                    Image(systemName: "xmark").frame(width: 25, height: 28).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel(L10n.tr("取消录屏", "Cancel recording"))
                Button(action: begin) {
                    Label(L10n.tr("开始录制", "Record"), systemImage: "record.circle")
                }.buttonStyle(.borderedProminent).tint(.red).controlSize(.large)
            }.frame(height: 48)
            Divider()
            HStack {
                if let target = document.target, target.followsWindow {
                    Toggle(target.label, isOn: $document.followWindow).toggleStyle(.switch).controlSize(.mini)
                        .help(L10n.tr("关闭后改为录制屏幕上的固定位置", "Turn off to record a fixed display region"))
                } else {
                    Label(L10n.tr("固定区域", "Fixed area"), systemImage: "viewfinder")
                }
                Text(document.dimensions).monospacedDigit()
                Spacer()
                Text(recorder.gif ? L10n.tr("静音 · 10 帧/秒 · 最长 60 秒", "Mute · 10 fps · 60s limit")
                     : L10n.tr("最高 \(recorder.longestEdge) px · \(recorder.fps) 帧/秒", "Up to \(recorder.longestEdge) px · \(recorder.fps) fps"))
            }.font(.callout).foregroundStyle(.secondary).lineLimit(1).frame(height: 36)
        }.padding(.horizontal, 16)
    }
}
