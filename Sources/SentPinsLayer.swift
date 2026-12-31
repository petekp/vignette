import AppKit
import QuartzCore

/// Draws a sent comment's pins (`SentPinsLook`) in the pins' own gel, over the areas' outlines. The pin on the card and
/// those that melt into it are one gel. Each pin in the air has its own, which hides the pins behind it, numbers and all.
@MainActor
final class SentPinsLayer {
    let root = CALayer()
    /// The most pieces of gel that get a layer each, for pins spread over a whole screen, whose gel would be a
    /// picture of the screen instead.
    private static let mostPieces = 64
    private let outlines: PinGel, melted: PinGel
    private let counts = CALayer(), air = CALayer()
    /// The pin on the card with its light and its number, which go behind the card together.
    private let first = CALayer()
    /// Everything round the card but the card, while the first pin is behind it.
    private lazy var besideCard = SentPinsCardMask()
    private var flyers: [Int: Flyer] = [:]
    /// The thinking light in the pin on the card, over its gel and under its number.
    private(set) var light: LivePinLight?
    /// The thinking light at one moment, which the gel of the pin on the card draws itself (`hold`).
    private var held: CommentPinLook.Light?
    /// The gel of the pin on the card, as last placed.
    private var onCard: [PinGel.Shape] = []
    /// The same in the light the thinking light leaves it. Melted gel is lit as its first shape is.
    private var litOnCard: [PinGel.Shape] {
        var lit = onCard
        if let beneath = held.map(LivePinLight.beneath) ?? light?.beneath, !lit.isEmpty { lit[0].light = beneath }
        return lit
    }
    /// The numbers the pin on the card has shown.
    private var numbers: [Int: CAShapeLayer] = [:]
    private var scale: CGFloat
    private var markStyle: MarkStyle?
    private weak var host: NSView?

    /// One pin in the air.
    private struct Flyer {
        let root = CALayer()
        let gel: PinGel
        let number: CAShapeLayer
    }

    init(scale: CGFloat, host: NSView?) {
        self.scale = scale
        self.host = host
        outlines = PinGel(scale: scale, name: "sent areas", mostLayers: Self.mostPieces)
        melted = PinGel(scale: scale, name: "sent pins")
        for layer in [root, first, counts, air] { layer.anchorPoint = .zero }
        // A press on a pin is for what is under it, the card or, where a lone card's pin hangs over it, another app. macOS
        // gives a window every press on what it draws, and the window cannot ignore the mouse there alone
        // (`TransitionLayer`). This property is not in the public headers. A layer keeps a value for any key, so on a
        // macOS without the property nothing changes, and a press on the part outside the card goes to Vignette.
        root.setValue(false, forKey: "allowsHitTesting")
        for gel in [outlines, melted] { gel.host = host }
        for layer in [melted, counts] { first.addSublayer(layer) }
        for layer in [outlines, first, air] { root.addSublayer(layer) }
    }

    /// The thinking light, made when it is first asked for.
    func lit() -> LivePinLight {
        if let light { return light }
        let made = LivePinLight(scale: scale, host: host)
        made.root.isHidden = held != nil
        made.beneathChanged = { [weak self] in
            guard let self, melted.place(litOnCard, within: nil, moving: false) else { return }
            PinGel.draw([melted])
        }
        first.insertSublayer(made.root, above: melted)
        _ = made.place(on: onCard, moving: false)
        light = made
        return made
    }

    /// Lights the pin on the card as `held` in the `place` that follows, for pins that move at each step. It costs no layer and no
    /// picture of its own, as `lit` does. The light `lit` made runs on out of sight until this is nil.
    func hold(_ held: CommentPinLook.Light?) {
        self.held = held
        light?.root.isHidden = held != nil
    }

    /// Makes room for the pins that will melt into the pin on the card.
    func makeRoom() { melted.makeRoom() }

    func setScale(_ scale: CGFloat) {
        self.scale = scale
        light?.setScale(scale)
        for gel in [outlines, melted] + flyers.values.map(\.gel) { gel.setScale(scale) }
        for letters in Array(numbers.values) + flyers.values.map(\.number) { letters.contentsScale = scale }
    }

