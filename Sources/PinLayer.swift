import AppKit
import QuartzCore

/// How a pin looks on a card and in flight: a solid teardrop in its colour,
/// lighter at the top and darker at the bottom, inside a white hairline that casts a soft shadow.
/// The hairline lies outside the body, as the marks' white edge does, so the body covers what a
/// rendering's does. Copy, Send and Stitch keep the look `Pin.draw` gives them, inside the marks'
/// white edge, which holds up on any picture at any size.
struct PinShading {
    let top: CGColor, bottom: CGColor
    let rim: CGFloat, rimColor: CGColor
    let shadowRadius: CGFloat, shadowOffset: CGFloat, shadowOpacity: Float

    init(_ maker: PinMaker, resolved: Bool = false, pointScale: CGFloat, markStyle: MarkStyle) {
        let base = Self.color(of: maker, resolved: resolved, markStyle: markStyle), style = markStyle.pin
        top = Self.mix(base, toward: 1, style.gradient)
        bottom = Self.mix(base, toward: 0, style.bottomShade)
        rim = style.rimWidth * pointScale
        rimColor = markStyle.edgeColor.cgColor
        shadowRadius = style.shadowRadius * pointScale
        shadowOffset = style.shadowOffset * pointScale
        shadowOpacity = Float(min(1, max(0, style.shadowOpacity * markStyle.shadowOpacity)))
    }

    /// The colour of a pin `maker` made: live ink's blue for the person, or the agent's brand, and grey once resolved.
    static func color(of maker: PinMaker, resolved: Bool = false, markStyle: MarkStyle) -> SRGB {
        if resolved { return markStyle.pin.resolvedColor }
        guard case .agent(let name) = maker else { return markStyle.pin.personColor }
        return Agent.brandColors[name] ?? markStyle.agentColor
    }

    /// The colour a pin's gel turns toward over light content when it is not `GelLook.deepShare` of `color(of:)`:
    /// live ink's deep blue on an open pin the person made.
    static func deepColor(of maker: PinMaker, resolved: Bool = false, markStyle: MarkStyle) -> SRGB? {
        resolved || maker.isAgent ? nil : markStyle.pin.personDeepColor
    }

    /// The colour a selected pin's ring wears where white does not stand out: live ink's blue (`ui.inkGelLight`) round an
    /// open pin the person made, and `ui.pinGelRingDeepColor` round any other.
    static func ringDeepColor(of maker: PinMaker, resolved: Bool = false, markStyle: MarkStyle) -> SRGB {
        resolved || maker.isAgent ? markStyle.pin.gelRingDeepColor : markStyle.pin.personColor
    }

    /// `color` taken `share` of the way to the grey `level`: 1 is white and 0 black.
    private static func mix(_ color: SRGB, toward level: CGFloat, _ share: CGFloat) -> CGColor {
        let share = min(max(share, 0), 1)
        func blend(_ value: CGFloat) -> CGFloat { value + (level - value) * share }
        return CGColor(srgbRed: blend(color.red), green: blend(color.green), blue: blend(color.blue), alpha: 1)
    }
}

