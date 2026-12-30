import SwiftUI
import MacCleanKit

struct CapturesView: View {
    @Environment(\.moduleIsSelected) private var visible
    @Environment(\.scenePhase) private var scenePhase
    private let recorder = ScreenRecorder.shared
    private let permission = CapturePermission.shared
    private let shortcuts = ShortcutCenter.shared
    @State private var manager = CaptureManager.shared
    @AppStorage(CaptureManager.editKey) private var annotate = true
    @AppStorage(CaptureManager.copyKey) private var copyAfterCapture = false
    @AppStorage(CaptureManager.delayKey) private var delay = 0
    @AppStorage(CaptureManager.hideWindowsKey) private var hideWindows = false
    private var showingProgress: Bool { (manager.busy || permission.checking) && !manager.capturingVisibleWindows }
    private let pins = CapturePins.shared
    @State private var acceptingDrop = false
    @State private var history: URL?

    private var gallery: CaptureSource? {
        guard visible else { return nil }
        if recorder.recordingPage { return CaptureSource(directory: recorder.location, recordings: true) }
        return (manager.directory ?? history).map { CaptureSource(directory: $0, recordings: false) }
    }

    var body: some View {
        VStack(spacing: 11) {
            ToolHeadingLayout(spacing: 9) {
                ToolHeader(item: .captures, subtitle: recorder.recordingPage
                    ? L10n.tr("选择范围和输出格式", "Record a display, window or area")
                    : L10n.tr("单击选窗口，拖动框选区域", "Click a window or drag a region"))
                if showingProgress && (!recorder.recordingPage || recorder.phase == .idle) {
                    TaskSpinner()
                        .accessibilityLabel(permission.checking ? L10n.tr("正在读取权限…", "Reading permissions…") : L10n.tr("处理中…", "Processing…"))
                }
                Menu {
                    Button { manager.captureAppWindow() } label: {
                        Label(DesktopShortcut.captureApp.title, systemImage: "macwindow")
                    }
                    Divider()
                    Toggle(L10n.tr("截图和录屏前隐藏本应用", "Hide Mac Manager before capture"), isOn: $hideWindows)
                } label: {
                    Image(systemName: hideWindows ? "eye.slash" : "eye")
                        .foregroundStyle(hideWindows ? Color.managerAccent : Color.managerMuted)
                        .frame(width: 20)
                }
                .accessibilityLabel(hideWindows ? L10n.tr("隐藏本应用", "Hide app") : L10n.tr("保留本应用", "Keep app"))
                .accessibilityValue(hideWindows ? L10n.tr("截图时隐藏", "Hidden during capture") : L10n.tr("截图时可见", "Visible during capture"))
                .accessibilityHint(L10n.tr("设置本应用在截图或录屏时是否可见", "Configure visibility when capturing"))
                .menuStyle(.button).buttonStyle(ToolActionStyle(.secondary, compact: true)).fixedSize()
                .help(L10n.tr("直接截取本应用窗口，或设置截图和录屏时是否隐藏本应用。", "Capture this window or set visibility for screenshots and recordings."))
                .disabled(showingProgress).allowsHitTesting(!manager.busy)
                ToolFilter(title: L10n.tr("工具模式", "Mode"), selection: Binding(
                    get: { recorder.recordingPage }, set: { recorder.showPage($0) }), options: [
                        .init(false, L10n.tr("截图", "Capture"), "camera"),
                        .init(true, L10n.tr("录屏", "Record"), "video")
                    ])
                    .disabled(showingProgress).allowsHitTesting(!manager.busy)
                ShortcutSettingsLink()
            }
            if permission.denied { permissionNotice }
            if recorder.recordingPage { RecordingPage() }
            else { screenshotPage }
        }
        .padding(.horizontal, 20).padding(.vertical, 14)
        .tint(Color.managerAccent)
        .onChange(of: gallery, initial: true) { _, source in manager.observe(source) }
        .onChange(of: recorder.recordingPage) { _, _ in history = nil }
        .onChange(of: manager.directory) { _, _ in history = nil }
        .onChange(of: visible) { _, active in if !active { history = nil } }
        .task(id: visible && scenePhase == .active) {
            if visible && scenePhase == .active { await permission.refresh() }
        }
        .onDisappear { manager.observe(nil) }
    }

    private var screenshotPage: some View {
        VStack(spacing: 11) {
            VStack(spacing: 9) {
                HStack(spacing: 8) {
                    ViewThatFits(in: .horizontal) {
                        captureModes.fixedSize()
                        captureModes.labelStyle(.iconOnly)
                    }
                    Spacer(minLength: 0)
                    SelectionAppearance()
                }
                .controlSize(.small).toggleStyle(.switch)
                .disabled(showingProgress).allowsHitTesting(!manager.busy)
                captureTools
                Divider()
                outputControls
            }
            .padding(.horizontal, 13).padding(.vertical, 11)
            .toolSurface()
            galleryArea
        }
    }

