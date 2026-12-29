import AppKit
import MacCleanKit
import SwiftUI

private struct CaptureGrip: View {
    var body: some View {
        Image(systemName: "line.3.horizontal")
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.secondary)
            .frame(width: 20, height: 30)
            .accessibilityLabel(L10n.tr("拖动工具栏", "Drag toolbar"))
            .help(L10n.tr("拖动调整位置，双击复位", "Drag to move, double-click to reset"))
    }
}

/// The selected rectangle stays in the same panel when switching modes.
struct CaptureModeBar: View {
    static let size = CGSize(width: 230, height: 40)
    @Bindable var document: MarkupDocument
    @Environment(\.colorScheme) private var scheme
    @ObservedObject var language = InterfaceLanguage.shared

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
        HStack(spacing: 4) {
            CaptureGrip()
            choice(false, L10n.tr("截图", "Capture"), "camera.fill")
            choice(true, L10n.tr("录屏", "Record"), "video.fill")
        }
        .padding(4)
        .frame(width: Self.size.width, height: Self.size.height)
        .background(Color(white: scheme == .dark ? 0.14 : 0.992, opacity: 0.98), in: shape)
        .overlay(shape.strokeBorder(.primary.opacity(0.12)))
        .environment(\.layoutDirection, language.resolved.isRightToLeft ? .rightToLeft : .leftToRight)
        .disabled(document.saving)
    }

    private func choice(_ video: Bool, _ title: String, _ symbol: String) -> some View {
        let active = document.recording == video
        let locked = video && document.hasAnnotations
        let hint = locked
            ? L10n.tr("实时录屏不会保留截图标注，请先撤销标注。", "Undo annotations first. They cannot hide content in a live recording.")
            : video ? L10n.tr("设置录屏，点击开始录制后才会录屏", "Configure recording before starting")
                    : L10n.tr("截取并标注当前选区", "Capture and annotate this area")
        return Button {
            guard !active, !locked else { return }
            document.editingColor = false
            document.message = ""
            document.moving = true
            document.recording = video
        } label: {
            ViewThatFits(in: .horizontal) {
                Label(title, systemImage: locked ? "lock.fill" : symbol).fixedSize()
                Image(systemName: locked ? "lock.fill" : symbol)
            }
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(active ? Color.white : Color.primary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(active ? (video ? Color.red : Color.managerFill) : Color.clear,
                        in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .modifier(ToolFeedback(radius: 9, tint: active ? .white : .managerAccent))
        .disabled(locked)
        .help(title + " · " + hint)
        .accessibilityLabel(title)
        .accessibilityHint(hint)
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

struct SelectionToolbar: View {
    enum Action { case record, pin, palette, ocr, translate, copy, save, done, cancel, move }

    @Bindable var document: MarkupDocument
    let perform: (Action) -> Void
    @Environment(\.colorScheme) private var scheme
    @ObservedObject var language = InterfaceLanguage.shared

    private static let offersTranslation = DesktopShortcut.textActions.contains(.translate)
    static let barWidth: CGFloat = 776 + (offersTranslation ? SelectionItemStyle.slotWidth : 0)
    static func barHeight(_ doc: MarkupDocument) -> CGFloat {
        if doc.recording { return 86 }
        if doc.editingColor { return 184 }
        return doc.moving && doc.message.isEmpty ? 46 : 86
    }

    private static let tools: [MarkupTool] = [
        .rectangle, .oval, .line, .arrow, .pen, .mosaic, .text, .number, .drop, .highlight, .redact, .picker
    ]

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
        HStack(alignment: .top, spacing: 0) {
            CaptureGrip().frame(width: 24, height: 46)
            if document.recording {
                RecordingStrip(document: document, begin: { perform(.record) }, cancel: { perform(.cancel) })
            } else { controls }
        }
        .frame(width: Self.barWidth, height: Self.barHeight(document))
        .background(Color(white: scheme == .dark ? 0.14 : 0.992, opacity: 0.97), in: shape)
        .overlay(shape.strokeBorder(.primary.opacity(0.12)))
        .environment(\.layoutDirection, language.resolved.isRightToLeft ? .rightToLeft : .leftToRight)
        .disabled(document.saving)
    }

    private var controls: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                item("arrow.up.and.down.and.arrow.left.and.right", L10n.tr("移动选区 · 双击完成 · Tab 隐藏工具栏", "Move selection · Double-click to finish · Tab hides toolbar"),
                     selected: document.moving) { perform(.move) }
                ForEach(Self.tools) { tool in
                    let icon = tool == .pen ? "pencil" : tool.icon
                    item(icon, tool == .drop ? tool.title + "  D" : tool.title, selected: !document.moving && document.tool == tool) {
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
                item("pin.fill", L10n.tr("钉在桌面", "Pin to desktop") + "  ⌘P") { perform(.pin) }
                item("text.viewfinder", L10n.tr("识别文字", "Recognize text")) { perform(.ocr) }
                if Self.offersTranslation {
                    item(DesktopShortcut.translate.icon, L10n.tr("翻译选区文字", "Translate selected text")) { perform(.translate) }
                }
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

    private func item(_ icon: String, _ title: String, selected: Bool = false, prominent: Bool = false,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            if icon == MarkupTool.drop.icon {
                DropMarkerIcon()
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
            if !document.moving {
                if document.tool.isShape { ShapeFillControl(document: document) }
                if document.tool == .picker {
                    swatch(document.color, selected: false)
                    Button(action: copyHex) {
                        Label(document.color.hex, systemImage: "doc.on.doc")
                            .font(.system(.callout, design: .monospaced))
                    }
                    .help(L10n.tr("复制 HEX 色值", "Copy HEX"))
                } else if !document.usesMosaic {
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
                        .accessibilityAddTraits(document.editingColor ? .isSelected : [])
                        .accessibilityValue(document.color.hex)
                        .help(L10n.tr("自定义颜色或输入 HEX", "Choose a color or enter HEX"))
                    separator
                }
                if document.showsSize { MarkupSizeControl(document: document) }
            }
            Spacer(minLength: 0)
            let hint = document.warning.isEmpty ? document.toolHint : document.warning
            Text(hint).foregroundStyle(document.warning.isEmpty ? Color.secondary : .orange)
                .lineLimit(2).help(hint)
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

    private func copyHex() {
        let board = NSPasteboard.general
        board.clearContents()
        document.message = board.setString(document.color.hex, forType: .string)
            ? L10n.tr("色值已复制", "Color copied") : L10n.tr("复制失败", "Copy failed")
    }
}

private struct SelectionItemStyle: ButtonStyle {
    static let slotWidth: CGFloat = 32
    let selected: Bool
    let prominent: Bool
    @Environment(\.isEnabled) private var enabled
    @State private var hovering = false
    @Environment(\.reduceWorkspaceMotion) private var reduced

    func makeBody(configuration: Configuration) -> some View {
        let engaged = enabled && (hovering || configuration.isPressed)
        let tint = Color.managerAccent
        let fill = prominent ? Color.managerFill : (selected ? tint.opacity(0.14) : Color.clear)
        configuration.label
            .foregroundStyle(prominent ? .white : (selected ? tint : .primary))
            .frame(width: 30, height: 30)
            .background(fill, in: RoundedRectangle(cornerRadius: 8))
            .background(Color.primary.opacity(engaged ? 0.09 : 0), in: RoundedRectangle(cornerRadius: 8))
            .opacity(enabled ? (configuration.isPressed ? 0.6 : 1) : 0.28)
            .scaleEffect(!reduced && engaged && prominent ? 1.06 : 1)
            .frame(width: Self.slotWidth, height: 32)
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
            .animation(reduced ? nil : .easeOut(duration: 0.1), value: engaged)
    }
}
