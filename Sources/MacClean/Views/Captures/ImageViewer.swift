import AppKit
import SwiftUI
import UniformTypeIdentifiers
import MacCleanKit

/// A viewer session owns no documents. Closing it drops the selection and
/// decoded pixels. Files are only changed in an explicitly opened editor.
@MainActor @Observable
final class ImageViewer: NSObject, NSWindowDelegate {
    static let shared = ImageViewer()
    @ObservationIgnored private var window: PictureWindow?
    @ObservationIgnored private var listing: Task<Void, Never>?
    @ObservationIgnored private var decoding: Task<Void, Never>?
    private(set) var files = [URL]()
    private(set) var index = 0
    private(set) var frame: ViewerFrame?
    private(set) var loading = false
    private(set) var error: String?
    var zoom: Double = 0
    var fit: Double = 1
    var rotation = 0
    var mirrored = false
    var info = false
    var thumbnails = true
    var slideshow = false
    var playing = true
    var active = false
    var current: URL? { files.indices.contains(index) ? files[index] : nil }

    static func supports(_ url: URL) -> Bool { ImageLibrary.supports(url) }

    func present(recordUsage: Bool = true) {
        if window == nil {
            let panel = PictureWindow(contentRect: NSRect(x: 0, y: 0, width: 1020, height: 690),
                styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
            panel.identifier = .init("MacManager.imageViewer")
            panel.isReleasedWhenClosed = false
            panel.isRestorable = false
            panel.tabbingMode = .disallowed
            panel.collectionBehavior = [.fullScreenPrimary]
            panel.title = SidebarItem.imageViewer.title
            panel.contentMinSize = NSSize(width: 616, height: 400)
            panel.contentView = NSHostingView(rootView: PictureWorkspace(viewer: self))
            panel.center()
            panel.setFrameAutosaveName("MacManager.imageViewer")
            panel.delegate = self
            window = panel
        }
        if let window {
            ToolWindow.present(window)
            if recordUsage { HomeToolSuggestions.shared.record(.imageViewer) }
        }
    }

    func choose() {
        present(recordUsage: false)
        guard let window, window.attachedSheet == nil else { return }
        slideshow = false
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image, .folder]
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = true
        panel.prompt = L10n.tr("浏览", "View")
        panel.beginSheetModal(for: window) { [weak self] response in
            if response == .OK { self?.open(panel.urls) }
        }
    }

    func open(_ urls: [URL]) {
        guard !urls.isEmpty, allowDiscard() else { return }
        markup = nil
        edited = false
        listing?.cancel()
        decoding?.cancel()
        slideshow = false
        files = []
        frame = nil
        error = nil
        index = 0
        loading = true
        present()
        window?.title = SidebarItem.imageViewer.title
        listing = Task {
            let items = await ImageLibrary.sequence(urls)
            guard !Task.isCancelled else { return }
            files = items
            if items.isEmpty {
                loading = false
                error = L10n.tr("没有可用图片，请检查文件格式和本地下载状态。", "No images available. Check format and local availability.")
                return
            }
            select(items.firstIndex(where: { $0.standardizedFileURL == urls[0].standardizedFileURL }) ?? 0)
        }
    }

    func select(_ position: Int) {
        guard files.indices.contains(position), allowDiscard() else { slideshow = false; return }
        markup = nil
        edited = false
        savedNotice = nil
        decoding?.cancel()
        index = position
        let url = files[position]
        window?.title = url.lastPathComponent
        zoom = 0
        rotation = 0
        mirrored = false
        error = nil
        frame = nil
        loading = true
        playing = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        decoding = Task {
            do {
                let decoded = try await ImageLibrary.decode(url, maxPixels: 8192)
                guard !Task.isCancelled else { return }
                frame = decoded
            } catch {
                guard !Task.isCancelled else { return }
                self.error = error.localizedDescription
                slideshow = false
            }
            loading = false
        }
    }

    func step(_ amount: Int) {
        guard files.count > 1 else { return }
        select((index + amount + files.count) % files.count)
    }

