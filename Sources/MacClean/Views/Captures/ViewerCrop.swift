import AppKit
import SwiftUI
import MacCleanKit

/// All edit geometry is in original, top-left image pixels. View points are
/// used only for hit testing and presentation, regardless of display scale.
struct ViewerCrop: View {
    let image: CGImage
    let apply: (CGImage) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var ratio = CropRatio.free
    @State private var selection: CGRect?
    @State private var ratioBasis: CGRect?
    @State private var drag: CropDrag?
    @State private var failed = false

    private var extent: CGRect {
        CGRect(x: 0, y: 0, width: image.width, height: image.height)
    }

    private var box: CGRect { selection ?? extent }
    private var dimensions: String { "\(Int(box.width)) × \(Int(box.height)) px" }

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 7) {
                Image(systemName: "crop").font(.title2).foregroundStyle(Color.managerAccent)
                Text(L10n.tr("裁剪", "Crop")).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                Spacer()
                ForEach(CropRatio.allCases, id: \.self) { item in
                    Button(item.title) { changeRatio(item) }
                        .buttonStyle(ToolActionStyle(ratio == item ? .primary : .secondary, compact: true))
                        .accessibilityAddTraits(ratio == item ? .isSelected : [])
                        .disabled(!item.fits(extent.size))
                }
                Spacer()
                Button {
                    selection = nil
                    ratioBasis = nil
                    drag = nil
                    ratio = .free
                    failed = false
                } label: {
                    Label(L10n.tr("重置", "Reset"), systemImage: "arrow.counterclockwise")
                }
                .buttonStyle(ToolActionStyle(.secondary, compact: true))
            }
            GeometryReader { proxy in
                let layout = CropLayout(view: proxy.size, bounds: extent)
                let visibleBox = layout.project(box)
                ZStack(alignment: .topLeading) {
                    Color.black.opacity(0.78)
                    Image(decorative: image, scale: 1, orientation: .up)
                        .resizable()
                        .frame(width: layout.canvas.width, height: layout.canvas.height)
                        .position(x: layout.canvas.midX, y: layout.canvas.midY)
                    guides(visibleBox, canvas: layout.canvas)
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .local)
                    .onChanged { event in
                        let operation = drag ?? CropDrag(start: event.startLocation, layout: layout,
                                                        selection: box, redraw: NSEvent.modifierFlags.contains(.option))
                        if drag == nil { drag = operation; ratioBasis = nil }
                        selection = operation.result(at: event.location, ratio: ratio)
                        failed = false
                    }
                    .onEnded { event in
                        if let drag { selection = drag.result(at: event.location, ratio: ratio) }
                        drag = nil
                    })
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let point):
                        let operation = drag ?? CropDrag(start: point, layout: layout, selection: box,
                                                        redraw: NSEvent.modifierFlags.contains(.option))
                        operation.cursor(dragging: drag != nil).set()
                    case .ended: NSCursor.arrow.set()
                    }
                }
            }
            .environment(\.layoutDirection, .leftToRight)
            .clipShape(RoundedRectangle(cornerRadius: 13))
            .focusable()
            .onMoveCommand { direction in
                var next = box
                switch direction {
                case .up: next.origin.y -= 1
                case .down: next.origin.y += 1
                case .left: next.origin.x -= 1
                case .right: next.origin.x += 1
                default: return
                }
                ratioBasis = nil
                selection = CropLayout.constrain(next, to: extent)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(L10n.tr("裁剪区域", "Crop area"))
            .accessibilityValue("X \(Int(box.minX)) · Y \(Int(box.minY)) · " + dimensions)
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(dimensions).font(.system(.headline, design: .rounded)).monospacedDigit()
                    if failed {
                        Text(L10n.tr("无法裁剪此区域，请重新框选。", "Cannot crop this area. Select another region."))
                            .font(.callout).foregroundStyle(.red)
                    } else {
                        Text(L10n.tr("拖动选区或边角来调整，按住 ⌥ 拖动可重新框选。",
                                     "Drag the selection or its edges. Option-drag to draw a new crop."))
                            .font(.callout).foregroundStyle(Color.managerMuted)
                    }
                }
                Spacer(minLength: 0)
                Button(L10n.tr("取消", "Cancel")) { dismiss() }
                    .keyboardShortcut(.cancelAction).buttonStyle(ToolActionStyle(.secondary))
                Button(L10n.tr("完成", "Done")) {
                    guard let result = image.cropping(to: box) else { failed = true; return }
                    apply(result)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction).buttonStyle(ToolActionStyle(.primary))
                .disabled(drag != nil)
            }
        }
        .padding(18)
        .frame(width: 740, height: 510)
        .background(Color.managerCanvas)
        .onDisappear { NSCursor.arrow.set() }
    }

    private func changeRatio(_ next: CropRatio) {
        guard next != ratio else { return }
        drag = nil
        failed = false
        ratio = next
        // Switching presets should not repeatedly shrink an untouched crop.
        let base = ratioBasis ?? box
        guard let unit = next.unit else {
            selection = base
            ratioBasis = nil
            return
        }
        ratioBasis = base
        let count = max(1, floor(min(base.width / unit.width, base.height / unit.height)))
        let size = CGSize(width: unit.width * count, height: unit.height * count)
        selection = CropLayout.constrain(CGRect(x: base.midX - size.width / 2, y: base.midY - size.height / 2,
                                                width: size.width, height: size.height), to: extent)
    }

    private func guides(_ rect: CGRect, canvas: CGRect) -> some View {
        Canvas { context, _ in
            var shade = Path(canvas)
            shade.addRect(rect)
            context.fill(shade, with: .color(.black.opacity(0.58)), style: FillStyle(eoFill: true))
            context.stroke(Path(rect), with: .color(.black.opacity(0.45)), lineWidth: 3)
            context.stroke(Path(rect), with: .color(.white), lineWidth: 1.5)
            if min(rect.width, rect.height) > 30 {
                var grid = Path()
                for index in [1, 2] {
                    let x = rect.minX + rect.width * CGFloat(index) / 3
                    let y = rect.minY + rect.height * CGFloat(index) / 3
                    grid.move(to: CGPoint(x: x, y: rect.minY))
                    grid.addLine(to: CGPoint(x: x, y: rect.maxY))
                    grid.move(to: CGPoint(x: rect.minX, y: y))
                    grid.addLine(to: CGPoint(x: rect.maxX, y: y))
                }
                context.stroke(grid, with: .color(.black.opacity(0.18)), lineWidth: 1.5)
                context.stroke(grid, with: .color(.white.opacity(0.66)), lineWidth: 0.8)
            }
            for x in [rect.minX, rect.midX, rect.maxX] {
                for y in [rect.minY, rect.midY, rect.maxY] {
                    if x == rect.midX && (y == rect.midY || rect.width < 28) { continue }
                    if y == rect.midY && rect.height < 28 { continue }
                    let handle = Path(ellipseIn: CGRect(x: x - 4.5, y: y - 4.5, width: 9, height: 9))
                    context.fill(handle, with: .color(Color.managerFill))
                    context.stroke(handle, with: .color(.white), lineWidth: 1.5)
                }
            }
        }
        .allowsHitTesting(false)
    }
}

