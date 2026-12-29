import AppKit
import SwiftUI

/// Zero fits the viewport. Positive values are screen pixels per original
/// image pixel, independent of both the preview's sample size and the display.
struct ViewerCanvas: NSViewRepresentable {
    let frame: ViewerFrame
    let identity: URL
    let rotation: Int
    let mirrored: Bool
    let playing: Bool
    @Binding var zoom: Double
    let step: (Int) -> Void

    func makeNSView(context: Context) -> ViewerSurface {
        ViewerSurface(frame: .zero)
    }

    func updateNSView(_ view: ViewerSurface, context: Context) {
        view.configure(self, zoom: zoom)
    }

    static func dismantleNSView(_ view: ViewerSurface, coordinator: ()) {
        view.disconnect()
    }
}

final class ViewerSurface: NSView {
    private var source: CGImage?
    private var original = CGSize.zero
    private var identity: URL?
    private var turns = 0
    private var mirrored = false
    private var zoom: Double = 0
    private var offset = CGPoint.zero
    private var drag: (point: CGPoint, origin: CGPoint)?
    private var zoomChanged: ((Double) -> Void)?
    private var navigate: ((Int) -> Void)?

    private enum Gesture { case undecided, horizontal, vertical, consumed }
    private var gesture = Gesture.undecided
    private var motion = CGPoint.zero
    private var lastSwipe = -Double.infinity

    private var animation: NSBitmapImageRep?
    private var frameCount = 0
    private var frameIndex = 0
    private var playing = false
    private var timer: Task<Void, Never>?

    override var isOpaque: Bool { false }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func configure(_ input: ViewerCanvas, zoom requested: Double) {
        let replaced = identity != input.identity
        let newTurns = ((input.rotation % 4) + 4) % 4
        if replaced || source !== input.frame.image {
            stopClock()
            source = input.frame.image
            identity = input.identity
            animation = nil
            frameIndex = 0
            frameCount = 0
            if let bytes = input.frame.animated, let rep = NSBitmapImageRep(data: bytes),
               let count = rep.value(forProperty: .frameCount) as? NSNumber, count.intValue > 1 {
                animation = rep
                frameCount = count.intValue
                rep.setProperty(.currentFrame, withValue: 0)
            }
        }
        if replaced || turns != newTurns || requested == 0 {
            drag = nil
            offset = .zero
        }
        original = CGSize(width: max(input.frame.width, 1), height: max(input.frame.height, 1))
        turns = newTurns
        mirrored = input.mirrored
        zoom = requested.isFinite && requested > 0 ? requested : 0
        zoomChanged = { input.zoom = $0 }
        navigate = input.step
        playing = input.playing
        constrain()
        updateClock()
    }

    func disconnect() {
        stopClock()
        animation = nil
        source = nil
        zoomChanged = nil
        navigate = nil
    }

    private var backing: CGFloat { window?.backingScaleFactor ?? 1 }

    private var rotated: CGSize {
        turns.isMultiple(of: 2) ? original : CGSize(width: original.height, height: original.width)
    }

    private var fit: CGFloat {
        guard bounds.width > 0, bounds.height > 0, rotated.width > 0, rotated.height > 0 else { return 1 }
        return min(bounds.width / rotated.width, bounds.height / rotated.height) * backing
    }

    private var factor: CGFloat { (zoom > 0 ? CGFloat(zoom) : fit) / backing }

    private var overflow: CGPoint {
        CGPoint(x: max(0, rotated.width * factor - bounds.width) / 2,
                y: max(0, rotated.height * factor - bounds.height) / 2)
    }

    private var movable: Bool { overflow.x > 0 || overflow.y > 0 }

