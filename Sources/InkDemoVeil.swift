import AppKit
import QuartzCore

/// Live ink's veil on the demo's small Mac. It dims the screen round the pin being placed, as `LiveVeil` dims a
/// display: it comes in as the drag or the click marks the place, takes in the field once the pin is placed, and
/// lifts at the first letter typed or when the field is sent. It draws with `LiveVeilDrawing` and takes
/// `LiveVeil`'s times. The menu bar stays as it is, since live ink's veil is under the real one.
@MainActor
final class InkDemoVeil {
    /// The screen, with its rounded corners.
    let layer = CALayer()
    /// The screen below the menu bar, which the veil covers.
    private let covered = CALayer()
    private var shown: (pin: Mark.ID, drawing: LiveVeilDrawing)?
    /// The pin the last veil lifted from, which does not bring it back.
    private var lifted: Mark.ID?
    /// The demo's pins are at half size, and so is its veil: it is drawn in live ink's points and scaled down.
    private let scale = InkDemoPlayer.pinScale

    init() {
        layer.anchorPoint = .zero
        layer.masksToBounds = true
        layer.cornerCurve = .continuous
        covered.anchorPoint = .zero
        covered.masksToBounds = true
        layer.addSublayer(covered)
    }

    /// Fits the veil to a screen of `size`, rounded at `corner`, under a menu bar `menuBar` points tall.
    func place(size: CGSize, corner: CGFloat, menuBar: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.frame = CGRect(origin: .zero, size: size)
        layer.cornerRadius = corner
        covered.frame = CGRect(x: 0, y: menuBar, width: size.width, height: size.height - menuBar)
        CATransaction.commit()
    }

    /// Shows the veil round `pin`, whose id is `id`: following its area while it is drawn, and once it is
    /// `placed`, taking in its field's `body` too.
    func show(_ pin: LivePin, id: Mark.ID, markStyle: MarkStyle, body: CGRect?, placed: Bool) {
        guard id != lifted else { return }
        var opening = LiveVeilOpening(area: pin.area.map(live), tip: live(pin.tip), square: live(pin.square(markStyle.pin)))
        if let body { opening = opening.taking(in: live(body)) }
        guard let shown, shown.pin == id else { return replace(with: opening, for: id, over: LiveVeil.fadeIn) }
        if !placed {
            shown.drawing.move(to: opening)
        } else if opening != shown.drawing.opening {
            replace(with: opening, for: id, over: LiveVeil.fadeOver)
        }
    }

    /// Lifts the veil that is up for `id`.
    func lift(from id: Mark.ID) {
        guard let shown, shown.pin == id else { return }
        lifted = id
        self.shown = nil
        retire(shown.drawing, over: LiveVeil.fadeOut)
    }

    /// Takes the veil away at once, as the demo stops or its comment ends.
    func clear() {
        shown = nil
        lifted = nil
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        covered.sublayers?.forEach { $0.removeFromSuperlayer() }
        CATransaction.commit()
    }

    /// The new veil comes in over the one before, which fades as it does, as `LiveVeil.replace` does.
    private func replace(with opening: LiveVeilOpening, for pin: Mark.ID, over duration: CFTimeInterval) {
        let old = shown
        let drawing = LiveVeilDrawing(opening, over: CGSize(width: covered.bounds.width / scale, height: covered.bounds.height / scale))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        drawing.root.setAffineTransform(CGAffineTransform(scaleX: scale, y: scale))
        covered.addSublayer(drawing.root)
        CATransaction.commit()
        if old?.pin != pin { drawing.closeIn(from: LiveVeil.widening, duration: LiveVeil.closing * Settings.shared.motionScale) }
        // The demo's page is the black sky in both appearances.
        drawing.fade(to: Settings.shared.data.ui.liveInkVeilDark, duration: duration)
        shown = (pin, drawing)
        if let old { retire(old.drawing, over: duration) }
    }

    private func retire(_ drawing: LiveVeilDrawing, over duration: CFTimeInterval) {
        drawing.fade(to: 0, duration: duration) {
            MainActor.assumeIsolated { drawing.root.removeFromSuperlayer() }
        }
    }

    /// A point of the stage in live ink's points, in the covered part.
    private func live(_ point: CGPoint) -> CGPoint {
        CGPoint(x: (point.x - covered.frame.minX) / scale, y: (point.y - covered.frame.minY) / scale)
    }

    private func live(_ rect: CGRect) -> CGRect {
        CGRect(origin: live(rect.origin), size: CGSize(width: rect.width / scale, height: rect.height / scale))
    }
}
