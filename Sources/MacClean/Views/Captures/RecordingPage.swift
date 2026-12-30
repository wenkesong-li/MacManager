import MacCleanKit
import SwiftUI
import AppKit

struct RecordingPage: View {
    @Bindable private var recorder = ScreenRecorder.shared
    private let manager = CaptureManager.shared
    private let shortcuts = ShortcutCenter.shared
    @State private var mode = CaptureMode.region
    @State private var showOptions = false

    var body: some View {
        VStack(spacing: 11) {
            if recorder.active {
                liveControls
            } else if recorder.phase == .finishing || (recorder.phase == .preparing && !manager.capturingVisibleWindows) {
                HStack(spacing: 12) {
                    TaskActivity(recorder.phase == .finishing
                                 ? L10n.tr("正在保存录屏", "Saving recording")
                                 : L10n.tr("正在准备录屏", "Preparing recording"),
                                 detail: recorder.targetName)
                    if recorder.phase == .preparing {
                        Button(L10n.tr("取消录屏", "Cancel recording")) {
                            if recorder.phase == .preparing { recorder.stop() }
                        }
                        .buttonStyle(ToolActionStyle(.secondary)).fixedSize()
                    }
                }
                .padding(14).toolSurface()
            } else {
                setup.disabled(manager.busy || CapturePermission.shared.checking)
            }
            if !recorder.warning.isEmpty {
                Text(recorder.warning).font(.callout).foregroundStyle(.orange).textSelection(.enabled)
            }
            if !manager.notice.isEmpty {
                Text(manager.notice).font(.callout).textSelection(.enabled)
            }
            if let file = recorder.lastSaved, file.lastPathComponent.hasPrefix("."), FileManager.default.fileExists(atPath: file.path) {
                HStack(spacing: 12) {
                    ManagerSymbol("film").font(.title2).foregroundStyle(Color.managerAccent)
                    Text(file.lastPathComponent).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Button(L10n.tr("播放", "Play")) { NSWorkspace.shared.open(file) }
                    Button(L10n.tr("在访达中显示", "Reveal")) { NSWorkspace.shared.activateFileViewerSelecting([file]) }
                }.buttonStyle(ToolActionStyle(.secondary, compact: true)).padding(14).toolSurface()
            }
            CaptureGallery(source: CaptureSource(directory: recorder.location, recordings: true))
                .id(recorder.location)
        }.padding(1)
    }

