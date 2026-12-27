import AppKit
import QuartzCore

/// One veil: a dark over everything but its opening, in the coordinates of the layer `root` is put in. It is made of
/// the plates and the tiles `LiveVeilPicture` cuts, which never overlap.
@MainActor
final class LiveVeilDrawing {
    /// The veil's colour: red, green and blue, 0 to 255.
    nonisolated static let shade = [4, 6, 14]

    let root = CALayer()
    private(set) var opening: LiveVeilOpening
    private let room: CGRect
    private var plates: [CALayer] = []
    private var tiles: [CALayer] = []
    private var texels: LiveVeilPicture.Texels?
    private var fade = Fade(from: 0, to: 0, start: 0, duration: 0)

    /// `room` is what it covers.
    init(_ opening: LiveVeilOpening, over room: CGRect) {
        self.opening = opening
        self.room = room
        root.anchorPoint = .zero
        root.opacity = 0
        // The parts never overlap, so each takes the opacity itself. As a group they would be drawn into a
        // picture the size of the screen first, on every frame.
        root.allowsGroupOpacity = false
        place()
    }

    /// Puts the opening at `next` now, as a drag does with every step.
    func move(to next: LiveVeilOpening) {
        guard next != opening else { return }
        opening = next
        place()
    }

    /// Fades to `strength` from what shows now. A fade begun before this one ends does not run its `done`.
    func fade(to strength: CGFloat, duration: CFTimeInterval, then done: (() -> Void)? = nil) {
        let now = CACurrentMediaTime()
        let next = Fade(from: fade.value(at: now), to: strength, start: now, duration: duration)
        fade = next
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { [weak self] in
            MainActor.assumeIsolated { if self?.fade == next { done?() } }
        }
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

    // MARK: Parts

    private func place() {
        let picture = LiveVeilPicture(opening, over: room, last: texels)
        let isNew = picture.texels.image !== texels?.image
        texels = picture.texels
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fit(&plates, to: picture.plates.count)
        fit(&tiles, to: picture.tiles.count)
        for (layer, frame) in zip(plates, picture.plates) {
            layer.frame = frame
            layer.backgroundColor = Self.color
        }
        for (layer, tile) in zip(tiles, picture.tiles) {
            layer.frame = tile.frame
            layer.contentsRect = tile.part
            if isNew || layer.contents == nil { layer.contents = picture.texels.image }
        }
        CATransaction.commit()
    }

    private static let color = CGColor(srgbRed: CGFloat(shade[0]) / 255, green: CGFloat(shade[1]) / 255, blue: CGFloat(shade[2]) / 255, alpha: 1)

    private func fit(_ layers: inout [CALayer], to count: Int) {
        while layers.count > count { layers.removeLast().removeFromSuperlayer() }
        while layers.count < count {
            let layer = CALayer()
            // Smoothed edges would leave a light line where two parts meet between pixels.
            layer.edgeAntialiasingMask = []
            root.addSublayer(layer)
            layers.append(layer)
        }
    }
}