extension PinTeardrop {
    /// Draws the teardrop of a pin `maker` made as it looks on a card, wearing `face`, but with no
    /// shadow, as a menu's row shows it, in a context whose y runs down.
    func drawFlat(in ctx: CGContext, maker: PinMaker, resolved: Bool = false, face: PinFace, pointScale: CGFloat, markStyle: MarkStyle) {
        let shading = PinShading(maker, resolved: resolved, pointScale: pointScale, markStyle: markStyle)
        let box = body.boundingBoxOfPath
        ctx.setLineJoin(.round)
        ctx.setLineWidth(2 * shading.rim)
        ctx.setStrokeColor(shading.rimColor)
        ctx.setFillColor(shading.rimColor)
        ctx.addPath(body)
        ctx.drawPath(using: .fillStroke)
        ctx.saveGState()
        ctx.addPath(body)
        ctx.clip()
        if let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [shading.top, shading.bottom] as CFArray, locations: [0, 1]) {
            ctx.drawLinearGradient(gradient, start: CGPoint(x: box.midX, y: box.minY), end: CGPoint(x: box.midX, y: box.maxY), options: [])
        }
        ctx.restoreGState()
        let words = markStyle.wordColor.cgColor
        if case .logo(let name) = face, let image = AgentLogos.shared.image(for: name) {
            let logo = logoFrame(style: markStyle.pin)
            ctx.saveGState()
            // An image is drawn with its top at its rect's greatest y; here y runs down.
            ctx.translateBy(x: logo.minX, y: logo.maxY)
            ctx.scaleBy(x: 1, y: -1)
            let box = CGRect(origin: .zero, size: logo.size)
            ctx.beginTransparencyLayer(in: box, auxiliaryInfo: nil)
            ctx.draw(image, in: box)
            ctx.setBlendMode(.sourceIn)
            ctx.setFillColor(words)
            ctx.fill(box)
            ctx.endTransparencyLayer()
            ctx.restoreGState()
            return
        }
        ctx.setFillColor(words)
        ctx.addPath(lettering(face, style: markStyle.pin))
        ctx.fillPath()
    }

    func logoFrame(style: PinStyle) -> CGRect {
        let side = square.height * style.logoSize
        return CGRect(x: square.midX - side / 2, y: square.midY - side / 2, width: side, height: side)
    }

    /// The circle of an answering agent's dot, `PinStyle.answerSize` of the teardrop's side across,
    /// centred on the body's rim across from the tip.
    func answerDot(style: PinStyle) -> CGRect {
        let centre = CGPoint(x: square.midX, y: square.midY), away = CGVector(dx: centre.x - tip.x, dy: centre.y - tip.y)
        let length = max(hypot(away.dx, away.dy), 1), radius = square.height / 2, side = square.height * style.answerSize
        let at = CGPoint(x: centre.x + away.dx / length * radius, y: centre.y + away.dy / length * radius)
        return CGRect(x: at.x - side / 2, y: at.y - side / 2, width: side, height: side)
    }
}

/// A pin's layers, in its look on a card (`PinShading`): the hairline, which casts the shadow, the
/// teardrop's fill over it, and what it wears (`PinFace`), then the dot of an agent that answered it.
/// Without its body it draws only what the pin wears and the dot, casting `PinStyle.gelFaceShadow`, for
/// the editor, whose gel draws the body (`PinGel`).
@MainActor
final class PinLayer {
    let root = CALayer()
    private let rim = CAShapeLayer()
    private let fill = CAGradientLayer()
    private let fillShape = CAShapeLayer()
    /// What it wears, a number or an agent's logo.
    let number = CAShapeLayer(), logo = CALayer()
    private let logoShape = CALayer()
    private let dot = CAShapeLayer(), dotLogo = CALayer(), dotLogoShape = CALayer()
    private var shown: (pin: Pin, pixels: PixelSize, pointScale: CGFloat, markStyle: MarkStyle, pieceNumbers: [CGRect])?
    /// What its layers show, from the corner of the teardrop's square, which `root`'s bounds put in its place, so a pin that
    /// only moves sets nothing anew.
    private struct Look: Equatable {
        let teardrop: PinTeardrop
        let maker: PinMaker, resolved: Bool, face: PinFace, answeringAgent: PinMaker?
        let pointScale: CGFloat, markStyle: MarkStyle
    }

    private var look: Look?
    /// What covers part of it (`PinLayer+Covered.swift`).
    var covering: Covering?
    /// Hides the number or the logo while little of it shows.
    var fade: (share: Tween, isHidden: Bool)?
    /// The square and the answering agent's dot, from the square's corner.
    private(set) var worn = CGRect.zero
    private(set) var scale: CGFloat
    /// The teardrop's tip, in px, which `growth` scales the pin about, and the square it fits in.
    private(set) var tip = CGPoint.zero, square = CGRect.zero
    /// How many times its drawn size the pin is shown, about its tip: a flight's, on its way between
    /// a card and the editor (`MarkLayers.PinGrowth`).
    var growth: CGFloat = 1 {
        didSet { if growth != oldValue { placeGrowth() } }
    }
    /// How far from its place it is shown, in px, as a flight joins it with others.
    var shift = CGVector.zero {
        didSet { if shift != oldValue { placeGrowth() } }
    }