    // Follow the visual order of the thumbnail rail for arrows and swipes.
    func stepVisually(_ direction: Int) {
        step(InterfaceLanguage.shared.resolved.isRightToLeft ? -direction : direction)
    }

    func scale(_ factor: Double) {
        zoom = min(max(64, fit), max(0.01, (zoom == 0 ? fit : zoom) * factor))
    }


    enum Tool: String, Identifiable {
        case crop, resize, associations, save, markup, copy, text, translate, palette, pin
        var id: String { rawValue }
    }
    var sheet: Tool?
    var prepared: CGImage?
    var working = false
    var markup: MarkupDocument?
    var edited = false
    var savedNotice: String?

    private func allowDiscard() -> Bool {
        guard !working && window?.attachedSheet == nil else { return false }
        guard edited || markup?.hasAnnotations == true else { return true }
        let alert = NSAlert()
        alert.messageText = L10n.tr("放弃尚未另存的图片修改？", "Discard unsaved changes?")
        alert.informativeText = L10n.tr("原文件未修改。要保留编辑结果，请先另存图片。", "The original is unchanged. Save a copy to keep your edits.")
        alert.addButton(withTitle: L10n.tr("继续编辑", "Keep editing"))
        alert.addButton(withTitle: L10n.tr("放弃修改", "Discard"))
        return alert.runModal() == .alertSecondButtonReturn
    }

