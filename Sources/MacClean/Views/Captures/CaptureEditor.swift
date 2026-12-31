import MacCleanKit
import SwiftUI
import AppKit

@MainActor
final class CaptureEditor: NSObject, NSWindowDelegate {
    static let shared = CaptureEditor()
    private var editors: [EditorPanel] = [] {
        willSet { if !newValue.isEmpty { HealthSampler.shared.suspendRecovery() } }
    }
    var hasOpenEditors: Bool { !editors.isEmpty }

    static func saveDestination() -> URL? {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = L10n.tr("截图标注.png", "Annotated screenshot.png")
        panel.canCreateDirectories = true
        return panel.runModal() == .OK ? panel.url : nil
    }

    func show(_ image: CGImage) { show(MarkupDocument(image)) }

    func show(_ doc: MarkupDocument) {
        doc.moving = false
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        guard let screen else { return }
        let area = screen.visibleFrame
        let size = CGSize(width: min(area.width-18, max(820, min(1260, CGFloat(doc.image.width)/screen.backingScaleFactor+48))),
                          height: min(area.height-52, max(464, CGFloat(doc.image.height)/screen.backingScaleFactor+190)))
        let panel = EditorPanel(contentRect: CGRect(origin: .zero, size: size),
                                styleMask: [.titled, .closable, .resizable, .nonactivatingPanel],
                                backing: .buffered, defer: false)
        panel.identifier = CaptureManager.overlayID
        panel.delegate = self
        panel.isReleasedWhenClosed = false
        panel.isRestorable = false
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.collectionBehavior = [.fullScreenAuxiliary, .moveToActiveSpace]
        panel.title = L10n.tr("截图标注", "Annotate screenshot") + "   ·   Mac Manager"
        let view = MarkupEditor(document: doc, close: { [weak panel] in panel?.close() })
        panel.contentView = NSHostingView(rootView: view)
        panel.contentMinSize = NSSize(width: min(728, size.width), height: min(386, size.height))
        panel.setContentSize(size)
        panel.setFrameOrigin(CGPoint(x: area.midX-panel.frame.width/2, y: area.midY-panel.frame.height/2))
        panel.handle = { [weak doc] action in
            guard let doc, !doc.saving else { return }
            switch action {
            case "drop": doc.select(.drop)
            case "undo": doc.undo()
            case "redo": doc.redo()
            case "copy": view.copy()
            case "save": view.save()
            case "done": view.done()
            case "pin": view.pin()
            default: break
            }
        }
        editors.append(panel)
        panel.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        guard let panel = notification.object as? EditorPanel else { return }
        panel.handle = nil
        editors.removeAll { $0 === panel }
    }
}

private final class EditorPanel: NSPanel {
    var handle: ((String) -> Void)?
    nonisolated override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { close() }
    override func keyDown(with event: NSEvent) {
        if isDropShortcut(event) { handle?("drop"); return }
        super.keyDown(with: event)
    }

    private func isDropShortcut(_ event: NSEvent) -> Bool {
        !(firstResponder is NSTextView) && event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty
            && event.charactersIgnoringModifiers?.lowercased() == "d"
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard MarkupCanvas.acceptsImageShortcut(event, responder: firstResponder) else {
            return super.performKeyEquivalent(with: event)
        }
        let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
        if flags == [.command] || flags == [.command, .shift] {
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "z": handle?(flags.contains(.shift) ? "redo" : "undo")
            case "c": handle?("copy")
            case "s": handle?("save")
            case "p": handle?("pin")
            case "w": close()
            default: return super.performKeyEquivalent(with: event)
            }
            return true
        }
        if isDropShortcut(event) { handle?("drop"); return true }
        if flags.isEmpty && event.keyCode == 36 { handle?("done"); return true }
        if flags.isEmpty && event.keyCode == 53 { close(); return true }
        return super.performKeyEquivalent(with: event)
    }
}

struct MarkupEditor: View {
    @Bindable var document: MarkupDocument
    let close: () -> Void
    var viewer: ImageViewer? = nil
    @ObservedObject var language = InterfaceLanguage.shared
    @AppStorage(ManagerTheme.key) private var theme: ManagerTheme = .polar
    @Environment(\.colorScheme) private var scheme
    private let manager = CaptureManager.shared

