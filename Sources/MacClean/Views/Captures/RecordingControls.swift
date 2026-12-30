import SwiftUI
import AppKit
import MacCleanKit

@MainActor
final class RecordingControls: NSObject {
    static let shared = RecordingControls()
    private var overlay: NSPanel?
    private var indicator: NSStatusItem?

    func show(on display: CGDirectDisplayID) {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 268, height: 76),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.title = L10n.tr("录屏控制", "Recording controls")
        panel.animationBehavior = .none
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
            panel.setFrameOrigin(CGPoint(x: frame.midX - panel.frame.width / 2, y: frame.maxY - panel.frame.height - 14))
        }
        overlay = panel
        panel.orderFrontRegardless()
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.target = self
        item.button?.action = #selector(stop)
        let title = L10n.tr("停止录屏", "Stop recording")
        item.button?.image = NSImage.managerSymbol("stop.circle.fill", accessibilityDescription: title)
        item.button?.contentTintColor = .systemRed
        item.button?.setAccessibilityLabel(title)
        item.button?.toolTip = ShortcutCenter.shared.hint(.stopRecord, label: title)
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

struct RecordingStopHint: View {
    private let shortcuts = ShortcutCenter.shared
    var body: some View {
        HStack(spacing: 7) {
            if let binding = shortcuts.active(.stopRecord) {
                Text(verbatim: binding.display)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .padding(.horizontal, 7).frame(height: 21)
                    .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 5))
                    .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(.white.opacity(0.25)))
                Text(L10n.tr("停止录屏", "Stop recording"))
            } else {
                Text(shortcuts.preference(.stopRecord).enabled
                     ? L10n.tr("快捷键不可用 · 点击红色按钮停止", "Key unavailable · Use the red stop button")
                     : L10n.tr("点击红色按钮停止录屏", "Use the red button to stop"))
            }
        }
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(.white)
        .lineLimit(1)
        .minimumScaleFactor(0.85)
    }
}

private struct RecordingHUD: View {
    @ObservedObject var language = InterfaceLanguage.shared
    private let recorder = ScreenRecorder.shared
    var body: some View {
        VStack(spacing: 2) {
            controls
            if recorder.active { RecordingStopHint() }
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .frame(width: 268, height: 76)
        .environment(\.layoutDirection, language.resolved.isRightToLeft ? .rightToLeft : .leftToRight)
        .background(Color(red: 0.07, green: 0.09, blue: 0.14, opacity: 0.96), in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.white.opacity(0.2)))
    }

    private var controls: some View {
        HStack(spacing: 10) {
            ManagerSymbol("line.3.horizontal").foregroundStyle(.secondary)
                .frame(width: 26, height: 34)
                .overlay { PanelDragHandle() }
                .help(L10n.tr("拖动录屏控制条", "Drag recording controls"))
            if recorder.active {
                Circle().fill(recorder.paused ? Color.orange : .red).frame(width: 9, height: 9)
                Text(recorder.elapsedLabel).monospacedDigit().font(.system(size: 15, weight: .semibold))
                Divider().frame(height: 20)
                let pause = recorder.paused ? L10n.tr("继续录制", "Resume recording") : L10n.tr("暂停录制", "Pause recording")
                Button { recorder.pauseOrResume() } label: {
                    ManagerSymbol(recorder.paused ? "play.fill" : "pause.fill")
                        .frame(width: 30, height: 30).contentShape(Rectangle())
                }.accessibilityLabel(pause).help(pause)
                Button { recorder.stop() } label: {
                    ManagerSymbol("stop.fill").foregroundStyle(.white).frame(width: 30, height: 30)
                        .background(.red, in: Circle()).contentShape(Circle())
                }.accessibilityLabel(L10n.tr("停止录屏", "Stop recording"))
                    .help(ShortcutCenter.shared.hint(.stopRecord, label: L10n.tr("停止录屏", "Stop recording")))
            } else {
                TaskSpinner(size: 16)
                Text(recorder.phase == .finishing ? L10n.tr("正在保存录屏", "Saving recording") : L10n.tr("正在准备录屏", "Preparing recording"))
                    .lineLimit(2).minimumScaleFactor(0.86)
                if recorder.phase == .preparing {
                    Button {
                        if recorder.phase == .preparing { recorder.stop() }
                    } label: {
                        ManagerSymbol("xmark.circle").frame(width: 28, height: 30).contentShape(Rectangle())
                    }
                    .accessibilityLabel(L10n.tr("取消录屏", "Cancel recording"))
                    .help(L10n.tr("取消录屏", "Cancel recording"))
                }
            }
        }
        .frame(height: 36)
    }
}

