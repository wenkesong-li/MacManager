import AppKit
import MacCleanKit
import Observation

@MainActor
@Observable
final class CapturePins: NSObject, NSWindowDelegate {
    static let shared = CapturePins()
    private var windows: [PinWindow] = []
    var count: Int { windows.count }

    func show(_ image: CGImage) {
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main
        else { return }
        let panel = PinWindow(image: image, screen: screen, offset: CGFloat(windows.count % 6) * 26)
        panel.delegate = self
        windows.append(panel)
        panel.orderFrontRegardless()
    }

    func windowWillClose(_ notification: Notification) {
        guard let panel = notification.object as? PinWindow else { return }
        windows.removeAll { $0 === panel }
    }

    func closeAll() {
        for panel in windows { panel.close() }
    }
}

private final class PinImageView: NSImageView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 { (window as? PinWindow)?.editPicture(); return }
        window?.performDrag(with: event)
    }
    override func scrollWheel(with event: NSEvent) {
        if event.modifierFlags.contains(.option) {
            guard let window else { return }
            window.alphaValue = min(1, max(0.2, window.alphaValue + event.scrollingDeltaY * 0.03))
            return
        }
        let speed: CGFloat = event.hasPreciseScrollingDeltas ? 0.007 : 0.1
        (window as? PinWindow)?.resize(by: exp(event.scrollingDeltaY * speed))
    }
    override func magnify(with event: NSEvent) { (window as? PinWindow)?.resize(by: 1 + event.magnification) }
}

private final class PinWindow: NSPanel {
    private let picture = PinImageView()
    private let bitmap: CGImage
    private let pinControls = NSStackView()
    private let percentage = NSButton()
    private let base: CGSize
    private var scale: CGFloat = 1

    init(image: CGImage, screen: NSScreen, offset: CGFloat) {
        bitmap = image
        let factor = screen.backingScaleFactor
        base = CGSize(width: CGFloat(image.width) / factor, height: CGFloat(image.height) / factor)
        let center = NSPoint(x: screen.visibleFrame.midX + offset, y: screen.visibleFrame.midY - offset)
        super.init(contentRect: NSRect(origin: center, size: NSSize(width: 1, height: 1)),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        identifier = CaptureManager.overlayID
        title = L10n.tr("截图贴图", "Pinned screenshot")
        isReleasedWhenClosed = false
        isRestorable = false
        hasShadow = true
        isOpaque = false
        backgroundColor = .clear
        level = .floating
        hidesOnDeactivate = false
        isMovableByWindowBackground = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        let material = NSVisualEffectView()
        material.material = .popover
        material.state = .active
        material.wantsLayer = true
        material.layer?.cornerRadius = 11
        material.layer?.masksToBounds = true
        contentView = material
        picture.image = NSImage(cgImage: image, size: base)
        picture.imageScaling = .scaleProportionallyUpOrDown
        picture.toolTip = L10n.tr("拖动移动，滚动缩放，⌥ 滚动调透明度，双击标注", "Drag to move, scroll to zoom, Option-scroll for opacity, double-click to edit")
        material.addSubview(picture)
        pinControls.orientation = .horizontal
        pinControls.spacing = 8
        pinControls.distribution = .gravityAreas
        pinControls.alignment = .centerY
        material.addSubview(pinControls)
        addButton("minus.magnifyingglass", L10n.tr("缩小", "Zoom out"), #selector(shrink))
        percentage.target = self
        percentage.action = #selector(resetScale)
        percentage.isBordered = false
        percentage.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        percentage.toolTip = L10n.tr("恢复原始比例", "Reset zoom")
        percentage.setAccessibilityLabel(percentage.toolTip)
        percentage.widthAnchor.constraint(equalToConstant: 48).isActive = true
        pinControls.addArrangedSubview(percentage)
        addButton("plus.magnifyingglass", L10n.tr("放大", "Zoom in"), #selector(enlarge))
        addButton("pencil.tip", L10n.tr("标注副本", "Annotate copy"), #selector(editPicture))
        addButton("circle.lefthalf.filled", L10n.tr("切换透明度 · ⌥ 滚动微调", "Opacity · Option-scroll to adjust"), #selector(toggleOpacity))
        addButton("doc.on.doc", L10n.tr("复制图片", "Copy image"), #selector(copyPicture))
        addButton("xmark", L10n.tr("关闭贴图", "Close pin"), #selector(dismissPin))
        let initial = min(1, screen.visibleFrame.width * 0.42 / base.width, screen.visibleFrame.height * 0.55 / base.height)
        resize(by: initial)
    }

    private func addButton(_ symbol: String, _ title: String, _ action: Selector) {
        let button = NSButton(image: NSImage(systemSymbolName: symbol, accessibilityDescription: title) ?? NSImage(),
                              target: self, action: action)
        button.isBordered = false
        button.toolTip = title
        button.setAccessibilityLabel(title)
        button.widthAnchor.constraint(equalToConstant: 25).isActive = true
        pinControls.addArrangedSubview(button)
    }

    func resize(by factor: CGFloat) {
        guard let bounds = (screen ?? NSScreen.main)?.visibleFrame else { return }
        let limit = min(8, (bounds.width - 10) / base.width, (bounds.height - 42) / base.height)
        scale = min(limit, max(0.1, scale * factor))
        let width = (base.width * scale).rounded()
        let height = (base.height * scale).rounded()
        let size = NSSize(width: max(264, width + 10), height: max(76, height + 42))
        let center = NSPoint(x: frame.midX, y: frame.midY)
        let origin = NSPoint(x: max(bounds.minX, min(center.x - size.width / 2, bounds.maxX - size.width)),
                             y: max(bounds.minY, min(center.y - size.height / 2, bounds.maxY - size.height)))
        setFrame(NSRect(origin: origin, size: size), display: true)
        picture.frame = NSRect(x: (size.width - width) / 2, y: 36 + (size.height - 41 - height) / 2,
                               width: width, height: height)
        pinControls.frame = NSRect(x: (size.width - 246) / 2, y: 5, width: 246, height: 26)
        percentage.title = "\(Int((scale * 100).rounded()))%"
    }

    @objc func editPicture() { CaptureEditor.shared.show(bitmap) }
    @objc private func toggleOpacity() {
        alphaValue = alphaValue > 0.8 ? 0.65 : alphaValue > 0.45 ? 0.35 : 1
    }
    @objc private func shrink() { resize(by: 0.8) }
    @objc private func enlarge() { resize(by: 1.25) }
    @objc private func resetScale() { resize(by: 1 / scale) }
    @objc private func dismissPin() { close() }
    @objc private func copyPicture() {
        _ = CaptureManager.shared.copyToClipboard(bitmap)
    }
}
