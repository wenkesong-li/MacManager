import AppKit
import MacCleanKit
import SwiftUI

/// A sample is kept only in this in-memory palette. The sampler is shown only
/// after a user action, and no full-screen image is read by the color tool.
@MainActor
@Observable
final class CaptureColors: NSObject, NSWindowDelegate {
    static let shared = CaptureColors()
    private(set) var history: [CaptureSwatch] = []
    private(set) var palette: [CaptureSwatch] = []
    var selected = CaptureSwatch.presets[0]
    private(set) var sampling = false
    @ObservationIgnored private var panel: NSPanel?
    @ObservationIgnored private var sampler: NSColorSampler?

    func pick() {
        guard !sampling else { return }
        let sampler = NSColorSampler()
        sampling = true
        self.sampler = sampler
        sampler.show { [weak self] color in
            Task { @MainActor in
                guard let self else { return }
                self.sampling = false
                self.sampler = nil
                guard let color else { return }
                self.show([CaptureSwatch(color)])
            }
        }
    }

    func show(_ colors: [CaptureSwatch]) {
        guard let first = colors.first else { return }
        palette = colors
        selected = first
        for c in colors.reversed() {
            history.removeAll { $0 == c }
            history.insert(c, at: 0)
        }
        history = Array(history.prefix(10))
        if let panel { panel.makeKeyAndOrderFront(nil); return }
        let box = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 410, height: 315),
                          styleMask: [.nonactivatingPanel, .titled, .closable], backing: .buffered, defer: false)
        box.hidesOnDeactivate = false
        box.isReleasedWhenClosed = false
        box.isRestorable = false
        box.level = .floating
        box.delegate = self
        box.identifier = CaptureManager.overlayID
        box.title = L10n.tr("取色与配色", "Color picker & palette")
        box.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        box.contentView = NSHostingView(rootView: ColorDesk(colors: self))
        box.setContentSize(NSSize(width: 410, height: 315))
        if let area = (NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main)?.visibleFrame {
            box.setFrameOrigin(NSPoint(x: min(area.maxX-box.frame.width, max(area.minX, NSEvent.mouseLocation.x+15)),
                                       y: min(area.maxY-box.frame.height, max(area.minY, NSEvent.mouseLocation.y-box.frame.height))))
        }
        panel = box
        box.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) { panel = nil }
}

private struct ColorDesk: View {
    let colors: CaptureColors
    @ObservedObject private var language = InterfaceLanguage.shared
    @State private var copied = ""

    var body: some View {
        let c = colors.selected
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 16) {
                RoundedRectangle(cornerRadius: 14).fill(Color(nsColor: c.color))
                    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.primary.opacity(0.12)))
                    .frame(width: 102, height: 104)
                VStack(spacing: 6) {
                    copyRow("HEX", c.hex)
                    copyRow("RGB", c.rgb)
                    copyRow("HSL", c.hsl)
                }
            }
            HStack(spacing: 2) {
                ForEach(colors.palette) { shade in
                    chip(shade).frame(maxWidth: .infinity, minHeight: 36)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 9))
            HStack(spacing: 5) {
                Text(L10n.tr("最近颜色", "Recent")).font(.callout).foregroundStyle(.secondary)
                ForEach(colors.history) { shade in
                    chip(shade).frame(width: 23, height: 23).clipShape(Circle())
                }
                Spacer(minLength: 0)
            }
            Divider()
            HStack {
                paletteButton(L10n.tr("继续取色", "Pick again"), symbol: "eyedropper", action: colors.pick)
                    .disabled(colors.sampling)
                Spacer(minLength: 0)
                paletteButton(L10n.tr("复制色板", "Copy palette"), symbol: "square.on.square") {
                    copy(colors.palette.map(\.hex).joined(separator: ", "))
                }
                Button(copied == c.hex ? L10n.tr("已复制", "Copied") : L10n.tr("复制 HEX", "Copy HEX")) { copy(c.hex) }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(ToolActionStyle(.primary, compact: true)).fixedSize()
            }
        }
        .padding(18)
        .frame(width: 410, height: 315)
        .background(GradientBackgroundView(theme: .files).ignoresSafeArea())
        .environment(\.locale, Locale(identifier: language.resolved.localeIdentifier))
        .environment(\.layoutDirection, language.resolved.isRightToLeft ? .rightToLeft : .leftToRight)
    }

    private func paletteButton(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        ViewThatFits(in: .horizontal) {
            Button(action: action) { Label(title, managerSymbol: symbol) }
                .buttonStyle(ToolActionStyle(.secondary, compact: true)).fixedSize()
            Button(action: action) { ManagerSymbol(symbol) }.buttonStyle(ToolIconStyle())
        }
        .accessibilityLabel(title).help(title)
    }

    private func chip(_ shade: CaptureSwatch) -> some View {
        Button { colors.selected = shade } label: {
            Color(nsColor: shade.color)
                .overlay {
                    if colors.selected == shade {
                        ManagerSymbol("checkmark").font(.caption.bold()).foregroundStyle(shade.darkInk ? Color.black : .white)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(shade.hex).accessibilityLabel(shade.hex)
        .accessibilityAddTraits(colors.selected == shade ? .isSelected : [])
    }

    private func copyRow(_ name: String, _ value: String) -> some View {
        Button { copy(value) } label: {
            HStack {
                Text(name).font(.caption.bold()).foregroundStyle(.secondary)
                Text(value).font(.system(.callout, design: .monospaced)).lineLimit(1).minimumScaleFactor(0.8)
                Spacer()
                ManagerSymbol(copied == value ? "checkmark" : "doc.on.doc")
                    .foregroundStyle(copied == value ? Color.green : .secondary)
            }.padding(.horizontal, 9).frame(height: 30)
                .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
        .modifier(ToolFeedback(radius: 7, tint: .managerAccent))
        .help(L10n.tr("复制", "Copy") + " " + name)
        .accessibilityLabel(L10n.tr("复制", "Copy") + " " + name)
        .accessibilityValue(value)
    }

    private func copy(_ value: String) {
        let board = NSPasteboard.general
        board.clearContents()
        if board.setString(value, forType: .string) { copied = value }
    }
}