    func canTerminate() -> Bool {
        if working || window?.attachedSheet != nil {
            if let window { ToolWindow.present(window) }
            return false
        }
        return allowDiscard()
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool { allowDiscard() }

    fileprivate func refreshWindowTitle() {
        let name = current?.lastPathComponent ?? SidebarItem.imageViewer.title
        window?.title = markup == nil ? name : L10n.tr("编辑图片", "Edit Image") + " — " + name
    }

    func perform(_ tool: Tool) {
        guard !working, markup == nil, sheet == nil, let current, let frame else { return }
        slideshow = false
        working = true
        savedNotice = nil
        let turns = rotation, flip = mirrored
        Task {
            defer { working = false }
            do {
                let result = try await ViewerEdits.transform(frame.image, turns: turns, mirrored: flip)
                guard self.current == current, self.window != nil else { return }
                switch tool {
                case .copy:
                    let image = NSImage(cgImage: result, size: .zero)
                    NSPasteboard.general.clearContents()
                    let ok = NSPasteboard.general.writeObjects([image])
                    savedNotice = ok ? L10n.tr("已复制图片", "Copied image") : L10n.tr("复制失败", "Copy failed")
                case .markup:
                    markup = MarkupDocument(result)
                    refreshWindowTitle()
                case .text, .translate:
                    CaptureTextResult.shared.show(result, translate: tool == .translate, filename: current.lastPathComponent)
                case .palette: CaptureColors.shared.show(CaptureSwatch.palette(result))
                case .pin: CapturePins.shared.show(result)
                case .save:
                    let panel = NSSavePanel()
                    panel.title = L10n.tr("另存静态图片", "Save a still image")
                    panel.allowedContentTypes = [.png, .jpeg, .heic, .tiff]
                    panel.nameFieldStringValue = current.deletingPathExtension().lastPathComponent + "-edit.png"
                    panel.directoryURL = current.deletingLastPathComponent()
                    guard panel.runModal() == .OK, let output = panel.url else { return }
                    guard output.resolvingSymlinksInPath().standardizedFileURL != current.resolvingSymlinksInPath().standardizedFileURL else {
                        savedNotice = L10n.tr("请为副本选择不同的文件名。", "Choose a different name for the copy.")
                        return
                    }
                    try await ViewerEdits.save(result, to: output)
                    edited = false
                    savedNotice = L10n.tr("已另存 ", "Saved ") + output.lastPathComponent
                case .crop, .resize:
                    prepared = result
                    sheet = tool
                case .associations: break
                }
            } catch { savedNotice = error.localizedDescription }
        }
    }

    // Apply changes to the in-memory preview only. A file is written only
    // through the viewer's explicit Save a Copy action.
    func leaveEditor(apply: Bool, save: Bool = false) {
        guard let markup, !markup.saving else { return }
        if apply {
            markup.finishText()
            if !markup.strokes.isEmpty { update(markup.image) }
        } else if markup.hasAnnotations {
            let alert = NSAlert()
            alert.messageText = L10n.tr("放弃本次标注？", "Discard these annotations?")
            alert.addButton(withTitle: L10n.tr("继续编辑", "Keep editing"))
            alert.addButton(withTitle: L10n.tr("放弃标注", "Discard"))
            guard alert.runModal() == .alertSecondButtonReturn else { return }
        }
        self.markup = nil
        refreshWindowTitle()
        if save { perform(.save) }
    }

    func update(_ image: CGImage) {
        guard let previous = frame else { return }
        edited = true
        zoom = 0
        rotation = 0
        mirrored = false
        frame = ViewerFrame(image: image, width: image.width, height: image.height, bytes: previous.bytes,
                            details: previous.details, animated: nil)
        savedNotice = L10n.tr("已编辑，点击「另存」保留副本。", "Edited. Save a copy to keep changes.")
    }

    func fullscreen() { window?.toggleFullScreen(nil) }

    func windowDidBecomeKey(_ notification: Notification) { active = true }
    func windowDidResignKey(_ notification: Notification) { active = false }
    func windowWillClose(_ notification: Notification) {
        listing?.cancel()
        decoding?.cancel()
        listing = nil
        decoding = nil
        slideshow = false
        frame = nil
        files = []
        index = 0
        info = false
        active = false
        loading = false
        error = nil
        markup = nil
        edited = false
        prepared = nil
        sheet = nil
        window = nil
    }
}

private final class PictureWindow: NSWindow {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard isKeyWindow, attachedSheet == nil, event.type == .keyDown else {
            return super.performKeyEquivalent(with: event)
        }
        let viewer = ImageViewer.shared
        let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
        let key = event.charactersIgnoringModifiers?.lowercased()
        if let document = viewer.markup {
            guard MarkupCanvas.acceptsImageShortcut(event, responder: firstResponder) else {
                return super.performKeyEquivalent(with: event)
            }
            switch (flags, key) {
            case (.command, "s"): viewer.leaveEditor(apply: true, save: true)
            case (.command, "w"): performClose(nil)
            case (.command, "z"): document.undo()
            case ([.command, .shift], "z"): document.redo()
            case (.command, "c"):
                document.finishText()
                if !CaptureManager.shared.copyToClipboard(document.image) {
                    document.message = L10n.tr("复制失败", "Copy failed")
                }
            case (.command, "p"):
                document.finishText()
                CapturePins.shared.show(document.image)
            case ([], "d"): document.select(.drop)
            case ([], _) where event.keyCode == 53: viewer.leaveEditor(apply: false)
            case ([], _) where event.keyCode == 36: viewer.leaveEditor(apply: true)
            default: return super.performKeyEquivalent(with: event)
            }
            return true
        }
        if viewer.working { return super.performKeyEquivalent(with: event) }
        if flags == .command {
            switch key {
            case "e": viewer.perform(.markup)
            case "o": viewer.choose()
            case "w": performClose(nil)
            case "i" where viewer.frame != nil: viewer.info.toggle()
            case "s": viewer.perform(.save)
            case "c" where !(firstResponder is NSTextView): viewer.perform(.copy)
            case "0" where viewer.frame != nil: viewer.zoom = 0
            case "1" where viewer.frame != nil: viewer.zoom = 1
            case "r" where viewer.frame != nil: viewer.rotation = (viewer.rotation + 1) % 4
            case "=", "+":
                if viewer.frame != nil { viewer.scale(1.25) }
            case "-" where viewer.frame != nil: viewer.scale(0.8)
            default: return super.performKeyEquivalent(with: event)
            }
            return true
        }
        guard flags.isEmpty else { return super.performKeyEquivalent(with: event) }
        switch event.keyCode {
        case 123: viewer.stepVisually(-1)
        case 124: viewer.stepVisually(1)
        case 115: viewer.select(0)
        case 119: viewer.select(viewer.files.count - 1)
        case 53:
            if viewer.slideshow { viewer.slideshow = false }
            else if styleMask.contains(.fullScreen) { toggleFullScreen(nil) }
            else { performClose(nil) }
        case 49:
            if viewer.frame?.animated != nil { viewer.playing.toggle() }
            else if viewer.files.count > 1, viewer.frame != nil { viewer.slideshow.toggle() }
        default: return super.performKeyEquivalent(with: event)
        }
        return true
    }
}