struct RecordingFrameRatePicker: View {
    @Bindable private var recorder = ScreenRecorder.shared
    var body: some View {
        Picker(L10n.tr("帧率", "Frame rate"), selection: $recorder.fps) {
            ForEach(recorder.frameRates, id: \.self) { Text(L10n.format("\($0) 帧/秒", "\($0) fps")).tag($0) }
        }
        .pickerStyle(.menu).fixedSize()
        .help(L10n.tr("设置当前格式的最高帧率，静止画面会减少重复帧。", "Set the maximum frame rate for this format. Static frames are held."))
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
        .accessibilityLabel(L10n.tr("声音来源", "Audio source"))
        .accessibilityValue(recorder.audio.title)
        .help(L10n.tr("声音来源", "Audio source") + " · " + recorder.audio.title)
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
                ToolFilter(title: L10n.tr("视频格式", "Format"), selection: $recorder.gif, options: [
                    .init(false, "MP4", "film"), .init(true, "GIF", "photo.stack")
                ]).frame(width: 112)
                ViewThatFits(in: .horizontal) {
                    RecordingSoundPicker()
                    RecordingSoundPicker().labelStyle(.iconOnly)
                }
                Toggle(isOn: $recorder.cursor) {
                    ManagerSymbol("cursorarrow").frame(width: 18)
                }.toggleStyle(.button).help(L10n.tr("显示鼠标指针", "Show pointer"))
                    .accessibilityLabel(L10n.tr("显示鼠标指针", "Show pointer"))
                Toggle(isOn: $recorder.countdown) {
                    Label(L10n.tr("3 秒", "3s"), managerSymbol: "timer")
                }.toggleStyle(.button).help(L10n.tr("录制前倒计时", "Countdown before recording"))
                    .accessibilityLabel(L10n.tr("录制前倒计时", "Countdown before recording"))
                Toggle(isOn: $recorder.copyAfterRecording) {
                    ViewThatFits(in: .horizontal) {
                        Label(L10n.tr("自动复制", "Auto-copy"), managerSymbol: "doc.on.clipboard").fixedSize()
                        ManagerSymbol("doc.on.clipboard")
                    }
                }.toggleStyle(.button)
                    .accessibilityLabel(L10n.tr("录屏保存后自动复制文件到剪贴板", "Copy the file after recording"))
                    .help(L10n.tr("保存后自动复制录屏文件，按 ⌘V 粘贴。", "Copy the saved recording file for pasting with ⌘V."))
                Spacer(minLength: 3)
                Button(action: cancel) {
                    ManagerSymbol("xmark").frame(width: 25, height: 28).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel(L10n.tr("取消录屏", "Cancel recording"))
                    .help(L10n.tr("取消录屏", "Cancel recording"))
                Button(action: begin) {
                    Label(L10n.tr("开始录制", "Record"), managerSymbol: "record.circle")
                }.buttonStyle(.borderedProminent).tint(.red).controlSize(.large)
                    .disabled(!document.canRecordArea || document.hasAnnotations)
            }.frame(height: 48)
            Divider()
            HStack {
                if let target = document.target, target.followsWindow {
                    Toggle(target.label, isOn: $document.followWindow).toggleStyle(.switch).controlSize(.mini)
                        .help(L10n.tr("关闭后改为录制屏幕上的固定位置", "Turn off to record a fixed display region"))
                } else {
                    Label(L10n.tr("固定区域", "Fixed area"), managerSymbol: "viewfinder")
                }
                Text(document.dimensions).monospacedDigit()
                Spacer()
                if !document.canRecordArea {
                    Text(L10n.tr("选区太小，请放大后录制", "Enlarge the selection to record")).foregroundStyle(.orange)
                } else {
                    Text(recorder.gif ? L10n.tr("静音 · 最长 60 秒", "Silent · 60s limit")
                         : L10n.format("最高 \(recorder.longestEdge) px", "Up to \(recorder.longestEdge) px"))
                }
                RecordingFrameRatePicker().labelsHidden().controlSize(.small)
            }.font(.callout).foregroundStyle(.secondary).lineLimit(1).frame(height: 36)
        }.padding(.horizontal, 16)
    }
}
