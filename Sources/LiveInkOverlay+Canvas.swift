import AppKit
import QuartzCore

extension LiveInkOverlay {
    /// The canvas: the pointer field and the marks. Flipped, so its layers run from
    /// the screen's top-left corner, y down, as the marks' coordinates do.
    final class Canvas: NSView {
        var onInput: ((Input) -> Void)?
        let field: PointerField
        /// The screen's top-left corner in global top-left points, the coordinates marks are in.
        private(set) var origin: CGPoint = .zero
        private let host = CALayer()
        /// The marks, in global points: moved by the screen's origin so each lands on this screen.
        let marksLayer: LiveMarksLayer

        init(frame: CGRect, scale: CGFloat) {
            field = PointerField(scale: scale)
            marksLayer = LiveMarksLayer(scale: scale)
            super.init(frame: frame)
            layer = host
            wantsLayer = true
            host.contentsScale = scale
            host.addSublayer(marksLayer.handedOffLayer)
            host.addSublayer(field.layer)
            marksLayer.anchorPoint = .zero
            host.addSublayer(marksLayer)
            // The panel never becomes key, so only an always-active area hears the pointer move.
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self))
        }

        func fit(origin: CGPoint) {
            self.origin = origin
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for layer in [marksLayer, marksLayer.handedOffLayer] {
                layer.setAffineTransform(CGAffineTransform(translationX: -origin.x, y: -origin.y))
            }
            field.layer.frame = bounds
            CATransaction.commit()
            marksLayer.placePopovers()
        }

        required init?(coder: NSCoder) { fatalError("not used") }

        /// AppKit sets a layer-hosting view's root layer geometry from the view, so the view itself
        /// must be flipped for the marks to run y down.
        override var isFlipped: Bool { true }

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func mouseMoved(with event: NSEvent) { onInput?(.moved(location(of: event))) }
        override func mouseDown(with event: NSEvent) {
            if (window as? LiveInkOverlay)?.tapTakesPresses == true {
                Log.write("[live-ink] error a press reached the overlay while the tap is on")
            }
            onInput?(.pressed(location(of: event)))
        }
        override func mouseDragged(with event: NSEvent) { onInput?(.dragged(location(of: event))) }
        override func mouseUp(with event: NSEvent) { onInput?(.released(location(of: event))) }

        /// In global top-left points.
        private func location(of event: NSEvent) -> CGPoint {
            let local = convert(event.locationInWindow, from: nil)
            return CGPoint(x: local.x + origin.x, y: local.y + origin.y)
        }
    }
}