    private var captureModes: some View {
        HStack(spacing: 7) {
            Button { manager.capture(.region) } label: {
                Label(L10n.tr("区域截图", "Selection"), managerSymbol: "viewfinder")
                    .font(.system(size: 14, weight: .semibold)).padding(.horizontal, 3)
            }.buttonStyle(ToolActionStyle(.primary))
                .help(shortcuts.hint(.capture, label: L10n.tr("拖动框选区域，按空格切换窗口", "Drag to select, press Space to switch windows")))
            Button { manager.capture(.screen) } label: {
                Label(L10n.tr("全屏", "Screen"), managerSymbol: "display")
            }.buttonStyle(ToolActionStyle(.secondary, compact: true))
                .help(shortcuts.hint(.screen, label: L10n.tr("截取主显示器", "Capture the main display")))
            Button { manager.capture(.window) } label: {
                Label(L10n.tr("窗口", "Window"), managerSymbol: "macwindow")
            }.buttonStyle(ToolActionStyle(.secondary, compact: true))
                .help(shortcuts.hint(.window, label: L10n.tr("选择一个窗口截图", "Capture a window")))
        }
    }

    private var galleryArea: some View {
        Group {
            if let gallery {
                CaptureGallery(source: gallery, history: $history)
                    .id(gallery.directory)
            } else {
                FitOrScroll { clipboardOnly }
                    .toolSurface()
            }
        }
        .overlay {
            if acceptingDrop {
                RoundedRectangle(cornerRadius: 16).strokeBorder(Color.managerAccent, style: StrokeStyle(lineWidth: 2, dash: [6,4]))
                    .background(Color.managerAccent.opacity(0.09), in: RoundedRectangle(cornerRadius: 16))
                    .allowsHitTesting(false)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard !manager.busy, urls.count == 1, let url = urls.first, url.isFileURL else { return false }
            manager.editURL(url)
            return true
        } isTargeted: { acceptingDrop = $0 }
        .overlay(alignment: .bottom) {
            if !manager.notice.isEmpty {
                Text(manager.notice)
                    .font(.callout.weight(.medium)).padding(.horizontal, 15).padding(.vertical, 9)
                    .background(.regularMaterial, in: Capsule()).padding(.bottom, 10).allowsHitTesting(false)
            }
        }
    }

    private var permissionNotice: some View {
        ToolHeadingLayout(minimumTitleWidth: 245) {
            Label(L10n.tr("macOS 拒绝了当前版本的录屏请求。若已开启，请退出并重新打开 Mac Manager 后再检测。",
                         "macOS denied screen access for this build. If already enabled, quit and reopen Mac Manager, then recheck."), managerSymbol: "lock.circle.fill")
                .font(.callout).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(L10n.tr("重新检测", "Recheck")) {
                Task { await manager.recheckPermission() }
            }
            .buttonStyle(ToolActionStyle(.secondary, compact: true))
            .disabled(permission.checking || manager.busy)
            Button(L10n.tr("打开设置", "Open Settings")) {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
            }.buttonStyle(ToolActionStyle(.primary, compact: true))
        }.padding(10).toolSurface()
    }

    private var quickTools: some View {
        HStack(spacing: 6) {
            captureButton(.ocr, L10n.tr("识字", "OCR")) { manager.recognize() }
            if #available(macOS 15, *) {
                captureButton(.translate, L10n.tr("翻译", "Translate")) { manager.recognize(translate: true) }
            }
            captureButton(.pin, L10n.tr("钉图", "Pin")) { manager.pin() }
            captureButton(.pickColor, L10n.tr("取色", "Pick")) { CaptureColors.shared.pick() }
            captureButton(.palette, L10n.tr("配色", "Palette")) { manager.palette() }
        }
    }

    private var captureTools: some View {
        HStack(spacing: 6) {
            ViewThatFits(in: .horizontal) {
                quickTools.fixedSize()
                quickTools.labelStyle(.iconOnly)
            }
            Spacer(minLength: 0)
            Menu {
                Button(L10n.tr("打开图片标注…", "Annotate an image…")) { manager.openImage() }
                Button(L10n.tr("标注剪贴板图片", "Annotate clipboard image")) { manager.editClipboard() }
                Button(L10n.tr("钉住剪贴板图片", "Pin clipboard image")) { manager.pinClipboard() }
                Button(L10n.tr("直接区域截图", "Quick selection")) { manager.capture(.region, edit: false) }
                Button(L10n.tr("区域截图并标注", "Capture and annotate")) { manager.capture(.region, edit: true) }
                if pins.count > 0 {
                    Divider()
                    Button(L10n.tr("关闭全部钉图", "Close all pins") + " (\(pins.count))") { pins.closeAll() }
                }
            } label: {
                Image(systemName: "ellipsis.circle").frame(width: 22)
            }
            .menuStyle(.button).buttonStyle(ToolActionStyle(.secondary, compact: true))
            .accessibilityLabel(L10n.tr("更多截图操作", "More screenshot actions"))
            .help(L10n.tr("打开图片、标注剪贴板或管理钉图", "Open images, annotate clipboard or manage pins"))
            Menu {
                Picker(L10n.tr("截图延时", "Capture delay"), selection: $delay) {
                    ForEach(CaptureManager.delayChoices, id: \.self) { seconds in
                        Text(delayLabel(seconds)).tag(seconds)
                    }
                }.pickerStyle(.inline)
            } label: {
                Label(delayLabel(delay), systemImage: "timer")
            }
            .menuStyle(.button)
            .buttonStyle(ToolActionStyle(.secondary, compact: true))
            .fixedSize()
            .help(L10n.tr("所有框选操作均使用此延时。", "This delay applies to all capture selections."))
        }
        .disabled(showingProgress || CaptureColors.shared.sampling).allowsHitTesting(!manager.busy)
    }