    private let drawsBody: Bool

    init(scale: CGFloat, body: Bool = true) {
        drawsBody = body
        self.scale = scale
        for layer in [root, rim, fill, fillShape, number, logo, logoShape, dot, dotLogo, dotLogoShape] { layer.anchorPoint = .zero }
        fill.mask = fillShape
        logo.mask = logoShape
        dotLogo.mask = dotLogoShape
        for shape in [logoShape, dotLogoShape] { shape.contentsGravity = .resizeAspect }
        dot.shadowColor = CGColor(gray: 0, alpha: 1)
        // The layers' y runs down, as the drawing's does, so the gradient's 0 is its top.
        fill.startPoint = CGPoint(x: 0.5, y: 0)
        fill.endPoint = CGPoint(x: 0.5, y: 1)
        rim.shadowColor = CGColor(gray: 0, alpha: 1)
        rim.lineJoin = .round
        for layer in [rim, fill, number, logo, dot, dotLogo] { root.addSublayer(layer) }
        rim.isHidden = !body
        fill.isHidden = !body
        if !body {
            root.shadowColor = CGColor(gray: 0, alpha: 1)
            root.shadowOffset = .zero
        }
        setScale(scale)
    }

    func setScale(_ scale: CGFloat) {
        self.scale = scale
        root.mask?.contentsScale = scale
        for layer in [rim, fill, fillShape, number, logo, logoShape, dot, dotLogo, dotLogoShape] { layer.contentsScale = scale }
    }

    func show(_ pin: Pin, on drawing: Drawing, markStyle: MarkStyle) {
        let (pixels, pointScale, pieceNumbers) = (drawing.pixels, drawing.pointScale, drawing.pieceNumbers)
        if let shown, shown.pin == pin, shown.pixels == pixels, shown.pointScale == pointScale, shown.markStyle == markStyle,
           shown.pieceNumbers == pieceNumbers { return }
        show(PinTeardrop(pin, in: pixels, pointScale: pointScale, markStyle: markStyle, pieceNumbers: pieceNumbers),
             maker: pin.maker, resolved: pin.isResolved, face: PinFace(pin.maker), answeringAgent: pin.answeringAgent, pointScale: pointScale,
             markStyle: markStyle)
        shown = (pin, pixels, pointScale, markStyle, pieceNumbers)
    }

    func show(_ teardrop: PinTeardrop, maker: PinMaker, resolved: Bool = false, face: PinFace = .number, answeringAgent: PinMaker? = nil,
              pointScale: CGFloat, markStyle: MarkStyle) {
        shown = nil
        let look = Look(teardrop: teardrop.atOrigin, maker: maker, resolved: resolved, face: face, answeringAgent: answeringAgent, pointScale: pointScale,
                        markStyle: markStyle)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        root.bounds.origin = CGPoint(x: -teardrop.square.minX, y: -teardrop.square.minY)
        if look != self.look { wear(look) }
        self.look = look
        CATransaction.commit()
        square = teardrop.square
        if teardrop.tip != tip {
            tip = teardrop.tip
            if growth != 1 { placeGrowth() }
        }
    }

