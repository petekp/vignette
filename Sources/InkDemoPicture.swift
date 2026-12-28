import AppKit
import QuartzCore

/// The demo's page as a layer: the page's one-bit picture, a pixel to a cell, scaled up with
/// nearest-neighbour filtering. Each step of the picture is drawn on a queue of its own a step or two
/// ahead, so the main thread only swaps the layer's contents when the story reaches it.
@MainActor
final class InkDemoPicture {
    /// The page, clipped to the browser window's lower corners.
    let layer = CALayer()
    private let image = CALayer()
    private let queue = DispatchQueue(label: "ink-demo-picture", qos: .userInteractive)
    /// Steps drawn and waiting, by their number.
    private var ready: [Int: CGImage] = [:]
    private var drawing: Set<Int> = []
    private var shown: (step: Int, image: CGImage)?
    private var reduceMotion = false

    /// Steps in one loop of the story.
    static let steps = Int((InkDemoScript.length * InkDemoScript.pictureRate).rounded(.up))
    /// How many steps ahead the queue draws.
    private static let ahead = 2

    /// `scale` is screen points per desktop point.
    init(scale: CGFloat) {
        let page = InkDemoSky.page
        layer.frame = CGRect(x: page.minX * scale, y: page.minY * scale, width: page.width * scale, height: page.height * scale)
        layer.masksToBounds = true
        layer.cornerRadius = InkDemoDesktop.windowCorner * scale
        layer.cornerCurve = .continuous
        layer.maskedCorners = [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]
        layer.backgroundColor = Self.color(InkDemoSky.skyColor)
        image.magnificationFilter = .nearest
        image.minificationFilter = .nearest
        image.contentsGravity = .resize
        image.actions = ["contents": NSNull()]
        layer.addSublayer(image)
        let sky = InkDemoSky.shared
        // Device pixels at 2x to the screen's points, then into the clip's own coordinates.
        let cell = CGFloat(InkDemoSky.cell) / 2
        image.frame = CGRect(x: CGFloat(sky.origin.x) / 2 - layer.frame.minX, y: CGFloat(sky.origin.y) / 2 - layer.frame.minY,
                             width: CGFloat(sky.width) * cell, height: CGFloat(sky.height) * cell)
    }

    private static func color(_ gray: UInt8) -> CGColor { CGColor(gray: CGFloat(gray) / 255, alpha: 1) }

    /// The step the story shows at `time`, in loop time.
    static func step(at time: TimeInterval) -> Int {
        Int((InkDemoScript.pictureTime(time) * InkDemoScript.pictureRate).rounded()) % steps
    }

    /// Shows the step for `time`, drawing it here only when the queue has not, and starts the next ones.
    func show(at time: TimeInterval, reduceMotion: Bool) {
        if reduceMotion != self.reduceMotion {
            self.reduceMotion = reduceMotion
            ready = [:]
            shown = nil
        }
        let step = Self.step(at: time)
        if shown?.step != step {
            let picture = ready.removeValue(forKey: step) ?? Self.draw(step, reduceMotion: reduceMotion)
            if let picture {
                // A still with Reduce Motion is often the same picture as the step before: nothing to swap.
                if shown?.image !== picture { image.contents = picture }
                shown = (step, picture)
            }
            ready = ready.filter { Self.isAhead($0.key, of: step) }
        }
        for k in 1...Self.ahead { prepare((step + k) % Self.steps) }
    }

    /// The step on screen, where it lies in the page, and the page's size, for the card's picture of the window.
    var shownPage: (image: CGImage, frame: CGRect, page: CGSize)? { shown.map { ($0.image, image.frame, layer.bounds.size) } }

    /// The brightness of the step on screen, in the coordinates `layer` is placed in, for the pins drawn over it.
    var brightness: LivePacket.Luminance? {
        shown.flatMap { LivePacket.Luminance($0.image, frame: image.frame.offsetBy(dx: layer.frame.minX, dy: layer.frame.minY)) }
    }

    /// Lets go of every drawn step, as the demo stops.
    func clear() {
        ready = [:]
        shown = nil
        image.contents = nil
    }

    /// The picture for a still: every change made, before the finale.
    func showStill() {
        clear()
        let time = InkDemoScript.finaleStart - 1 / InkDemoScript.pictureRate
        image.contents = Self.draw(Self.step(at: time), reduceMotion: true)
    }

    private static func isAhead(_ other: Int, of step: Int) -> Bool {
        let d = (other - step + steps) % steps
        return d > 0 && d <= ahead
    }

    private func prepare(_ step: Int) {
        guard ready[step] == nil, !drawing.contains(step), shown?.step != step else { return }
        drawing.insert(step)
        let reduceMotion = reduceMotion
        let previous = shown?.image
        queue.async { [weak self] in
            let drawn = Self.draw(step, reduceMotion: reduceMotion)
            let picture = if let drawn, let previous, Self.same(drawn, previous) { previous } else { drawn }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.drawing.remove(step)
                guard reduceMotion == self.reduceMotion, let picture, Self.isAhead(step, of: self.shown?.step ?? step - 1) else { return }
                self.ready[step] = picture
            }
        }
    }

    nonisolated private static func draw(_ step: Int, reduceMotion: Bool) -> CGImage? {
        let sky = InkDemoSky.shared
        return sky.image(sky.cells(at: Double(step) / InkDemoScript.pictureRate, reduceMotion: reduceMotion))
    }

    nonisolated private static func same(_ a: CGImage, _ b: CGImage) -> Bool {
        guard let x = a.dataProvider?.data, let y = b.dataProvider?.data else { return false }
        return CFEqual(x, y)
    }
}
