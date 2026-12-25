import AppKit
import QuartzCore

/// One veil: a dark over everything but its opening, in the coordinates of the layer `root` is put in. Four
/// plates lie round the opening's edge picture. All five frames follow from the opening's, so Core Animation
/// moves them together without the main thread, and no part of it is drawn again.
@MainActor
final class LiveVeilDrawing {
    let root = CALayer()
    private(set) var opening: LiveVeilOpening
    private let edge = CALayer()
    private let plates = (0..<4).map { _ in CALayer() }
    /// How far the plates reach past the edge picture: past the screen's far side while the opening is on it.
    private let reach: CGFloat
    private var fade = Fade(from: 0, to: 0, start: 0, duration: 0)
    private var easings = 0

    /// `room` is the size of what it covers.
    init(_ opening: LiveVeilOpening, over room: CGSize) {
        self.opening = opening
        reach = max(room.width, room.height) * 2
        let picture = LiveVeilEdge.of(opening.shape)
        root.anchorPoint = .zero
        root.opacity = 0
        // The parts never overlap, so each takes the opacity itself. As a group they would be drawn into a
        // picture the size of the screen first, on every frame.
        root.allowsGroupOpacity = false
        edge.contents = picture.image
        edge.contentsCenter = picture.center
        for plate in plates { plate.backgroundColor = LiveVeilEdge.color }
        for layer in plates + [edge] {
            // Smoothed edges would leave a light line where two parts meet between pixels.
            layer.edgeAntialiasingMask = []
            root.addSublayer(layer)
        }
        place()
    }

    /// Puts the opening at `next` now, as a drag does with every step.
    func move(to next: LiveVeilOpening) {
        guard next != opening else { return }
        opening = next
        place()
    }

    /// Brings the opening to `next` on a spring. One under way goes on, and this adds to it.
    func ease(to next: LiveVeilOpening, duration: CFTimeInterval) {
        guard next != opening else { return }
        let before = frames
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        move(to: next)
        if duration > 0 { settle(from: before, duration: duration) }
        CATransaction.commit()
    }

    /// Starts the opening `extra` points wider on every side and closes it in on a spring.
    func closeIn(from extra: CGFloat, duration: CFTimeInterval) {
        guard extra > 0, duration > 0 else { return }
        settle(from: Self.frames(round: edgeFrame.insetBy(dx: -extra, dy: -extra), reach: reach), duration: duration)
    }

    /// Fades to `strength` from what shows now.
    func fade(to strength: CGFloat, duration: CFTimeInterval, then done: (() -> Void)? = nil) {
        let now = CACurrentMediaTime()
        fade = Fade(from: fade.value(at: now), to: strength, start: now, duration: duration)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock(done)
        root.opacity = Float(strength)
        root.removeAnimation(forKey: "fade")
        if duration > 0, fade.from != fade.to {
            let animation = CAKeyframeAnimation(keyPath: "opacity")
            animation.values = fade.steps
            animation.duration = duration
            root.add(animation, forKey: "fade")
        }
        CATransaction.commit()
    }

    /// The strength it is at or fading to.
    var strength: CGFloat { fade.to }

    /// A fade along a smoothstep, as the mock's.
    struct Fade: Equatable {
        var from: CGFloat
        var to: CGFloat
        var start: CFTimeInterval
        var duration: CFTimeInterval

        func value(at time: CFTimeInterval) -> CGFloat {
            guard duration > 0 else { return to }
            return from + (to - from) * LiveVeilOpening.smoothstep(CGFloat((time - start) / duration))
        }

        var steps: [CGFloat] { (0...16).map { value(at: start + duration * Double($0) / 16) } }
    }

    // MARK: Frames

    private var edgeFrame: CGRect { opening.frame.insetBy(dx: -LiveVeilEdge.reach, dy: -LiveVeilEdge.reach) }
    private var frames: [CGRect] { Self.frames(round: edgeFrame, reach: reach) }

    /// The plates over, under, left and right of the edge picture, then the picture.
    nonisolated static func frames(round edge: CGRect, reach: CGFloat) -> [CGRect] {
        [
            CGRect(x: edge.minX - reach, y: edge.minY - reach, width: edge.width + reach * 2, height: reach),
            CGRect(x: edge.minX - reach, y: edge.maxY, width: edge.width + reach * 2, height: reach),
            CGRect(x: edge.minX - reach, y: edge.minY, width: reach, height: edge.height),
            CGRect(x: edge.maxX, y: edge.minY, width: reach, height: edge.height),
            edge,
        ]
    }

    private func place() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (layer, frame) in zip(plates + [edge], frames) { layer.frame = frame }
        CATransaction.commit()
    }

    /// Springs each part from where `before` has it to where it is. The springs add to the layers' own places,
    /// so a step of the drag under one moves the opening at once and leaves the spring running.
    private func settle(from before: [CGRect], duration: CFTimeInterval) {
        easings += 1
        for ((layer, old), new) in zip(zip(plates + [edge], before), frames) {
            let position = CGPoint(x: old.midX - new.midX, y: old.midY - new.midY)
            // As a rect, a smaller size to start from would be made positive, and the part drawn too large.
            let size = CGSize(width: old.width - new.width, height: old.height - new.height)
            layer.add(Self.spring("position", from: position, to: CGPoint.zero, duration: duration), forKey: "position \(easings)")
            layer.add(Self.spring("bounds.size", from: size, to: CGSize.zero, duration: duration), forKey: "size \(easings)")
        }
    }

    private static func spring(_ key: String, from: Any, to: Any, duration: CFTimeInterval) -> CASpringAnimation {
        let omega = Tween.omega(settling: duration)
        let spring = CASpringAnimation(keyPath: key)
        spring.isAdditive = true
        spring.mass = 1
        spring.stiffness = omega * omega
        spring.damping = omega * 2
        spring.fromValue = from
        spring.toValue = to
        spring.duration = spring.settlingDuration
        return spring
    }
}