    private func wear(_ look: Look) {
        let teardrop = look.teardrop, markStyle = look.markStyle
        let shading = PinShading(look.maker, resolved: look.resolved, pointScale: look.pointScale, markStyle: markStyle)
        if drawsBody {
            showBody(of: teardrop, shading)
        } else {
            root.shadowOpacity = Float(min(max(markStyle.pin.gelFaceShadow, 0), 1))
            root.shadowRadius = markStyle.pin.gelFaceShadowRadius
        }
        let words = markStyle.wordColor.cgColor, logoImage = look.face.logo.flatMap(AgentLogos.shared.image(for:))
        number.path = logoImage == nil ? PinPaths.path(.lettering(look.face), of: teardrop) { teardrop.lettering(look.face, style: markStyle.pin) } : nil
        number.fillColor = words
        Self.wear(logoImage, on: logo, shape: logoShape, in: teardrop.logoFrame(style: markStyle.pin), color: words)
        let answer = look.answeringAgent.map { (agent: $0, circle: teardrop.answerDot(style: markStyle.pin)) }
        dot.isHidden = answer == nil
        worn = answer.map { teardrop.square.union($0.circle.insetBy(dx: -shading.rim, dy: -shading.rim)) } ?? teardrop.square
        if let answer {
            let agentShading = PinShading(answer.agent, pointScale: look.pointScale, markStyle: markStyle)
            let avatar = Agent.oneColourAvatar(answer.agent, style: markStyle.pin)
            dot.path = CGPath(ellipseIn: answer.circle, transform: nil)
            dot.fillColor = avatar?.fill.cgColor ?? agentShading.top
            dot.strokeColor = shading.rimColor
            dot.lineWidth = 2 * shading.rim
            dot.shadowOpacity = shading.shadowOpacity
            dot.shadowRadius = shading.shadowRadius
            dot.shadowOffset = CGSize(width: 0, height: shading.shadowOffset)
            let side = answer.circle.width * (avatar?.logoSize ?? markStyle.pin.logoSize)
            Self.wear(PinFace(answer.agent).logo.flatMap(AgentLogos.shared.image(for:)), on: dotLogo, shape: dotLogoShape,
                      in: CGRect(x: answer.circle.midX - side / 2, y: answer.circle.midY - side / 2, width: side, height: side),
                      color: avatar?.ink.cgColor ?? words)
        } else {
            dotLogo.isHidden = true
        }
    }

    private func showBody(of teardrop: PinTeardrop, _ shading: PinShading) {
        let body = PinPaths.path(.body, of: teardrop) { teardrop.body }
        let box = body.boundingBoxOfPath
        var toBox = CGAffineTransform(translationX: -box.minX, y: -box.minY)
        rim.path = body
        rim.lineWidth = 2 * shading.rim
        rim.strokeColor = shading.rimColor
        rim.fillColor = shading.rimColor
        rim.shadowPath = PinPaths.path(.rimmed(shading.rim), of: teardrop) {
            body.copy(strokingWithWidth: 2 * shading.rim, lineCap: .round, lineJoin: .round, miterLimit: 10).union(body)
        }
        rim.shadowOpacity = shading.shadowOpacity
        rim.shadowRadius = shading.shadowRadius
        rim.shadowOffset = CGSize(width: 0, height: shading.shadowOffset)
        fill.frame = box
        fill.colors = [shading.top, shading.bottom]
        fillShape.path = body.copy(using: &toBox)
    }

    private func placeGrowth() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        root.setAffineTransform(grown)
        CATransaction.commit()
    }

    private var grown: CGAffineTransform {
        CGAffineTransform(translationX: tip.x + shift.dx, y: tip.y + shift.dy).scaledBy(x: growth, y: growth).translatedBy(x: -tip.x, y: -tip.y)
    }

    /// What takes a place in its layers, from the square's corner, to one in the layer `root` is in.
    var placed: CGAffineTransform { CGAffineTransform(translationX: -root.bounds.minX, y: -root.bounds.minY).concatenating(grown) }

    private static func wear(_ image: CGImage?, on layer: CALayer, shape: CALayer, in frame: CGRect, color: CGColor) {
        layer.isHidden = image == nil
        layer.frame = frame
        layer.backgroundColor = color
        shape.frame = CGRect(origin: .zero, size: frame.size)
        shape.contents = image
    }
}

extension PinFace {
    var logo: String? {
        if case .logo(let name) = self { return name }
        return nil
    }
}