    private func constrain(cursor: Bool = true) {
        let limits = overflow
        offset.x = max(-limits.x, min(limits.x, offset.x))
        offset.y = max(-limits.y, min(limits.y, offset.y))
        needsDisplay = true
        if cursor { window?.invalidateCursorRects(for: self) }
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        constrain()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        constrain()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        constrain()
        updateClock()
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        if movable { addCursorRect(bounds, cursor: .openHand) }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.clear(dirtyRect)
        guard let image = animation?.cgImage ?? source else { return }
        let ratio = factor
        let size = CGSize(width: original.width * ratio, height: original.height * ratio)
        let halfWidth = rotated.width * ratio / 2
        let halfHeight = rotated.height * ratio / 2
        // Snap the outer edges to actual pixels, including odd-sized images.
        let displayScale = backing
        let left = ((bounds.midX + offset.x - halfWidth) * displayScale).rounded() / displayScale
        let bottom = ((bounds.midY + offset.y - halfHeight) * displayScale).rounded() / displayScale
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: left + halfWidth, y: bottom + halfHeight)
        if mirrored { context.scaleBy(x: -1, y: 1) }
        context.rotate(by: -CGFloat(turns) * .pi / 2)
        let magnification = size.width * displayScale / CGFloat(image.width)
        context.interpolationQuality = magnification >= 3 || abs(magnification - 1) < 0.0001 ? .none : .high
        context.draw(image, in: CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height))
    }

    // Anchor the same image point under the cursor throughout a gesture.
    private func setZoom(_ target: Double, at event: NSEvent) {
        guard source != nil, target.isFinite else { return }
        let previous = factor
        let point = convert(event.locationInWindow, from: nil)
        zoom = target == 0 ? 0 : min(max(64, fit), max(min(0.01, fit), target))
        if zoom == 0 { offset = .zero }
        else if previous > 0 {
            let ratio = factor / previous
            offset.x = (point.x - bounds.midX) * (1 - ratio) + offset.x * ratio
            offset.y = (point.y - bounds.midY) * (1 - ratio) + offset.y * ratio
        }
        drag = nil
        constrain()
        zoomChanged?(zoom)
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            setZoom(zoom == 0 ? 1 : 0, at: event)
        } else if movable {
            drag = (convert(event.locationInWindow, from: nil), offset)
            NSCursor.closedHand.set()
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let drag else { return }
        let current = convert(event.locationInWindow, from: nil)
        offset.x = drag.origin.x + current.x - drag.point.x
        offset.y = drag.origin.y + current.y - drag.point.y
        constrain(cursor: false)
    }

    override func mouseUp(with event: NSEvent) {
        guard drag != nil else { return }
        drag = nil
        (movable ? NSCursor.openHand : NSCursor.arrow).set()
    }

    override func smartMagnify(with event: NSEvent) {
        setZoom(zoom == 0 ? 1 : 0, at: event)
    }

    override func magnify(with event: NSEvent) {
        guard event.magnification != 0 else { return }
        setZoom(factor * backing * max(0.05, 1 + event.magnification), at: event)
    }

    override func swipe(with event: NSEvent) {
        // Some trackpads also deliver a discrete swipe after a scroll.
        guard event.deltaX != 0, event.timestamp - lastSwipe > 0.25 else { return }
        lastSwipe = event.timestamp
        navigate?(event.deltaX > 0 ? -1 : 1)
    }

    override func scrollWheel(with event: NSEvent) {
        // Ignore inertial tails, particularly after crossing into the next image.
        guard event.momentumPhase.isEmpty else { return }
        let dx = event.scrollingDeltaX
        let dy = event.scrollingDeltaY
        if event.hasPreciseScrollingDeltas && !event.phase.isEmpty {
            if event.phase.contains(.began) {
                gesture = .undecided
                motion = .zero
            }
            if event.phase.contains(.cancelled) || event.phase.contains(.ended) {
                if gesture == .consumed { lastSwipe = event.timestamp }
                gesture = .undecided
                motion = .zero
                return
            }
            motion.x += dx
            motion.y += dy
            if gesture == .undecided {
                guard max(abs(motion.x), abs(motion.y)) >= 3 else { return }
                gesture = abs(motion.x) > abs(motion.y) * 1.2 ? .horizontal : .vertical
            }
            if gesture == .horizontal && abs(motion.x) >= 52 {
                gesture = .consumed
                lastSwipe = event.timestamp
                navigate?(motion.x > 0 ? -1 : 1)
                return
            }
            guard gesture == .vertical else { return }
        }
        guard dy != 0 else { return }
        let delta = dy * (event.hasPreciseScrollingDeltas ? 0.008 : 0.12)
        setZoom(factor * backing * exp(min(0.6, max(-0.6, delta))), at: event)
    }

    private func stopClock() {
        timer?.cancel()
        timer = nil
    }

    private func updateClock() {
        guard playing, window != nil, let animation, frameCount > 1 else { stopClock(); return }
        guard timer == nil else { return }
        let duration = (animation.value(forProperty: .currentFrameDuration) as? NSNumber)?.doubleValue ?? 0.1
        let delay = duration.isFinite && duration > 0 ? min(3600, max(0.01, duration)) : 0.1
        timer = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            guard !Task.isCancelled, let self else { return }
            self.timer = nil
            guard self.playing, let rep = self.animation, self.frameCount > 1 else { return }
            self.frameIndex = (self.frameIndex + 1) % self.frameCount
            rep.setProperty(.currentFrame, withValue: self.frameIndex)
            self.needsDisplay = true
            self.updateClock()
        }
    }
}