    var body: some View {
        VStack(spacing: 0) {
            ViewThatFits(in: .horizontal) {
                tools.fixedSize()
                ScrollViewReader { proxy in
                    ScrollView(.horizontal) { tools.fixedSize() }
                        .scrollBounceBehavior(.basedOnSize)
                        .onChange(of: document.tool, initial: true) { _, tool in
                            proxy.scrollTo(tool.id)
                        }
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            Divider()
            ViewThatFits(in: .horizontal) {
                attributes
                ScrollView(.horizontal) { attributes.fixedSize(horizontal: true, vertical: false) }
            }.padding(.horizontal, 15).frame(height: 44)
            Divider()
            GeometryReader { proxy in
                let scale = document.magnification
                ScrollView([.vertical, .horizontal]) {
                    MarkupCanvas(document: document)
                        .environment(\.layoutDirection, .leftToRight)
                        .frame(width: max(1,proxy.size.width-30)*scale, height: max(1,proxy.size.height-28)*scale)
                        .padding(.horizontal, 15).padding(.vertical, 14)
                }
                .background(scheme == .dark ? Color.black.opacity(0.32) : Color.white.opacity(0.30))
            }
            Divider()
            ViewThatFits(in: .horizontal) {
                footer
                footer.labelStyle(.iconOnly)
            }.padding(.horizontal, 14).frame(height: 54)
        }
        .disabled(document.saving)
        .environment(\.layoutDirection, language.resolved.isRightToLeft ? .rightToLeft : .leftToRight)
        .background(GradientBackgroundView(theme: .files).ignoresSafeArea())
    }

    private var tools: some View {
        HStack(spacing: 3) {
            ForEach(MarkupTool.allCases) { tool in
                toolButton(tool).id(tool.id)
            }
            Divider().frame(height: 26).padding(.horizontal, 6)
            editButton("arrow.uturn.backward", L10n.tr("撤销", "Undo") + " ⌘Z", action: document.undo)
                .disabled(document.pending == nil && document.strokes.isEmpty)
            editButton("arrow.uturn.forward", L10n.tr("重做", "Redo") + " ⌘⇧Z", action: document.redo)
                .disabled(document.redoStack.isEmpty || document.pending != nil)
        }
    }

    private func toolButton(_ tool: MarkupTool) -> some View {
        let active = document.tool == tool
        return Button { document.select(tool) } label: {
            VStack(spacing: 4) {
                if tool == .drop { DropMarkerIcon().frame(height: 19) }
                else { ManagerSymbol(tool.icon).font(.system(size: 16, weight: .medium)).frame(height: 19) }
                Text(tool.title).font(.system(size: 11, weight: .medium))
                    .fixedSize().padding(.horizontal, 5)
            }
            .foregroundStyle(active ? Color.white : .primary)
            .frame(minWidth: 34, minHeight: 46)
            .background {
                if active { RoundedRectangle(cornerRadius: 9).fill(theme.actionGradient) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .modifier(ToolFeedback(radius: 9, tint: active ? .white : .managerAccent))
        .help(tool.title + " · " + tool.hint)
        .accessibilityHint(tool.hint)
        .accessibilityLabel(tool.title).accessibilityAddTraits(active ? .isSelected : [])
    }

    private func editButton(_ icon: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ManagerSymbol(icon).font(.system(size: 13, weight: .semibold))
                .frame(width: 29, height: 29)
                .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 8))
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
        .modifier(ToolFeedback(radius: 8, tint: .managerAccent))
        .help(title).accessibilityLabel(title)
    }

    private var attributes: some View {
        HStack(spacing: 10) {
            if document.tool.isShape { ShapeFillControl(document: document) }
            if !document.usesMosaic && document.tool != .crop {
                ForEach(CaptureSwatch.presets) { shade in
                    Button { document.setInk(shade) } label: {
                        Circle().fill(Color(nsColor: shade.color))
                            .overlay(Circle().strokeBorder(.primary.opacity(0.18)))
                            .overlay {
                                if document.color == shade {
                                    ManagerSymbol("checkmark").font(.system(size: 10, weight: .bold))
                                        .foregroundStyle(shade.darkInk ? Color.black : .white)
                                }
                            }.frame(width: 19, height: 19)
                                .contentShape(Circle())
                    }.buttonStyle(.plain).accessibilityLabel(shade.hex).help(shade.hex)
                        .accessibilityAddTraits(document.color == shade ? .isSelected : [])
                }
                ColorPicker(L10n.tr("自选颜色", "Custom color"), selection: Binding(
                    get: { Color(nsColor: document.color.color) },
                    set: { document.setInk(CaptureSwatch(NSColor($0))) }), supportsOpacity: false)
                .labelsHidden().frame(width: 32)
                .accessibilityLabel(L10n.tr("自定义颜色", "Custom color"))
                .accessibilityValue(document.color.hex)
                .help(L10n.tr("自定义颜色", "Custom color"))
                Divider().frame(height: 18)
            }
            if document.tool == .picker {
                Button {
                    let board = NSPasteboard.general
                    board.clearContents()
                    document.message = board.setString(document.color.hex, forType: .string)
                        ? L10n.tr("色值已复制", "Color copied") : L10n.tr("复制失败", "Copy failed")
                } label: {
                    Label(document.color.hex, managerSymbol: "doc.on.doc")
                }.help(L10n.tr("复制色值", "Copy HEX"))
            } else if document.showsSize {
                MarkupSizeControl(document: document)
            }
            Spacer(minLength: 0)
            if !document.warning.isEmpty {
                Text(document.warning).font(.callout).foregroundStyle(.orange).lineLimit(2).help(document.warning)
            } else {
                Text(document.toolHint).font(.caption).foregroundStyle(.secondary).lineLimit(2).help(document.toolHint)
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Text(document.dimensions).monospacedDigit().foregroundStyle(.secondary).font(.callout).fixedSize()
            editButton("minus.magnifyingglass", L10n.tr("缩小", "Zoom out")) {
                document.magnification = max(1, document.magnification - 0.5)
            }.disabled(document.magnification <= 1)
            Button(document.magnification == 1 ? L10n.tr("适应", "Fit") : String(format: "%.1f×", document.magnification)) {
                document.magnification = 1
            }.buttonStyle(.plain).frame(minWidth: 33, minHeight: 29)
                .modifier(ToolFeedback(radius: 8, tint: .managerAccent))
                .help(L10n.tr("适应窗口", "Fit to window"))
                .accessibilityLabel(L10n.tr("适应窗口", "Fit to window"))
            editButton("plus.magnifyingglass", L10n.tr("放大", "Zoom in")) {
                document.magnification = min(6, document.magnification + 0.5)
            }.disabled(document.magnification >= 6)
            Spacer(minLength: 1)
            if document.saving { TaskSpinner(size: 15) }
            editButton("swatchpalette", L10n.tr("提取配色", "Extract palette")) {
                document.finishText()
                CaptureColors.shared.show(CaptureSwatch.palette(document.image))
            }
            editButton("text.viewfinder", L10n.tr("识别文字", "Recognize text")) {
                document.finishText()
                CaptureTextResult.shared.show(document.image, filename: viewer?.current?.lastPathComponent)
            }
            if #available(macOS 15, *) {
                editButton(DesktopShortcut.translate.icon, L10n.tr("翻译图片文字", "Translate image text")) {
                    document.finishText()
                    CaptureTextResult.shared.show(document.image, translate: true, filename: viewer?.current?.lastPathComponent)
                }
            }
            if let viewer {
                editButton("pin", L10n.tr("钉图", "Pin") + " ⌘P", action: pin)
                editButton("doc.on.doc", L10n.tr("复制", "Copy") + " ⌘C", action: copy)
                Divider().frame(height: 20)
                Button(L10n.tr("取消", "Cancel"), action: close)
                    .buttonStyle(ToolActionStyle(.secondary, compact: true))
                Button(L10n.tr("完成", "Done")) { viewer.leaveEditor(apply: true) }
                    .buttonStyle(ToolActionStyle(.primary, compact: true))
                    .help(L10n.tr("应用到预览，原文件保持不变", "Apply to the preview without changing the original"))
            } else {
                Button(action: pin) { Label(L10n.tr("钉图", "Pin"), managerSymbol: "pin.fill") }
                    .help(L10n.tr("钉在桌面", "Pin to desktop") + " ⌘P")
                if manager.directory != nil {
                    Button(action: copy) { Label(L10n.tr("复制", "Copy"), managerSymbol: "doc.on.doc") }
                        .help(L10n.tr("只复制标注结果", "Copy edited image only") + " ⌘C")
                }
                Button(action: save) { Label(L10n.tr("另存为", "Save as"), managerSymbol: "square.and.arrow.down") }
                    .help(L10n.tr("另存为 PNG", "Save as PNG") + " ⌘S")
                Button(action: done) {
                    Label(manager.directory == nil ? L10n.tr("复制并完成", "Copy & close") :
                            L10n.tr("保存并完成", "Save & close"), managerSymbol: "checkmark")
                }.buttonStyle(ToolActionStyle(.primary, compact: true))
                    .help(L10n.tr("按截图设置完成", "Use your screenshot output preferences") + " ↩")
            }
        }
        .controlSize(.large)
    }

    func pin() {
        document.finishText()
        CapturePins.shared.show(document.image)
        if viewer == nil { close() }
    }

    func copy() {
        document.finishText()
        if manager.copyToClipboard(document.image) {
            if viewer == nil { close() }
            else { document.message = L10n.tr("已复制图片", "Copied image") }
        }
        else { document.message = L10n.tr("复制失败，请重试。", "Copy failed. Try again.") }
    }

    func save() {
        document.finishText()
        guard let url = CaptureEditor.saveDestination() else { return }
        output(url)
    }

    func done() { document.finishText(); output(nil) }

    private func output(_ url: URL?) {
        guard !document.saving else { return }
        document.saving = true
        let image = document.image
        Task {
            defer { document.saving = false }
            do {
                if let url { try await CaptureLibrary.shared.export(image, to: url) }
                else { try await manager.output(image) }
                close()
            } catch { document.message = error.localizedDescription }
        }
    }
}