private struct PictureWorkspace: View {
    @Bindable var viewer: ImageViewer
    @ObservedObject private var language = InterfaceLanguage.shared
    @AppStorage(ManagerTheme.key) private var theme: ManagerTheme = .polar
    @AppStorage("workspaceEffects") private var effects = true
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var drop = false

    var body: some View {
        Group {
            if let document = viewer.markup {
                MarkupEditor(document: document, close: { viewer.leaveEditor(apply: false) }, viewer: viewer)
            } else {
                preview
            }
        }
        .tint(theme.accent)
        .environment(\.workspaceEffects, effects)
        // Keep the editor mounted to preserve active text and undo history.
        .environment(\.locale, Locale(identifier: language.resolved.localeIdentifier))
        .environment(\.layoutDirection, language.resolved.isRightToLeft ? .rightToLeft : .leftToRight)
        .onChange(of: language.resolved) { viewer.refreshWindowTitle() }
    }

    private var preview: some View {
        VStack(spacing: 0) {
            if !viewer.files.isEmpty {
                toolbar.disabled(viewer.working).padding(.horizontal, 14).padding(.vertical, 10).background(.bar)
                Divider()
            }
            HStack(spacing: 0) {
                canvas.frame(maxWidth: .infinity, maxHeight: .infinity)
                if viewer.info, let frame = viewer.frame, let url = viewer.current {
                    Divider()
                    ViewerInfo(url: url, frame: frame).frame(width: 222)
                        .transition(.opacity)
                }
            }
            if !viewer.files.isEmpty {
                Divider()
                editRow
            }
            if viewer.thumbnails && viewer.files.count > 1 {
                Divider()
                ViewerFilmstrip(files: viewer.files, index: viewer.index, select: viewer.select)
                    .frame(height: 82)
                    .disabled(viewer.working)
            }
        }
        .background(GradientBackgroundView(theme: .files).ignoresSafeArea())
        .overlay {
            if drop {
                RoundedRectangle(cornerRadius: 14).strokeBorder(theme.accent, lineWidth: 3)
                    .padding(8).allowsHitTesting(false)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            let local = urls.filter(\.isFileURL)
            guard !local.isEmpty else { return false }
            viewer.open(local)
            return true
        } isTargeted: { drop = $0 }
        .sheet(item: $viewer.sheet, onDismiss: { viewer.prepared = nil }) { tool in
            if tool == .associations {
                ImageAssociations()
            } else if let image = viewer.prepared {
                if tool == .crop { ViewerCrop(image: image, apply: viewer.update) }
                else { PictureResize(image: image, apply: viewer.update) }
            }
        }
        .animation(reduced || !effects ? nil : .smooth(duration: 0.17), value: viewer.info)
        .task(id: viewer.slideshow && viewer.active && viewer.frame != nil ? viewer.current : nil) {
            guard viewer.slideshow, viewer.active, viewer.frame != nil, viewer.current != nil else { return }
            do { try await Task.sleep(for: .seconds(4)) } catch { return }
            guard !Task.isCancelled else { return }
            viewer.step(1)
        }
    }

    @ViewBuilder private var canvas: some View {
        if let frame = viewer.frame, let url = viewer.current {
            GeometryReader { proxy in
                let rotated = !viewer.rotation.isMultiple(of: 2)
                let fit = min(proxy.size.width * displayScale / CGFloat(rotated ? frame.height : frame.width),
                              proxy.size.height * displayScale / CGFloat(rotated ? frame.width : frame.height))
                ViewerCanvas(frame: frame, identity: url, rotation: viewer.rotation, mirrored: viewer.mirrored,
                             playing: viewer.active && viewer.playing, zoom: $viewer.zoom, step: viewer.stepVisually)
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .onChange(of: fit, initial: true) { _, value in viewer.fit = value }
                    .accessibilityLabel(url.lastPathComponent)
            }.background(.black.opacity(0.08))
        } else if viewer.loading {
            TaskActivity(L10n.tr("正在读取…", "Loading…"), detail: viewer.current?.lastPathComponent)
                .frame(maxWidth: 320).padding(.horizontal, 16)
        } else {
            VStack(spacing: 15) {
                ManagerSymbol("photo.on.rectangle.angled").font(.system(size: 56, weight: .light))
                    .foregroundStyle(theme.accent)
                Text(viewer.error ?? L10n.tr("将图片或文件夹拖到这里", "Drop images or a folder here"))
                    .font(.title2.bold()).multilineTextAlignment(.center)
                Text(L10n.tr("方向键切图，双击查看原大，滚轮或双指缩放。", "Use arrows to browse, double-click for actual size, pinch or scroll to zoom."))
                    .foregroundStyle(.secondary)
                Button(action: viewer.choose) {
                    Label(L10n.tr("打开图片或文件夹", "Open images or folder"), managerSymbol: "folder")
                }.buttonStyle(ToolActionStyle(.primary)).keyboardShortcut("o")
                Button(L10n.tr("默认看图设置", "Default image viewer")) { viewer.sheet = .associations }
                    .buttonStyle(ToolActionStyle(.secondary))
            }.padding(24)
        }
    }

    private var editRow: some View {
        HStack(spacing: 8) {
            Button { viewer.perform(.markup) } label: {
                Label(L10n.tr("编辑", "Edit"), managerSymbol: "pencil.tip")
            }.buttonStyle(ToolActionStyle(.primary, compact: true)).fixedSize()
                .help(L10n.tr("编辑和标注", "Edit and annotate") + " ⌘E")
            ViewThatFits(in: .horizontal) {
                textActions
                textActions.labelStyle(.iconOnly)
            }
            Divider().frame(height: 18)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) {
                    editButton("crop", L10n.tr("裁剪", "Crop"), .crop)
                    editButton("arrow.up.left.and.arrow.down.right.square", L10n.tr("尺寸", "Resize"), .resize)
                    editButton("doc.on.doc", L10n.tr("复制", "Copy"), .copy)
                }.fixedSize()
                HStack(spacing: 3) {
                    action("crop", L10n.tr("裁剪", "Crop")) { viewer.perform(.crop) }
                    action("arrow.up.left.and.arrow.down.right.square", L10n.tr("尺寸", "Resize")) { viewer.perform(.resize) }
                    action("doc.on.doc", L10n.tr("复制", "Copy")) { viewer.perform(.copy) }
                }
            }.layoutPriority(-0.5)
            Button {
                viewer.select(viewer.index)
            } label: { ManagerSymbol("arrow.uturn.backward") }
            .buttonStyle(ToolIconStyle(compact: true))
            .disabled(!viewer.edited && viewer.rotation == 0 && !viewer.mirrored)
            .help(L10n.tr("还原原图", "Reset to original"))
            .accessibilityLabel(L10n.tr("还原原图", "Reset to original"))
            Spacer()
            if viewer.working {
                TaskSpinner(size: 15)
            } else if let text = viewer.savedNotice {
                Text(text).font(.caption).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle).help(text)
            } else if let frame = viewer.frame {
                let small = frame.width != frame.image.width || frame.height != frame.image.height
                Text(small ? L10n.tr("编辑预览分辨率", "Editing preview") :
                    frame.animated != nil ? L10n.tr("编辑首帧", "Editing still") :
                    "\(frame.width) × \(frame.height)")
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1)
            }
            let saveTitle = L10n.tr("另存", "Save a copy")
            ViewThatFits(in: .horizontal) {
                editButton("square.and.arrow.down", saveTitle, .save)
                action("square.and.arrow.down", saveTitle) { viewer.perform(.save) }
            }
            .help(saveTitle + " ⌘S")
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .disabled(viewer.frame == nil || viewer.working)
        .background(.bar)
    }

    private var textActions: some View {
        HStack(spacing: 6) {
            editButton("text.viewfinder", L10n.tr("提取文字", "Extract text"), .text)
            if #available(macOS 15, *) {
                editButton(DesktopShortcut.translate.icon, L10n.tr("翻译", "Translate"), .translate)
            }
        }.fixedSize()
    }

    private func editButton(_ symbol: String, _ title: String, _ tool: ImageViewer.Tool) -> some View {
        Button { viewer.perform(tool) } label: { Label(title, managerSymbol: symbol) }
            .buttonStyle(ToolActionStyle(.secondary, compact: true)).fixedSize()
            .accessibilityLabel(title).help(title)
    }

    private var toolbar: some View {
        HStack(spacing: 6) {
            action("folder", L10n.tr("打开图片或文件夹", "Open images or folder"), viewer.choose)
            if viewer.files.count > 1 {
                action("chevron.backward", L10n.tr("上一张", "Previous")) { viewer.step(-1) }
                Text("\(viewer.index + 1) / \(viewer.files.count)")
                    .font(.callout.monospacedDigit()).lineLimit(1).fixedSize()
                action("chevron.forward", L10n.tr("下一张", "Next")) { viewer.step(1) }
            }
            Spacer(minLength: 1)
            transforms.disabled(viewer.frame == nil)
            Spacer(minLength: 1)
            playback
            action("info.circle", L10n.tr("图片信息", "Image information"), selected: viewer.info) { viewer.info.toggle() }
                .disabled(viewer.frame == nil)
            action("arrow.up.left.and.arrow.down.right", L10n.tr("切换全屏", "Toggle full screen"), viewer.fullscreen)
            if viewer.current != nil { moreActions }
        }
    }

    private var transforms: some View {
        let value = viewer.zoom == 0 ? L10n.tr("适应", "Fit") : viewer.zoom.formatted(.percent.precision(.fractionLength(0)))
        return HStack(spacing: 4) {
            action("minus.magnifyingglass", L10n.tr("缩小", "Zoom out")) { viewer.scale(0.8) }
            Menu {
                Button(L10n.tr("适应窗口", "Fit to window")) { viewer.zoom = 0 }
                ForEach([25, 50, 100, 200, 400], id: \.self) { value in
                    Button("\(value)%") { viewer.zoom = Double(value) / 100 }
                }
            } label: {
                Text(value)
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.8).frame(minWidth: 52, maxWidth: 78)
            }.menuStyle(.borderlessButton).fixedSize().accessibilityLabel(L10n.tr("缩放", "Zoom"))
                .accessibilityValue(value).help(L10n.tr("缩放", "Zoom"))
            action("plus.magnifyingglass", L10n.tr("放大", "Zoom in")) { viewer.scale(1.25) }
            Divider().frame(height: 16)
            action("rotate.right", L10n.tr("顺时针旋转", "Rotate right")) { viewer.rotation = (viewer.rotation + 1) % 4 }
            action("arrow.left.and.right.righttriangle.left.righttriangle.right", L10n.tr("水平镜像", "Flip horizontally"),
                   selected: viewer.mirrored) { viewer.mirrored.toggle() }
        }
        .padding(.horizontal, 4).padding(.vertical, 2)
        .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    @ViewBuilder private var playback: some View {
        if viewer.frame?.animated != nil {
            action(viewer.playing ? "pause.fill" : "play.fill",
                   viewer.playing ? L10n.tr("暂停动图", "Pause GIF") : L10n.tr("播放动图", "Play GIF")) { viewer.playing.toggle() }
        }
        if viewer.files.count > 1 {
            action("film", L10n.tr("缩略图", "Thumbnails"), selected: viewer.thumbnails) { viewer.thumbnails.toggle() }
            action(viewer.slideshow ? "pause.circle.fill" : "play.rectangle",
                   viewer.slideshow ? L10n.tr("停止轮播", "Stop slideshow") : L10n.tr("幻灯片播放", "Slideshow"),
                   selected: viewer.slideshow) { viewer.slideshow.toggle() }
                .disabled(viewer.frame == nil)
        }
    }

    private var moreActions: some View {
        Menu {
            if let url = viewer.current {
                Button(L10n.tr("提取配色", "Extract palette")) { viewer.perform(.palette) }
                    .disabled(viewer.frame == nil)
                Button(L10n.tr("贴到桌面", "Pin to screen")) { viewer.perform(.pin) }
                    .disabled(viewer.frame == nil)
                Divider()
                Button(L10n.tr("默认看图设置", "Default image viewer")) {
                    viewer.slideshow = false
                    viewer.sheet = .associations
                }
                Button(L10n.tr("复制原文件", "Copy original file")) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.writeObjects([url as NSURL])
                }
                Button(L10n.tr("在访达中显示", "Reveal in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            }
        } label: {
            Image(systemName: "ellipsis.circle").font(.title3)
                .frame(width: 26, height: 26).contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .modifier(ToolFeedback(radius: 7, tint: .managerAccent))
        .accessibilityLabel(L10n.tr("更多图片操作", "More image actions"))
        .help(L10n.tr("更多图片操作", "More image actions"))
    }

    private func action(_ symbol: String, _ title: String, selected: Bool = false, _ perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            if selected {
                ManagerSymbol(symbol).foregroundStyle(theme.accent)
            } else {
                ManagerSymbol(symbol)
            }
        }
        .buttonStyle(ToolIconStyle(compact: true))
        .background(theme.accent.opacity(selected ? 0.15 : 0), in: RoundedRectangle(cornerRadius: 8))
        .accessibilityLabel(title).help(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct PictureResize: View {
    @Environment(\.dismiss) private var dismiss
    let image: CGImage
    let apply: (CGImage) -> Void
    @State private var width: Int
    @State private var height: Int
    @State private var busy = false
    @State private var failure: String?

    init(image: CGImage, apply: @escaping (CGImage) -> Void) {
        self.image = image
        self.apply = apply
        _width = State(initialValue: image.width)
        _height = State(initialValue: image.height)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(L10n.tr("等比例调整尺寸", "Resize proportionally")).font(.title2.bold())
            HStack {
                TextField(L10n.tr("宽度", "Width"), value: $width, format: .number.grouping(.never))
                    .onChange(of: width) { _, value in
                        guard (1...32768).contains(value) else { return }
                        height = max(1, Int((Double(value) * Double(image.height) / Double(image.width)).rounded()))
                    }
                ManagerSymbol("link").foregroundStyle(.secondary)
                TextField(L10n.tr("高度", "Height"), value: $height, format: .number.grouping(.never))
                    .onChange(of: height) { _, value in
                        guard (1...32768).contains(value) else { return }
                        let ratio = Double(image.height) / Double(image.width)
                        if (1...32768).contains(width), Int((Double(width) * ratio).rounded()) == value { return }
                        width = max(1, Int((Double(value) / ratio).rounded()))
                    }
                Text("px")
            }
            HStack {
                ForEach([25, 50, 75, 100], id: \.self) { percentage in
                    Button("\(percentage)%") { width = max(1, image.width * percentage / 100) }
                        .buttonStyle(ToolActionStyle(.secondary, compact: true))
                }
            }
            if let failure { Text(failure).foregroundStyle(.secondary) }
            HStack {
                Spacer()
                if busy { TaskSpinner(size: 15).accessibilityLabel(L10n.tr("尺寸", "Resize")) }
                Button(L10n.tr("取消", "Cancel")) { dismiss() }
                    .buttonStyle(ToolActionStyle(.secondary)).keyboardShortcut(.cancelAction)
                Button(L10n.tr("应用尺寸", "Resize")) {
                    busy = true
                    Task {
                        do {
                            let resized = try await ViewerEdits.resize(image, width: width, height: height)
                            apply(resized)
                            dismiss()
                        } catch { failure = error.localizedDescription }
                        busy = false
                    }
                }.buttonStyle(ToolActionStyle(.primary)).keyboardShortcut(.defaultAction)
                    .disabled(!(1...32768).contains(width) || !(1...32768).contains(height))
            }
        }.padding(22).frame(width: 415).disabled(busy).interactiveDismissDisabled(busy)
    }
}
