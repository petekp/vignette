import AppKit
import QuartzCore

/// Live ink's veil on the demo's small Mac. It dims the screen round the box being drawn, as `LiveVeil` dims a
/// display: it comes in as the drag draws the box and lifts at the first letter typed or when the field is sent.
/// A click on a point has no box and gets none. It draws with `LiveVeilDrawing` and takes `LiveVeil`'s times.
/// The menu bar stays as it is, since live ink's veil is under the real one.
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

    /// Shows the veil round `pin`'s box, whose id is `id`, following it while it is drawn. A pin with no box
    /// lifts the veil that is up.
    func show(_ pin: LivePin, id: Mark.ID) {
        guard id != lifted else { return }
        guard let box = box(of: pin, id: id) else {
            if let shown { lift(from: shown.pin) }
            return
        }
        let opening = LiveVeilOpening(boxes: [box])
        guard let shown, shown.pin == id else { return replace(with: opening, for: id) }
        shown.drawing.move(to: opening)
    }

    /// Lifts the veil that is up for `id`.
    func lift(from id: Mark.ID) {
        guard let shown, shown.pin == id else { return }
        lifted = id
        self.shown = nil
        retire(shown.drawing, over: LiveVeil.lift)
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

    /// The new veil is in before the one before goes, as `LiveVeil.replace` does.
    private func replace(with opening: LiveVeilOpening, for pin: Mark.ID) {
        let old = shown
        let drawing = LiveVeilDrawing(opening, over: CGRect(x: 0, y: 0, width: covered.bounds.width / scale, height: covered.bounds.height / scale))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        drawing.root.setAffineTransform(CGAffineTransform(scaleX: scale, y: scale))
        covered.addSublayer(drawing.root)
        CATransaction.commit()
        // The demo's page is the black sky in both appearances.
        drawing.fade(to: Settings.shared.data.ui.liveInkVeilDark, duration: LiveVeil.fadeIn)
        shown = (pin, drawing)
        if let old { retire(old.drawing, over: LiveVeil.fadeIn) }
    }

    private func retire(_ drawing: LiveVeilDrawing, over duration: CFTimeInterval) {
        drawing.fade(to: 0, duration: duration) {
            MainActor.assumeIsolated { drawing.root.removeFromSuperlayer() }
        }
    }

    /// `pin`'s box in live ink's points, in the covered part, if it has one large enough to be a box.
    private func box(of pin: LivePin, id: Mark.ID) -> LiveVeilOpening.Box? {
        guard case .area(let frame, let tip) = pin.place else { return nil }
        let live = CGRect(x: (frame.minX - covered.frame.minX) / scale, y: (frame.minY - covered.frame.minY) / scale,
                          width: frame.width / scale, height: frame.height / scale)
        let room = CGRect(x: 0, y: 0, width: covered.bounds.width / scale, height: covered.bounds.height / scale)
        let livePin = LivePin(number: pin.number, at: .area(live, tip: tip), on: room, markStyle: InkDemoPlayer.markStyle())
        return LiveVeilOpening.Box(livePin, id: id, smallest: Settings.shared.data.ui.smallestRectangle)
    }
}