private enum CropRatio: CaseIterable {
    case free, square, standard, wide
    var title: String {
        switch self {
        case .free: L10n.tr("自由", "Free")
        case .square: L10n.tr("正方形", "Square")
        case .standard: "4:3"
        case .wide: "16:9"
        }
    }
    var unit: CGSize? {
        switch self {
        case .free: nil
        case .square: CGSize(width: 1, height: 1)
        case .standard: CGSize(width: 4, height: 3)
        case .wide: CGSize(width: 16, height: 9)
        }
    }
    func fits(_ size: CGSize) -> Bool {
        guard let unit else { return true }
        return size.width >= unit.width && size.height >= unit.height
    }
}

private struct CropLayout {
    let canvas: CGRect
    let bounds: CGRect
    let scale: CGFloat

    init(view: CGSize, bounds: CGRect) {
        self.bounds = bounds
        scale = min(max(1, view.width - 32) / bounds.width, max(1, view.height - 32) / bounds.height)
        let w = bounds.width * scale
        let h = bounds.height * scale
        canvas = CGRect(x: (view.width - w) / 2, y: (view.height - h) / 2, width: w, height: h)
    }

    func project(_ pixels: CGRect) -> CGRect {
        CGRect(x: canvas.minX + pixels.minX * scale, y: canvas.minY + pixels.minY * scale,
               width: pixels.width * scale, height: pixels.height * scale)
    }

    func pixel(_ point: CGPoint) -> CGPoint {
        let x = ((point.x - canvas.minX) / scale).rounded()
        let y = ((point.y - canvas.minY) / scale).rounded()
        return CGPoint(x: min(bounds.width, max(0, x)), y: min(bounds.height, max(0, y)))
    }