    /// Places `look`, whose pins have the numbers `own`, and answers the gels left to draw, for `PinGel.draw` in the same
    /// transaction. `moving` is `PinGel.show`'s.
    func place(_ look: SentPinsLook, own: [Int], markStyle: MarkStyle, moving: Bool) -> [PinGel] {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        if self.markStyle != markStyle {
            self.markStyle = markStyle
            for layer in Array(numbers.values) + flyers.values.map(\.root) { layer.removeFromSuperlayer() }
            (numbers, flyers) = ([:], [:])
        }
        for (number, layer) in numbers where number != look.count?.number { layer.isHidden = true }
        if let count = look.count {
            let layer = numbers[count.number] ?? {
                let made = letters(count.number, markStyle: markStyle)
                counts.addSublayer(made)
                numbers[count.number] = made
                return made
            }()
            layer.isHidden = false
            layer.position = count.centre
            layer.opacity = Float(count.opacity)
            layer.setAffineTransform(CGAffineTransform(scaleX: count.size, y: count.size))
        }
        first.mask = look.hiddenBy.flatMap { $0.isNear(look.melted) ? besideCard.beside($0, scale: scale) : nil }
        outlines.opacity = Float(look.outlined)
        onCard = look.melted
        melted.tide = held.map(PinGel.Tide.init)
        var placed = [(outlines, look.outlines), (melted, litOnCard)]
        for (place, flyer) in flyers where look.flyers[place] == nil && !flyer.root.isHidden {
            flyer.root.isHidden = true
            placed.append((flyer.gel, []))
        }
        for (place, pin) in look.flyers where own.indices.contains(place) {
            let flyer = flyer(place, own[place], markStyle: markStyle)
            flyer.root.isHidden = false
            flyer.root.opacity = Float(pin.opacity)
            flyer.number.position = CGPoint(x: pin.body.rect.midX, y: pin.body.rect.midY)
            flyer.number.opacity = Float(pin.number)
            let size = pin.body.rect.width / markStyle.pin.side
            flyer.number.setAffineTransform(CGAffineTransform(scaleX: size, y: size))
            placed.append((flyer.gel, [pin.body]))
        }
        let lit = held == nil ? light?.place(on: onCard, moving: moving) ?? [] : []
        return placed.filter { $0.0.place($0.1, within: nil, moving: moving) }.map(\.0) + lit
    }

    /// Makes one of the pictures the next drawings need. False when they have them all.
    func makeSpare() -> Bool { ([melted, outlines] + flyers.values.map(\.gel)).contains { $0.makeSpare() } || light?.makeSpare() == true }

    /// The layers of the pin at `place`. The way back can give it another number.
    private func flyer(_ place: Int, _ number: Int, markStyle: MarkStyle) -> Flyer {
        if let flyer = flyers[place], flyer.number.name == "\(number)" { return flyer }
        flyers[place]?.root.removeFromSuperlayer()
        let gel = PinGel(scale: scale, name: "flying pin")
        gel.host = host
        let flyer = Flyer(gel: gel, number: letters(number, markStyle: markStyle))
        flyer.root.anchorPoint = .zero
        flyer.root.zPosition = CGFloat(place)
        flyer.root.addSublayer(gel)
        flyer.root.addSublayer(flyer.number)
        air.addSublayer(flyer.root)
        flyers[place] = flyer
        return flyer
    }

    private func letters(_ number: Int, markStyle: MarkStyle) -> CAShapeLayer {
        let style = markStyle.pin, layer = CAShapeLayer()
        layer.name = "\(number)"
        layer.anchorPoint = .zero
        layer.contentsScale = scale
        layer.path = PinTeardrop.letters("\(number)", centredIn: .zero, size: style.side * style.numberSize, widest: style.side * style.numberWidth, agent: false,
                                         weight: style.numberWeight)
        layer.fillColor = markStyle.wordColor.cgColor
        layer.shadowColor = CGColor(gray: 0, alpha: 1)
        layer.shadowOffset = .zero
        layer.shadowRadius = style.gelFaceShadowRadius
        layer.shadowOpacity = Float(min(max(style.gelFaceShadow, 0), 1))
        return layer
    }
}
