import AppKit
import SwiftUI

/// A ring round the logo that empties as a send's grace runs out, linearly, to the absolute deadline: the
/// motion scale does not shorten it, and a card shown late, or a second send of the same file, starts at
/// what is left.
struct GraceRing: View {
    let grace: SendNotice.Grace

    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.25), lineWidth: GraceStroke.width)
            GraceStroke(grace: grace)
        }
    }
}

/// What is left of the grace. Core Animation runs it, so the app does no work while it empties. A `TimelineView`
/// takes a full core on macOS 27 while its window cannot be seen.
private struct GraceStroke: NSViewRepresentable {
    static let width: CGFloat = 2.5
    let grace: SendNotice.Grace

    func makeNSView(context: Context) -> Ring { Ring() }
    func updateNSView(_ ring: Ring, context: Context) { ring.grace = grace }

    final class Ring: NSView {
        var grace: SendNotice.Grace? {
            didSet { if grace != oldValue { run() } }
        }
        private let stroke = CAShapeLayer()

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            stroke.fillColor = nil
            stroke.strokeColor = .white
            stroke.lineWidth = GraceStroke.width
            stroke.lineCap = .round
            stroke.strokeEnd = 0
            layer?.addSublayer(stroke)
        }

        required init?(coder: NSCoder) { fatalError("not used") }

        override var isFlipped: Bool { true }

        override func layout() {
            super.layout()
            let radius = min(bounds.width, bounds.height) / 2
            let path = CGMutablePath()
            path.addArc(center: CGPoint(x: bounds.midX, y: bounds.midY), radius: radius,
                        startAngle: -.pi / 2, endAngle: 1.5 * .pi, clockwise: false)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            stroke.frame = bounds
            stroke.path = path
            CATransaction.commit()
        }

        override func viewDidChangeBackingProperties() {
            super.viewDidChangeBackingProperties()
            stroke.contentsScale = window?.backingScaleFactor ?? 2
        }

        /// A layer that leaves its window loses its animations.
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            run()
        }

        private func run() {
            stroke.removeAnimation(forKey: "grace")
            guard let grace, grace.length > 0 else { return }
            let empty = CABasicAnimation(keyPath: "strokeEnd")
            empty.fromValue = 1
            empty.toValue = 0
            // `systemUptime` and Core Animation read the same clock, so this may lie in the past.
            empty.beginTime = stroke.convertTime(grace.deadline - grace.length, from: nil)
            empty.duration = grace.length
            stroke.add(empty, forKey: "grace")
        }
    }
}
