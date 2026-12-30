import AppKit
import MacCleanKit
import SwiftUI

/// NSColorPanel would appear behind a screen-level selector. Keep the color
/// picker, including its text field, in the same window as the selection.
struct CaptureInk: View {
    @Bindable var document: MarkupDocument
    @State private var hue = 0.0
    @State private var saturation = 1.0
    @State private var brightness = 1.0
    @State private var code = ""
    private var selected: CaptureSwatch? { CaptureSwatch(hex: code) }

    var body: some View {
        HStack(spacing: 16) {
            Rectangle().fill(LinearGradient(colors: [.white, Color(hue: hue, saturation: 1, brightness: 1)],
                                           startPoint: .leading, endPoint: .trailing))
                .overlay(LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom))
                .overlay(alignment: .topLeading) {
                    Circle().strokeBorder(.white, lineWidth: 2).shadow(radius: 2)
                        .frame(width: 12, height: 12).offset(x: saturation*188-6, y: (1-brightness)*74-6)
                }.frame(width: 188, height: 74).clipShape(RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle()).gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                    saturation = max(0, min(1, drag.location.x/188))
                    brightness = max(0, min(1, 1-drag.location.y/74))
                    updateCode()
                }).accessibilityLabel(L10n.tr("饱和度和亮度", "Saturation and brightness"))
                .environment(\.layoutDirection, .leftToRight)
            VStack(alignment: .leading, spacing: 7) {
                Text(L10n.tr("自定义颜色", "Custom color")).fontWeight(.semibold)
                Capsule().fill(LinearGradient(colors: (0...12).map {
                    Color(hue: Double($0)/12, saturation: 1, brightness: 1)
                }, startPoint: .leading, endPoint: .trailing))
                .overlay(alignment: .leading) {
                    Circle().strokeBorder(.white, lineWidth: 2).shadow(radius: 2).frame(width: 15, height: 15)
                        .offset(x: hue*165-7)
                }
                .frame(width: 165, height: 14).contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                    hue = max(0, min(1, drag.location.x/165))
                    updateCode()
                }).accessibilityLabel(L10n.tr("色相", "Hue"))
                .environment(\.layoutDirection, .leftToRight)
                Text(selected?.rgb ?? L10n.tr("请输入 3 或 6 位 HEX", "Enter 3 or 6 hex digits"))
                    .font(.caption.monospaced()).lineLimit(1).fixedSize().foregroundStyle(.secondary)
            }
            Divider().frame(height: 54)
            RoundedRectangle(cornerRadius: 9).fill(Color(nsColor: (selected ?? document.color).color))
                .frame(width: 44, height: 48).overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(.primary.opacity(0.14)))
            TextField("#RRGGBB", text: $code)
                .environment(\.layoutDirection, .leftToRight)
                .textFieldStyle(.roundedBorder).font(.body.monospaced()).frame(width: 98)
                .accessibilityLabel(L10n.tr("十六进制颜色", "HEX color"))
                .onSubmit(apply).onExitCommand { document.editingColor = false }
                .onChange(of: code) { _, _ in
                    if let selected, selected != shade { read(selected) }
                }
            Button(L10n.tr("应用颜色", "Apply color"), action: apply).buttonStyle(ToolActionStyle(.primary, compact: true)).disabled(selected == nil)
            Button { document.editingColor = false } label: { ManagerSymbol("xmark.circle") }
                .buttonStyle(ToolIconStyle(compact: true)).accessibilityLabel(L10n.tr("关闭调色板", "Close color picker"))
                .help(L10n.tr("关闭调色板", "Close color picker"))
        }
        .onAppear { read(document.color); code = document.color.hex }
        .onChange(of: document.color) { _, new in read(new); code = new.hex }
    }

    private var shade: CaptureSwatch {
        CaptureSwatch(NSColor(hue: hue, saturation: saturation, brightness: brightness, alpha: 1))
    }
    private func read(_ shade: CaptureSwatch) {
        let c = shade.color
        hue = c.hueComponent
        saturation = c.saturationComponent
        brightness = c.brightnessComponent
    }
    private func updateCode() { code = shade.hex }
    private func apply() {
        guard let selected else { return }
        document.setInk(selected)
        document.editingColor = false
    }
}

struct SelectionAppearance: View {
    @AppStorage(CaptureStyle.snapKey) private var snap = true
    @AppStorage(CaptureStyle.tintKey) private var tint = CaptureStyle.blue

    var body: some View {
        Toggle(L10n.tr("自动识别窗口", "Snap to windows"), isOn: $snap)
            .help(L10n.tr("单击选窗口，拖动框选。按住 ⌥ 临时切换，空格切换重叠窗口。", "Click a window or drag a region. Option toggles snapping. Space cycles windows."))
        ColorPicker(L10n.tr("选框", "Border"), selection: Binding(
            get: { Color(nsColor: CaptureSwatch(hex: tint)?.color ?? .systemBlue) },
            set: { tint = CaptureSwatch(NSColor($0)).hex }), supportsOpacity: false)
            .help(L10n.tr("选区边框颜色", "Selection border color"))
            .fixedSize()
    }
}