    static func constrain(_ rect: CGRect, to bounds: CGRect) -> CGRect {
        let w = min(bounds.width, max(1, rect.width.rounded()))
        let h = min(bounds.height, max(1, rect.height.rounded()))
        return CGRect(x: min(bounds.width - w, max(0, rect.minX.rounded())),
                      y: min(bounds.height - h, max(0, rect.minY.rounded())), width: w, height: h)
    }
}

/// Freeze the hit target at mouse-down. Moving across a corner does not
/// silently switch from resizing the box to moving its contents.
private struct CropDrag {
    let layout: CropLayout
    let initial: CGRect
    let start: CGPoint
    private enum Handle { case draw, move, resize(CGFloat, CGFloat) }
    private let handle: Handle

    init(start point: CGPoint, layout: CropLayout, selection: CGRect, redraw: Bool) {
        self.layout = layout
        self.initial = selection
        self.start = layout.pixel(point)
        let rect = layout.project(selection)
        func hit(_ value: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat {
            // Keep even a tiny region movable, and let the outer halves of its
            // handles remain easy to grab beyond the selection.
            let tolerance: CGFloat = value < low || value > high ? 8 : min(8, (high - low) / 3)
            let left = abs(value - low)
            let right = abs(value - high)
            guard min(left, right) <= tolerance else { return 0 }
            return left <= right ? -1 : 1
        }
        let x = hit(point.x, rect.minX, rect.maxX)
        let y = hit(point.y, rect.minY, rect.maxY)
        if redraw { handle = .draw }
        else if (x != 0 || y != 0) && rect.insetBy(dx: -8, dy: -8).contains(point) { handle = .resize(x, y) }
        else if selection != layout.bounds && rect.contains(point) { handle = .move }
        else { handle = .draw }
    }

    func cursor(dragging: Bool) -> NSCursor {
        switch handle {
        case .draw: .crosshair
        case .move: dragging ? .closedHand : .openHand
        case .resize(let x, let y): x == 0 ? .resizeUpDown : y == 0 ? .resizeLeftRight : .crosshair
        }
    }

    func result(at point: CGPoint, ratio: CropRatio) -> CGRect {
        let end = layout.pixel(point)
        let dx = end.x - start.x
        let dy = end.y - start.y
        let pivot: CGPoint
        let x: CGFloat
        let y: CGFloat
        var width = initial.width
        var height = initial.height
        switch handle {
        case .move:
            return CropLayout.constrain(initial.offsetBy(dx: dx, dy: dy), to: layout.bounds)
        case .draw:
            pivot = start
            x = dx < 0 ? -1 : 1
            y = dy < 0 ? -1 : 1
            width = abs(dx)
            height = abs(dy)
        case let .resize(horizontal, vertical):
            x = horizontal
            y = vertical
            pivot = CGPoint(x: x < 0 ? initial.maxX : x > 0 ? initial.minX : initial.midX,
                            y: y < 0 ? initial.maxY : y > 0 ? initial.minY : initial.midY)
            width += dx * x
            height += dy * y
        }
        func available(_ anchor: CGFloat, _ sign: CGFloat, _ limit: CGFloat) -> CGFloat {
            if sign == 0 { return 2 * min(anchor, limit - anchor) }
            return sign < 0 ? anchor : limit - anchor
        }
        let limitW = available(pivot.x, x, layout.bounds.width)
        let limitH = available(pivot.y, y, layout.bounds.height)
        if let unit = ratio.unit {
            // Dragging one edge fixes the opposite edge and centers the
            // perpendicular dimension. Corners project onto the ratio line.
            let w = x == 0 ? 0 : unit.width
            let h = y == 0 ? 0 : unit.height
            let desired = (width * w + height * h) / (w * w + h * h)
            let maximum = floor(min(limitW / unit.width, limitH / unit.height))
            let count = max(1, min(maximum, desired.rounded()))
            width = unit.width * count
            height = unit.height * count
        } else {
            width = max(1, min(width, limitW))
            height = max(1, min(height, limitH))
        }
        let originX = pivot.x - width * (1 - x) / 2
        let originY = pivot.y - height * (1 - y) / 2
        return CropLayout.constrain(CGRect(x: originX, y: originY, width: width, height: height), to: layout.bounds)
    }
}
