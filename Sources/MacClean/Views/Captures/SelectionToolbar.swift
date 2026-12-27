import AppKit
import MacCleanKit
import SwiftUI

struct SelectionToolbar: View {
    enum Action { case record, pin, palette, ocr, copy, save, done, cancel, move }

    @Bindable var document: MarkupDocument
    let perform: (Action) -> Void
    @FocusState private var typing: Bool
    @Environment(\.colorScheme) private var scheme

    static let barWidth: CGFloat = 794
    static func barHeight(_ doc: MarkupDocument) -> CGFloat {
        if doc.recording { return 86 }
        if doc.editingColor { return 184 }
        return doc.moving && doc.message.isEmpty ? 46 : 86
    }

    private static let tools: [MarkupTool] = [
        .rectangle, .oval, .line, .arrow, .pen, .mosaic, .text, .number, .highlight, .redact, .picker
    ]

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
        Group {
            if document.recording {
                RecordingStrip(document: document, begin: { perform(.record) }, cancel: { perform(.cancel) })
            } else { controls }
        }
        .frame(width: Self.barWidth, height: Self.barHeight(document))
        .background(Color(white: scheme == .dark ? 0.14 : 0.992, opacity: 0.97), in: shape)
        .overlay(shape.strokeBorder(.primary.opacity(0.12)))
        .disabled(document.saving)
    }

    private var controls: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                item("arrow.up.and.down.and.arrow.left.and.right", L10n.tr("移动选区 · 双击完成 · Tab 隐藏工具栏", "Move selection · Double-click to finish · Tab hides toolbar"),
                     selected: document.moving) { perform(.move) }
                ForEach(Self.tools) { tool in
                    let icon = tool == .text ? "A" : (tool == .pen ? "pencil" : tool.icon)
                    item(icon, tool.title, selected: !document.moving && document.tool == tool) {
                        document.select(tool)
                    }
                }
                item("swatchpalette", L10n.tr("提取配色", "Extract palette")) { perform(.palette) }
                separator
                item("arrow.uturn.backward", L10n.tr("撤销", "Undo") + "  ⌘Z") { document.undo() }
                    .disabled(document.strokes.isEmpty && document.pending == nil)
                item("arrow.uturn.forward", L10n.tr("重做", "Redo") + "  ⇧⌘Z") { document.redo() }
                    .disabled(document.redoStack.isEmpty || document.pending != nil)
                separator
                let marked = !document.strokes.isEmpty || document.pending != nil
                let undoFirst = L10n.tr("录制实时画面前，请先撤销静态标注", "Undo still-image edits before recording live video")
                item("video", marked ? undoFirst : L10n.tr("录制选区", "Record selection")) { recording(false) }
                    .disabled(marked)
                item("GIF", marked ? undoFirst : L10n.tr("录制 GIF", "Record GIF")) { recording(true) }
                    .disabled(marked)
                separator
                item("pin.fill", L10n.tr("钉在桌面", "Pin to desktop") + "  ⌘P") { perform(.pin) }
                item("OCR", L10n.tr("识别文字", "Recognize text")) { perform(.ocr) }
                separator
                item("xmark", L10n.tr("取消截图", "Cancel screenshot") + "  Esc") { perform(.cancel) }
                item("square.and.arrow.down", L10n.tr("另存为 PNG", "Save as PNG") + "  ⌘S") { perform(.save) }
                item("doc.on.doc", L10n.tr("复制截图", "Copy screenshot") + "  ⌘C") { perform(.copy) }
                item("checkmark", L10n.tr("按截图设置完成", "Use screenshot output settings") + "  ↩",
                     prominent: true) { perform(.done) }
            }
            .frame(height: 46)
            if Self.barHeight(document) > 46 {
                attributes.frame(height: 40).padding(.horizontal, 16)
                    .overlay(alignment: .top) { Divider().padding(.horizontal, 10) }
            }
            if document.editingColor {
                CaptureInk(document: document).frame(height: 98)
                    .overlay(alignment: .top) { Divider().padding(.horizontal, 10) }
            }
        }
    }

    private var separator: some View {
        Divider().frame(width: 10, height: 19)
    }

    private func recording(_ gif: Bool) {
        guard document.strokes.isEmpty, document.pending == nil else { return }
        ScreenRecorder.shared.gif = gif
        document.editingColor = false
        document.moving = true
        document.recording = true
    }

    private func item(_ icon: String, _ title: String, selected: Bool = false, prominent: Bool = false,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            if icon == "OCR" || icon == "GIF" {
                Text(verbatim: icon).font(.system(size: 9, weight: .bold, design: .rounded))
                    .padding(.horizontal, 2).padding(.vertical, 3)
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(lineWidth: 1.4))
            } else if icon == "A" {
                Text(verbatim: "A").font(.system(size: 19, weight: .medium))
            } else {
                Image(systemName: icon).font(.system(size: 16, weight: prominent ? .bold : .medium))
            }
        }
        .buttonStyle(SelectionItemStyle(selected: selected, prominent: prominent))
        .help(title)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var attributes: some View {
        HStack(spacing: 9) {
            if document.editingText {
                Image(systemName: "text.cursor")
                TextField(L10n.tr("输入标注文字", "Type annotation"), text: $document.draftText)
                    .textFieldStyle(.roundedBorder).focused($typing)
                    .onAppear { typing = true }
                    .onSubmit { document.finishText() }
                    .onExitCommand { cancelText() }
                Button(L10n.tr("取消", "Cancel"), action: cancelText)
                Button(L10n.tr("添加文字", "Add text"), action: document.finishText)
                    .buttonStyle(.borderedProminent)
            } else {
                if !document.moving {
                    if document.tool == .picker {
                        swatch(document.color, selected: false)
                        Button(action: copyHex) {
                            Label(document.color.hex, systemImage: "doc.on.doc")
                                .font(.system(.callout, design: .monospaced))
                        }
                        .help(L10n.tr("复制 HEX 色值", "Copy HEX"))
                    } else if document.tool != .mosaic {
                        ForEach(CaptureSwatch.presets) { shade in
                            Button { document.setInk(shade) } label: {
                                swatch(shade, selected: document.color == shade)
                            }
                            .buttonStyle(.plain).help(shade.hex)
                            .accessibilityLabel(shade.hex)
                            .accessibilityAddTraits(document.color == shade ? .isSelected : [])
                        }
                        if !CaptureSwatch.presets.contains(document.color) {
                            swatch(document.color, selected: true).help(document.color.hex)
                        }
                        Button { document.editingColor.toggle() } label: {
                            Circle().fill(AngularGradient(colors: [.red, .orange, .yellow, .green, .cyan, .blue, .purple, .red], center: .center))
                                .overlay(Image(systemName: "plus").font(.system(size: 11, weight: .black)).foregroundStyle(.white).shadow(radius: 2))
                                .frame(width: 21, height: 21).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityLabel(L10n.tr("自定义颜色", "Custom color"))
                            .help(L10n.tr("自定义颜色或输入 HEX", "Choose a color or enter HEX"))
                        separator
                    }
                    if ![.redact, .highlight, .picker].contains(document.tool) {
                        let title = document.tool == .mosaic ? L10n.tr("色块大小", "Pixel size") : L10n.tr("粗细", "Size")
                        Text(title).foregroundStyle(.secondary).fixedSize()
                        Slider(value: $document.weight, in: 1...12, step: 1)
                            .controlSize(.small).frame(width: 96).accessibilityLabel(title)
                        Text("\(Int(document.weight))").monospacedDigit().frame(width: 16)
                    }
                }
                Spacer(minLength: 0)
                let hint = document.message.isEmpty ? document.tool.hint : document.message
                Text(hint).foregroundStyle(.secondary).lineLimit(2).help(hint)
            }
        }
        .font(.callout)
    }

    private func swatch(_ shade: CaptureSwatch, selected: Bool) -> some View {
        Circle().fill(Color(nsColor: shade.color))
            .overlay(Circle().strokeBorder(.primary.opacity(0.16)))
            .overlay {
                if selected {
                    Image(systemName: "checkmark").font(.system(size: 11, weight: .bold))
                        .foregroundStyle(shade.darkInk ? Color.black : .white)
                }
            }
            .frame(width: 20, height: 20).contentShape(Rectangle())
    }

    private func cancelText() {
        document.pending = nil
        document.draftText = ""
    }

    private func copyHex() {
        let board = NSPasteboard.general
        board.clearContents()
        document.message = board.setString(document.color.hex, forType: .string)
            ? L10n.tr("色值已复制", "Color copied") : L10n.tr("复制失败", "Copy failed")
    }
}

private struct SelectionItemStyle: ButtonStyle {
    let selected: Bool
    let prominent: Bool
    @Environment(\.isEnabled) private var enabled
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        let engaged = enabled && (hovering || configuration.isPressed)
        let tint = Color(nsColor: .systemBlue)
        let fill = prominent ? tint : (selected ? tint.opacity(0.14) : Color.clear)
        configuration.label
            .foregroundStyle(prominent ? .white : (selected ? tint : .primary))
            .frame(width: 30, height: 30)
            .background(fill, in: RoundedRectangle(cornerRadius: 8))
            .background(Color.primary.opacity(engaged ? 0.09 : 0), in: RoundedRectangle(cornerRadius: 8))
            .opacity(enabled ? (configuration.isPressed ? 0.6 : 1) : 0.28)
            .scaleEffect(engaged && prominent ? 1.06 : 1)
            .frame(width: 32, height: 32)
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.1), value: engaged)
    }
}