    private func captureButton(_ action: DesktopShortcut, _ title: String, _ perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Label(title, managerSymbol: action.icon).lineLimit(1)
                .padding(.horizontal, 7).frame(minHeight: 29)
                .contentShape(Rectangle()).modifier(ToolFeedback(radius: 7, tint: .managerAccent))
        }
            .buttonStyle(.plain)
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(Color.managerAccent)
            .accessibilityLabel(action.title)
            .help(shortcuts.hint(action, label: action.title))
    }

    private func delayLabel(_ seconds: Int) -> String {
        seconds == 0 ? L10n.tr("无延时", "No delay") : L10n.format("延时 \(seconds) 秒", "\(seconds)s delay")
    }

    private var outputControls: some View {
        ToolButtonFlow(spacing: 16) {
            Toggle(L10n.tr("截图后编辑", "Edit after capture"), isOn: $annotate)
                .help(L10n.tr("开启后，框选上方可切换截图和录屏。关闭后，区域截图直接输出。", "Show capture and recording controls above the selection. Turn off for immediate capture."))
            Toggle(L10n.tr("保存到文件", "Save to file"),
                   isOn: Binding(get: { manager.directory != nil }, set: { manager.setSaving($0) }))
            if manager.directory != nil {
                Toggle(L10n.tr("同时复制到剪贴板", "Also copy to clipboard"), isOn: $copyAfterCapture)
            } else {
                Button {
                    history = history == nil ? CaptureManager.savedDirectory : nil
                } label: {
                    Label(history == nil ? L10n.tr("查看已保存截图", "Saved screenshots") : L10n.tr("关闭图库", "Close library"),
                          managerSymbol: history == nil ? "photo.on.rectangle" : "xmark")
                }
                .buttonStyle(ToolActionStyle(.secondary, compact: true))
                .help(L10n.tr("新截图仅复制到剪贴板，查看旧图不会开启保存。", "New captures stay on the clipboard. Browsing does not enable saving."))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .toggleStyle(.switch)
        .controlSize(.small)
        .font(.callout.weight(.medium))
        .foregroundStyle(Color.managerMuted)
        .padding(.vertical, 1)
        .disabled(showingProgress).allowsHitTesting(!manager.busy)
    }

    private var clipboardOnly: some View {
        VStack(spacing: 10) {
            HStack(alignment: .top, spacing: 7) {
                ForEach([MarkupTool.arrow, .text, .drop, .mosaic, .picker], id: \.self) { tool in
                    Button { manager.capture(.region, edit: true, tool: tool) } label: {
                        VStack(spacing: 5) {
                            if tool == .drop { DropMarkerIcon().frame(height: 21) }
                            else { ManagerSymbol(tool.icon).font(.system(size: 17, weight: .medium)).frame(height: 21) }
                            Text(tool.title).font(.caption.weight(.medium))
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .foregroundStyle(Color.managerAccent)
                        .padding(.vertical, 7).padding(.horizontal, 3)
                        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 56)
                        .background(Color.managerAccent.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                        .modifier(ToolFeedback(radius: 10, tint: .managerAccent))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(L10n.tr("框选并使用", "Select an area and use ") + tool.title)
                    .accessibilityLabel(tool.title)
                    .disabled(permission.checking)
                }
            }.frame(maxWidth: 452)
            VStack(spacing: 6) {
                Text(L10n.tr("拖入图片，开始标注", "Drop an image to annotate"))
                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                Text(annotate ? L10n.tr("框选后默认截图，按回车复制，或在选区上方切换到录屏。", "Press Return to copy the selection or switch to recording above it.")
                     : L10n.tr("新截图直接复制，不打开编辑器。", "New screenshots are copied without editing."))
                    .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            ToolButtonFlow(spacing: 9) {
                Button { manager.openImage() } label: {
                    Label(L10n.tr("打开图片", "Open image"), managerSymbol: "folder")
                }
                Button { manager.editClipboard() } label: {
                    Label(L10n.tr("标注剪贴板图片", "Annotate clipboard"), managerSymbol: "pencil.tip")
                }
                Button { manager.pinClipboard() } label: {
                    Label(L10n.tr("钉住剪贴板图片", "Pin clipboard"), managerSymbol: "pin.fill")
                }
            }.buttonStyle(ToolActionStyle(.secondary, compact: true))
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .disabled(showingProgress).allowsHitTesting(!manager.busy)
    }
}
