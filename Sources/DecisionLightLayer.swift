import AppKit

/// Draws `DecisionLight` over the editor's picture: a dimming over the whole picture with the lit
/// part cut out of it, and a thin edge around that part. It sits on the picture's own layer, in image
/// px, so it follows every zoom step with the picture and is never part of the drawing. Its springs
/// step on live ink's clock (`InkClock.onTick`), at the start of each refresh with the time that
/// refresh shows, like everything else that moves over the picture.
@MainActor
final class DecisionLightLayer {
    let layer = CALayer()
    private let dim = CAShapeLayer()
    private let edge = CAShapeLayer()
    private(set) var light = DecisionLight(moveSeconds: 0, fadeSeconds: 0)
    private var pixels = CGSize.zero
    /// Screen pt per image px, read at each frame, so the edge and the corners keep their size in pt.
    private let zoom: () -> CGFloat
    private var ticking = false
    /// Where the pointer was when a key lit the picture: moving it away clears that light.
    private var keyedAt: NSPoint?
    private var pointerWatch: Any?

    static let edgeWidth: CGFloat = 2
    static let cornerRadius: CGFloat = 6
    /// How far the pointer moves, in pt, before a key's light gives way to it.
    static let pointerSlop: CGFloat = 3

    init(zoom: @escaping () -> CGFloat) {
        self.zoom = zoom
        layer.anchorPoint = .zero
        layer.zPosition = 1000
        layer.isHidden = true
        dim.fillRule = .evenOdd
        edge.fillColor = nil
        layer.addSublayer(dim)
        layer.addSublayer(edge)
        for sublayer in [layer, dim, edge] { sublayer.actions = ["bounds": NSNull(), "position": NSNull(), "path": NSNull(), "opacity": NSNull(), "hidden": NSNull(), "strokeColor": NSNull(), "lineWidth": NSNull()] }
    }

    /// Puts the layer on `picture`, the editor's picture layer, for an image of `pixels`.
    func attach(to picture: CALayer, pixels: PixelSize) {
        if layer.superlayer !== picture { picture.addSublayer(layer) }
        let size = CGSize(width: pixels.width, height: pixels.height)
        guard size != self.pixels else { return }
        self.pixels = size
        layer.frame = CGRect(origin: .zero, size: size)
    }

    /// Takes the light off at once, for a card that closed or a picture that changed.
    func reset() {
        stopWatchingPointer()
        light.reset()
        stopTicking()
        draw()
    }

    /// An option pointed at, or moved to by a key: `area` is its part of the picture, nil for none.
    func show(_ area: CGRect?, destructive: Bool, by source: DecisionLight.Source) {
        readTweaks()
        light.show(area, destructive: destructive, by: source, at: CACurrentMediaTime())
        if source == .key { watchPointer() } else { stopWatchingPointer() }
        startTicking()
    }

    /// The pointer left the rail's options.
    func leave() {
        light.leave(at: CACurrentMediaTime())
        startTicking()
    }

    /// The person moved on: to the picture, a key that is not the rail's, or the field.
    func clear() {
        guard light.source != nil else { return }
        stopWatchingPointer()
        light.clear(at: CACurrentMediaTime())
        startTicking()
    }

    /// Clears a key's light, the only kind that lingers once the pointer is off the list.
    func clearKeyLight() {
        if light.source == .key { clear() }
    }

    private func readTweaks() {
        let settings = Settings.shared
        light.moveSeconds = settings.motionUI.decisionLightMove
        light.fadeSeconds = settings.data.ui.decisionLightFade * settings.fadeScale
        light.graceSeconds = settings.data.ui.decisionLightGrace
        dim.fillColor = NSColor.black.withAlphaComponent(settings.data.ui.decisionDim).cgColor
    }

    private func startTicking() {
        guard !ticking else { return }
        ticking = true
        InkClock.shared.onTick(self) { [weak self] time in self?.tick(time) }
        draw()
    }

    private func stopTicking() {
        guard ticking else { return }
        ticking = false
        InkClock.shared.onTick(self, nil)
    }

    private func tick(_ time: CFTimeInterval) {
        light.step(to: time)
        draw()
        if !light.isMoving(at: time) { stopTicking() }
    }

    /// Draws the light again as it stands, for a zoom step that changed the pt per image px.
    func draw() { render(light) }

    /// Draws `light` as it stands, for a picture of the size `attach` was given.
    func render(_ light: DecisionLight) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let strength = light.strength
        layer.isHidden = strength <= 0 || pixels == .zero
        guard !layer.isHidden else { return }
        let scale = max(zoom(), 0.0001)
        let bounds = CGRect(origin: .zero, size: pixels)
        let opening = CGRect(x: light.opening.minX * pixels.width, y: light.opening.minY * pixels.height,
                             width: light.opening.width * pixels.width, height: light.opening.height * pixels.height)
        let radius = min(Self.cornerRadius / scale, opening.width / 2, opening.height / 2)
        let cut = CGPath(roundedRect: opening, cornerWidth: radius, cornerHeight: radius, transform: nil)
        let path = CGMutablePath()
        path.addRect(bounds)
        path.addPath(cut)
        dim.path = path
        dim.opacity = Float(strength)
        edge.path = cut
        edge.lineWidth = Self.edgeWidth / scale
        edge.strokeColor = Self.edgeColor(danger: light.danger)
        edge.opacity = Float(strength)
    }

    /// The accent colour turning to red as `danger` goes from 0 to 1.
    private static func edgeColor(danger: CGFloat) -> CGColor {
        let accent = NSColor.controlAccentColor.usingColorSpace(.sRGB) ?? .systemBlue
        let red = NSColor.systemRed.usingColorSpace(.sRGB) ?? .red
        return (accent.blended(withFraction: danger, of: red) ?? accent).cgColor
    }

    private func watchPointer() {
        keyedAt = NSEvent.mouseLocation
        guard pointerWatch == nil else { return }
        pointerWatch = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .scrollWheel]) { [weak self] event in
            guard let self, let start = keyedAt else { return event }
            let at = NSEvent.mouseLocation
            if event.type != .mouseMoved || hypot(at.x - start.x, at.y - start.y) > Self.pointerSlop { clearKeyLight() }
            return event
        }
    }

    private func stopWatchingPointer() {
        keyedAt = nil
        if let pointerWatch { NSEvent.removeMonitor(pointerWatch) }
        pointerWatch = nil
    }

    isolated deinit {
        stopWatchingPointer()
        if ticking { InkClock.shared.onTick(self, nil) }
    }
}