    private var setup: some View {
        VStack(spacing: 10) {
            HStack(spacing: 7) {
                target(.region, "viewfinder", L10n.tr("框选区域", "Region"), .recordRegion)
                target(.window, "macwindow", L10n.tr("跟随窗口", "Window"), .recordWindow)
                target(.screen, "display", L10n.tr("全屏", "Display"), .recordScreen)
            }
            ToolHeadingLayout(minimumTitleWidth: 180) {
                Text(description).foregroundStyle(Color.managerMuted).font(.callout)
                    .fixedSize(horizontal: false, vertical: true).lineSpacing(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button { showOptions.toggle() } label: {
                    Label(recorder.format + " · " + L10n.format("\(recorder.fps) 帧/秒", "\(recorder.fps) fps"), managerSymbol: "slider.horizontal.3")
                }
                .buttonStyle(ToolActionStyle(.secondary, compact: true)).fixedSize()
                .accessibilityLabel(L10n.tr("录制选项", "Recording options"))
                .accessibilityValue(recorder.format + " · " + L10n.format("\(recorder.fps) 帧/秒", "\(recorder.fps) fps"))
                .help(L10n.tr("设置格式、画质、声音、倒计时和自动复制", "Choose format, quality, audio, countdown and clipboard settings"))
                .popover(isPresented: $showOptions) { settings.frame(width: 570).disabled(manager.busy) }
                Button { manager.record(mode) } label: {
                    Label(mode == .region ? L10n.tr("选择区域", "Select region") :
                        mode == .window ? L10n.tr("选择窗口", "Select window") :
                        L10n.tr("开始录制", "Start recording"), managerSymbol: "record.circle")
                }
                .buttonStyle(ToolActionStyle(.primary)).fixedSize()
            }
        }.padding(13).toolSurface()
    }

    private var liveControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                ManagerSymbol(recorder.paused ? "pause.circle.fill" : "record.circle")
                    .foregroundStyle(recorder.paused ? Color.orange : Color.red)
                Text(recorder.paused ? L10n.tr("已暂停", "Paused") : L10n.tr("录制中", "Recording"))
                    .font(.headline)
                Text(recorder.targetName).font(.callout).lineLimit(1)
                    .truncationMode(.middle).foregroundStyle(Color.managerMuted).help(recorder.targetName)
                Spacer(minLength: 4)
                Text(recorder.elapsedLabel).font(.title3.weight(.medium)).monospacedDigit()
            }
            ToolHeadingLayout(minimumTitleWidth: 85) {
                Button { recorder.pauseOrResume() } label: {
                    Label(recorder.paused ? L10n.tr("继续", "Resume") : L10n.tr("暂停", "Pause"),
                          managerSymbol: recorder.paused ? "play.fill" : "pause.fill")
                }.buttonStyle(ToolActionStyle(.secondary))
                Button { recorder.stop() } label: {
                    Label(shortcuts.hint(.stopRecord, label: L10n.tr("停止录屏", "Stop recording")),
                          managerSymbol: "stop.fill")
                }.buttonStyle(ToolActionStyle(.destructive))
            }
        }.padding(14).toolSurface()
    }

    private var description: String {
        switch mode {
        case .screen: L10n.tr("录制主显示器，悬浮控制条不入镜。", "Record the main display without the floating controls.")
        case .window: L10n.tr("点击窗口录制整个窗口，或在窗口内拖选局部。", "Click a window or drag inside it to follow just that area.")
        case .region: L10n.tr("拖动选框调整范围，确认后开始录制。", "Drag and adjust the selection, then confirm to record.")
        }
    }

    private func target(_ choice: CaptureMode, _ symbol: String, _ label: String, _ action: DesktopShortcut) -> some View {
        let active = mode == choice
        return Button { mode = choice } label: {
            HStack(spacing: 8) {
                ManagerSymbol(symbol).font(.system(size: 16, weight: .medium))
                Text(label).font(.body.weight(.medium)).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                if active { ManagerSymbol("checkmark.circle.fill").font(.callout) }
            }
            .padding(.vertical, 5).padding(.horizontal, 4).frame(maxWidth: .infinity, minHeight: 40)
            .foregroundStyle(active ? Color.managerAccent : Color.primary)
            .background(active ? Color.managerAccent.opacity(0.10) : Color.managerCanvas, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(active ? Color.managerAccent.opacity(0.6) : .clear, lineWidth: 1))
            .modifier(ToolFeedback(radius: 9, tint: .managerAccent))
            .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
            .accessibilityLabel(label)
            .help(shortcuts.hint(action, label: label))
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Label(L10n.tr("录制选项", "Recording options"), managerSymbol: "slider.horizontal.3")
                    .font(.headline)
                Spacer()
                ToolFilter(title: L10n.tr("视频格式", "Format"), selection: $recorder.gif, options: [
                    .init(false, "MP4", "film"), .init(true, "GIF", "photo.stack")
                ]).frame(width: 166)
            }
            Divider()
            if recorder.gif {
                HStack(spacing: 12) {
                    RecordingFrameRatePicker()
                    Label(L10n.tr("静音 · 最长 60 秒 · 长边最多 960 像素", "Silent · up to 60 seconds · up to 960 px"), managerSymbol: "info.circle")
                        .font(.callout).foregroundStyle(.secondary)
                }
            } else {
                ToolButtonFlow(spacing: 14) {
                    Picker(L10n.tr("长边", "Max"), selection: $recorder.longestEdge) {
                        ForEach([1280, 1920, 3840], id: \.self) { Text("\(String($0)) px").tag($0) }
                    }.fixedSize()
                    RecordingFrameRatePicker()
                    RecordingSoundPicker()
                }
                if recorder.sound == .system {
                    Text(L10n.tr("系统声音包括其他应用播放的声音，录制单个窗口时也一样。", "System audio includes other apps, even when recording one window."))
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            ToolButtonFlow(spacing: 16) {
                Toggle(L10n.tr("显示指针", "Cursor"), isOn: $recorder.cursor)
                if #available(macOS 15, *) { Toggle(L10n.tr("点击效果", "Show clicks"), isOn: $recorder.clicks) }
                Toggle(L10n.tr("倒计时 3 秒", "3s countdown"), isOn: $recorder.countdown)
            }.toggleStyle(.switch).controlSize(.small)
            Toggle(L10n.tr("录屏保存后自动复制文件到剪贴板", "Copy the file after recording"), isOn: $recorder.copyAfterRecording)
                .toggleStyle(.switch).controlSize(.small)
                .help(L10n.tr("在访达或支持文件粘贴的应用中按 ⌘V，粘贴前请保留原文件。", "Press ⌘V in Finder or a compatible app. Keep the original file until you paste."))
        }.padding(16).tint(Color.managerAccent)
    }
}
