import MacCleanKit
import SwiftUI
import AppKit

struct RecordingPage: View {
    @Bindable private var recorder = ScreenRecorder.shared
    private let manager = CaptureManager.shared
    private let shortcuts = ShortcutCenter.shared
    @State private var mode = CaptureMode.region
    @State private var showOptions = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 13) {
            VStack(spacing: 14) {
                HStack(spacing: 9) {
                    target(.region, "viewfinder", L10n.tr("框选区域", "Region"), .recordRegion)
                    target(.window, "macwindow", L10n.tr("跟随窗口", "Window"), .recordWindow)
                    target(.screen, "display", L10n.tr("全屏", "Display"), .recordScreen)
                }
                HStack {
                    Text(description).foregroundStyle(.secondary).font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button { showOptions.toggle() } label: {
                        Label(recorder.gif ? "GIF" : "MP4 · \(recorder.fps) fps", systemImage: "slider.horizontal.3")
                    }
                    .buttonStyle(ToolActionStyle(.secondary)).fixedSize()
                    .accessibilityLabel(L10n.tr("录制选项", "Recording options"))
                    .help(L10n.tr("设置格式、画质、声音、倒计时和自动复制", "Choose format, quality, audio, countdown and clipboard settings"))
                    .popover(isPresented: $showOptions) { settings.frame(width: 586).disabled(manager.busy) }
                    Button { manager.record(mode) } label: {
                        Label(mode == .region ? L10n.tr("选择区域", "Select region") :
                            mode == .window ? L10n.tr("选择窗口", "Select window") :
                            L10n.tr("开始录制", "Start recording"), systemImage: "record.circle")
                    }.buttonStyle(ToolActionStyle(.destructive)).fixedSize()
                }
            }
            .padding(16).toolSurface()
            .disabled(manager.busy || CapturePermission.shared.checking)

            if recorder.active {
                HStack {
                    Text(recorder.targetName)
                    Text(recorder.elapsedLabel).monospacedDigit()
                    Spacer()
                    Button(recorder.paused ? L10n.tr("继续", "Resume") : L10n.tr("暂停", "Pause")) { recorder.pauseOrResume() }
                        .buttonStyle(ToolActionStyle(.secondary))
                    Button(shortcuts.hint(.stopRecord, label: L10n.tr("停止录屏", "Stop recording"))) { recorder.stop() }
                        .buttonStyle(ToolActionStyle(.destructive))
                }.padding(14).toolSurface()
            }
            if !recorder.warning.isEmpty {
                Text(recorder.warning).font(.callout).foregroundStyle(.orange).textSelection(.enabled)
            }
            if !manager.notice.isEmpty {
                Text(manager.notice).font(.callout).textSelection(.enabled)
            }
            if let file = recorder.lastSaved, file.lastPathComponent.hasPrefix("."), FileManager.default.fileExists(atPath: file.path) {
                HStack(spacing: 12) {
                    Image(systemName: "film").font(.title2).foregroundStyle(.indigo)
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
            VStack(spacing: 7) {
                Image(systemName: symbol).font(.system(size: 24, weight: .medium)).frame(height: 29)
                Text(label).font(.body.weight(.medium))
            }
            .frame(maxWidth: .infinity, minHeight: 82)
            .foregroundStyle(active ? (scheme == .dark ? Color.white : Color.indigo) : .primary)
            .background(active ? Color.indigo.opacity(0.13) : .primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(active ? Color.indigo : .clear, lineWidth: 1.5))
            .overlay(alignment: .topTrailing) {
                if active { Image(systemName: "checkmark.circle.fill").foregroundStyle(.indigo).padding(8) }
            }
            .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
            .help(shortcuts.hint(action, label: label))
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Label(L10n.tr("录制选项", "Recording options"), systemImage: "slider.horizontal.3")
                    .font(.headline)
                Spacer()
                Picker(L10n.tr("视频格式", "Format"), selection: $recorder.gif) {
                    Text("MP4").tag(false)
                    Text("GIF").tag(true)
                }.pickerStyle(.segmented).labelsHidden().frame(width: 146)
            }
            Divider()
            if recorder.gif {
                Label(L10n.tr("GIF 动图无声音，最长 60 秒，每秒 10 帧，长边最多 960 像素。", "Silent GIF · up to 60 seconds · 10 fps · up to 960 px."), systemImage: "info.circle")
                    .font(.callout).foregroundStyle(.secondary)
            } else {
                HStack(spacing: 12) {
                    Picker(L10n.tr("长边", "Max"), selection: $recorder.longestEdge) {
                        ForEach([1280, 1920, 3840], id: \.self) { Text("\(String($0)) px").tag($0) }
                    }.fixedSize()
                    Picker(L10n.tr("帧率", "Rate"), selection: $recorder.fps) {
                        ForEach([15, 30, 60], id: \.self) { Text("\($0) fps").tag($0) }
                    }.fixedSize()
                    Spacer(minLength: 0)
                    RecordingSoundPicker()
                }
                if recorder.sound == .system {
                    Text(L10n.tr("系统声音包括其他应用播放的声音，录制单个窗口时也一样。", "System audio includes other apps, even when recording one window."))
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 16) {
                Toggle(L10n.tr("显示指针", "Cursor"), isOn: $recorder.cursor)
                if #available(macOS 15, *) { Toggle(L10n.tr("点击效果", "Show clicks"), isOn: $recorder.clicks) }
                Toggle(L10n.tr("倒计时 3 秒", "3s countdown"), isOn: $recorder.countdown)
                Spacer(minLength: 0)
            }.toggleStyle(.switch).controlSize(.small)
            Toggle(L10n.tr("录屏保存后自动复制文件到剪贴板", "Copy the file after recording"), isOn: $recorder.copyAfterRecording)
                .toggleStyle(.switch).controlSize(.small)
                .help(L10n.tr("在访达或支持文件粘贴的应用中按 ⌘V，粘贴前请保留原文件。", "Press ⌘V in Finder or a compatible app. Keep the original file until you paste."))
        }.padding(16)
    }
}
