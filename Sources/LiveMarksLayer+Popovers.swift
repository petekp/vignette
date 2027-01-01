import AppKit

extension LiveMarksLayer {
    /// Keeps the replies and the note on the screen after the marks moved with their window.
    func keepPopoversOnScreen() {
        for (id, record) in drawn where !record.finished {
            popovers[id]?.keepOnScreen { [weak self] in self?.pinFrames(except: record.mark?.popover?.anchor) ?? [] }
        }
        guard let note else { return }
        note.panel.keepOnScreen { [weak self] in self?.pinFrames(except: note.place.anchor) ?? [] }
    }

    /// Holds an open comment or a reply.
    var holdsPopover: Bool { note != nil || !popovers.isEmpty }

    /// Takes the replies and the note that one of the windows `over` theirs lies over out of sight, and brings them back
    /// (`HangingPopover.hide`).
    func hidePopovers(under over: HangingPopover.Over, now: CFTimeInterval) {
        for popover in popovers.values { popover.hide(under: over, now: now) }
        note?.panel.hide(under: over, now: now)
    }

    /// A key went to the app at `now`, which may open its list again.
    func keepPopoversHidden(from now: CFTimeInterval) { hidePopovers(under: HangingPopover.Over(isUnsure: true), now: now) }

    /// The teardrop of every pin drawn here but `anchor`, and the area `anchor` marks, which a popover beside it
    /// keeps clear of, in global top-left points.
    private func pinFrames(except anchor: Mark.ID?) -> [CGRect] {
        guard let host, let hostLayer = host.layer, let window = host.window, let style = markStyle?.pin else { return [] }
        return drawn.compactMap { id, record in
            guard let pin = record.mark?.livePin, let frame = id == anchor ? pin.area : pin.square(style) else { return nil }
            return StateReport.flipped(window.convertToScreen(host.convert(record.holder.convert(frame, to: hostLayer), to: nil)))
        }
    }

    /// The marks go to a screen of another scale. Only pins draw at it; other marks keep the scale they were made at.
    func setScale(_ scale: CGFloat) {
        guard contentsScale != scale else { return }
        contentsScale = scale
        for record in drawn.values { record.pin?.setScale(scale) }
    }

    /// The marks came to rest over something else: each pin takes the edge that stands out there.
    func readScreenBehindPins() {
        for record in drawn.values { record.pin?.readScreen() }
    }

    /// Fades `layer` out over `removalFade` and takes it off.
    static func fadeOut(_ layer: CALayer) {
        let fade = removalFade
        guard fade > 0, layer.opacity > 0 else { layer.removeFromSuperlayer(); return }
        CATransaction.begin()
        CATransaction.setCompletionBlock { layer.removeFromSuperlayer() }
        let out = CABasicAnimation(keyPath: "opacity")
        out.fromValue = layer.presentation()?.opacity ?? layer.opacity
        out.toValue = 0
        out.duration = fade
        out.timingFunction = CAMediaTimingFunction(name: .easeIn)
        layer.opacity = 0
        layer.add(out, forKey: "fade")
        CATransaction.commit()
    }
}
