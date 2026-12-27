import AppKit
import QuartzCore
import SwiftUI

/// The card a sent comment leaves the small Mac's screen as, in its bottom right corner, at the pins' half size: the
/// browser window as it was sent, without the pin. It slides in as a new card does (`ThumbnailController.show`), the
/// pin's copy flies to its top left corner (`SentPinsFlight`), the thinking light laps the pin there while the drawing
/// changes, the pin folds back (`CommentFinish.foldBack`) as the work ends, and the card slides out. The pins are
/// drawn by `SentPinsLayer`, as a real card's are, and every part is a function of the demo's time.
@MainActor
final class InkDemoCard {
    /// The screen, with its rounded corners, which the card slides in and out of.
    let layer = CALayer()
    private let card = CALayer()
    private let window = CALayer()
    private let titleBar = CALayer()
    private let buttons = (0..<3).map { _ in CALayer() }
    private let page = CALayer()
    private let picture = CALayer()
    private let pins: SentPinsLayer
    private let light = LivePinLight()
    private let scale: CGFloat
    /// The comment whose card is up: its number in the story and its loop, and its pins' flight.
    private var shown: (index: Int, loop: Int, flight: SentPinsFlight)?
    /// The pins' gels made before the first comment needs them, until they are first drawn.
    private var prepared: [PinGel]?

    private static let size = InkDemoPlayer.pinScale

    init(scale: CGFloat, host: NSView?) {
        self.scale = scale
        pins = SentPinsLayer(scale: scale, host: host)
        for part in [layer, card, window, titleBar, page, picture, pins.root, light.root] + buttons {
            part.anchorPoint = .zero
            part.actions = ["position": NSNull(), "bounds": NSNull(), "opacity": NSNull(), "contents": NSNull(), "hidden": NSNull()]
        }
        layer.masksToBounds = true
        layer.cornerCurve = .continuous
        window.masksToBounds = true
        window.cornerCurve = .continuous
        picture.contentsGravity = .resize
        picture.magnificationFilter = .nearest
        page.masksToBounds = true
        page.addSublayer(picture)
        window.addSublayer(page)
        window.addSublayer(titleBar)
        buttons.forEach(titleBar.addSublayer)
        card.addSublayer(window)
        layer.addSublayer(card)
        layer.addSublayer(pins.root)
        // Inside the pins' layer, as on a real card, so the light fades with the pin.
        pins.root.addSublayer(light.root)
        card.isHidden = true
    }

    /// Fits the card's corner to a screen of `size`, rounded at `corner`.
    func place(size: CGSize, corner: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.frame = CGRect(origin: .zero, size: size)
        layer.cornerRadius = corner
        pins.root.frame = layer.bounds
        CATransaction.commit()
    }

    // MARK: The card

    /// The card at rest in the corner of a screen of `size`, with the window's shape: the person's card settings, halved.
    static func frame(on size: CGSize, ui: UITweaks) -> CGRect {
        let window = InkDemoDesktop.window.size
        let fit = min(ui.cardMaxWidth / window.width, ui.cardMaxHeight / window.height)
        let width = (max(window.width * fit, ui.cardMinSide) * Self.size).rounded()
        let height = (max(window.height * fit, ui.cardMinSide) * Self.size).rounded()
        let margin = ui.screenMargin * Self.size
        return CGRect(x: size.width - margin - width, y: size.height - margin - height, width: width, height: height)
    }

    /// How far right of its rest the card starts and ends, as a column's card slides from past the screen's edge.
    private static func offscreen(_ frame: CGRect, ui: UITweaks) -> CGFloat { frame.width + (ui.panelInset + ui.screenMargin) * Self.size }

    /// Where the pin's tip is on the card, as `SentPinsCornerView` puts it.
    static func tip(on frame: CGRect) -> CGPoint {
        CGPoint(x: frame.minX + SentPinsCornerView.tip.x * Self.size, y: frame.minY + SentPinsCornerView.tip.y * Self.size)
    }

    /// The flight of `pin`, in `tint`, from its place on a screen of `size` to the card's corner.
    static func flight(from pin: LivePin, tint: PinGel.Tint, style: MarkStyle, on size: CGSize, ui: UITweaks) -> SentPinsFlight {
        let rest = frame(on: size, ui: ui), square = pin.square(style.pin)
        let flying = SentPinsFlight.Pin(number: pin.number, square: square,
                                        tip: PinGel.Corner(right: pin.tip.x > square.midX, bottom: pin.tip.y > square.midY), area: pin.area, tint: tint)
        return SentPinsFlight([flying], landing: tip(on: rest), landingTint: tint, style: style.pin,
                              in: .init(bounds: CGRect(origin: .zero, size: size), card: rest))
    }

    /// Lays the card out at `frame` with the window's picture as it was sent, the page from `pageImage`.
    private func build(_ frame: CGRect, page pageImage: (image: CGImage, frame: CGRect, page: CGSize)?, ui: UITweaks, dark: Bool) {
        let border = CGColor(gray: 1, alpha: ui.cardBorderOpacity)
        card.frame = CGRect(origin: frame.origin, size: frame.size)
        card.shadowOpacity = Float(ui.cardShadowOpacity)
        card.shadowRadius = ui.cardShadowRadius * Self.size
        card.shadowOffset = CGSize(width: 0, height: ui.cardShadowY * Self.size)
        card.shadowColor = CGColor(gray: 0, alpha: 1)
        let corner = ui.cardCornerRadius * Self.size
        card.shadowPath = InkDemoCorners.shown == .new
            ? RoundedRectangle(cornerRadius: corner, style: .continuous).path(in: card.bounds).cgPath
            : CGPath(roundedRect: card.bounds, cornerWidth: corner, cornerHeight: corner, transform: nil)
        window.frame = card.bounds
        window.cornerRadius = ui.cardCornerRadius * Self.size
        // Halved, the border is thinner than a device pixel, which draws only while the card moves by part of one.
        window.borderWidth = max(ui.cardBorderWidth * Self.size, 1 / scale)
        window.borderColor = border
        // The window's picture fills the card, as a card's picture does.
        let desk = InkDemoDesktop.window
        let k = max(frame.width / desk.width, frame.height / desk.height)
        let shown = CGRect(x: (frame.width - desk.width * k) / 2, y: (frame.height - desk.height * k) / 2, width: desk.width * k, height: desk.height * k)
        titleBar.frame = CGRect(x: shown.minX, y: shown.minY, width: shown.width, height: InkDemoDesktop.titleBarHeight * k)
        titleBar.backgroundColor = CGColor(gray: dark ? 0.17 : 0.96, alpha: 1)
        let colours = [CGColor(srgbRed: 1, green: 0.37, blue: 0.34, alpha: 1), CGColor(srgbRed: 1, green: 0.74, blue: 0.18, alpha: 1),
                       CGColor(srgbRed: 0.16, green: 0.78, blue: 0.25, alpha: 1)]
        for (index, button) in buttons.enumerated() {
            let side = 14 * k
            button.frame = CGRect(x: (20 + CGFloat(index) * 23) * k, y: (titleBar.bounds.height - side) / 2, width: side, height: side)
            button.cornerRadius = side / 2
            button.backgroundColor = colours[index]
        }
        page.frame = CGRect(x: shown.minX, y: titleBar.frame.maxY, width: shown.width, height: shown.maxY - titleBar.frame.maxY)
        page.backgroundColor = CGColor(gray: CGFloat(InkDemoSky.skyColor) / 255, alpha: 1)
        if let pageImage {
            let p = page.bounds.width / pageImage.page.width
            picture.frame = CGRect(x: pageImage.frame.minX * p, y: pageImage.frame.minY * p, width: pageImage.frame.width * p, height: pageImage.frame.height * p)
            picture.contents = pageImage.image
        } else {
            picture.contents = nil
        }
    }

    // MARK: Each frame

    /// What the card shows `u` seconds into comment `index` of loop `loop`, sent from `pin` in `tint`, with `page` the
    /// page's picture as it is now. Answers the gels it placed, for `PinGel.draw` in the same transaction.
    func show(_ index: Int, loop: Int, at u: TimeInterval, times: InkDemoScript.Times, pin: LivePin?, tint: PinGel.Tint?,
              page pageImage: () -> (image: CGImage, frame: CGRect, page: CGSize)?, dark: Bool, reduceMotion: Bool) -> [PinGel] {
        let ui = Settings.shared.data.ui, style = InkDemoPlayer.markStyle()
        let rest = Self.frame(on: layer.bounds.size, ui: ui)
        guard u >= times.send, u < times.end else {
            clear()
            return []
        }
        // The card is laid out past the screen's edge as the comment is sent, and its pins' gels made in the next
        // frames, so the frame it slides in from does little.
        if shown?.index != index || shown?.loop != loop {
            guard let pin, let tint else { return [] }
            let flight = Self.flight(from: pin, tint: tint, style: style, on: layer.bounds.size, ui: ui)
            shown = (index, loop, flight)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            build(rest, page: pageImage(), ui: ui, dark: dark)
            card.position = CGPoint(x: rest.minX + Self.offscreen(rest, ui: ui), y: rest.minY)
            card.isHidden = false
            CATransaction.commit()
            return []
        }
        guard let flight = shown?.flight else { return [] }
        slide(at: u, times: times, rest: rest, ui: ui)
        return showPins(flight, at: u, times: times, style: style, reduceMotion: reduceMotion)
    }

    /// The card slides in on the column's spring once the request is stored, and out once the pin has folded back.
    private func slide(at u: TimeInterval, times: InkDemoScript.Times, rest: CGRect, ui: UITweaks) {
        let paced = Settings.shared.motionUI
        func sprung(_ time: TimeInterval, over duration: Double, bounce: Double) -> CGFloat {
            duration > 0 ? CGFloat(Spring(duration: duration, bounce: bounce).value(target: 1.0, time: time)) : 1
        }
        let away = Self.offscreen(rest, ui: ui)
        let shift = u < times.card ? away : u < times.cardLeaves ? away * (1 - sprung(u - times.card, over: paced.slideInDuration, bounce: Anim.flightBounce))
            : away * sprung(u - times.cardLeaves, over: paced.slideOutDuration, bounce: 0)
        card.position = CGPoint(x: rest.minX + shift, y: rest.minY)
    }

    /// The pin's copy on its way from the window, then the pin on the card with the thinking light round it, then its fold.
    private func showPins(_ flight: SentPinsFlight, at u: TimeInterval, times: InkDemoScript.Times, style: MarkStyle, reduceMotion: Bool) -> [PinGel] {
        let own = flight.pins.map(\.number), teardrop = flight.teardrop, length = flight.length
        // Before it leaves, the copy is drawn all but clear, so its gels are made while the pin on the window still shows.
        if u < times.takeOff {
            light.root.opacity = 0
            pins.root.opacity = 0.001
            _ = pins.makeSpare()
            return pins.place(flight.look(at: 0), own: own, markStyle: style, moving: true)
        }
        let flown = reduceMotion ? length : u - times.takeOff
        if flown < length {
            light.root.opacity = 0
            pins.root.opacity = 1
            return pins.place(flight.look(at: flown), own: own, markStyle: style, moving: true)
        }
        let landed = times.takeOff + (reduceMotion ? 0 : length)
        let still = reduceMotion
        var thinking = LivePinLight.thinking(at: u - landed, on: teardrop, style: style.pin, still: still)
        thinking.brightness *= CommentFinish.faded(u - landed, over: LiveMarksLayer.thinkingFade)
        guard u >= times.done else {
            pins.root.opacity = 1
            light.show(thinking, on: teardrop, size: 1, style: style.pin, scale: scale)
            _ = pins.makeSpare()
            return pins.place(flight.look(), own: own, markStyle: style, moving: false)
        }
        var start = LivePinLight.thinking(at: times.done - landed, on: teardrop, style: style.pin, still: still)
        start.brightness *= CommentFinish.faded(times.done - landed, over: LiveMarksLayer.thinkingFade)
        let look = CommentFinish.foldBack.look(at: u - times.done, from: .init(light: start, bloom: InkDemoScript.bloom), still: still)
        light.show(look.light, on: teardrop, size: look.size, style: style.pin, scale: scale)
        pins.root.opacity = Float(look.opacity)
        guard look.size > 0.01, look.opacity > 0 else {
            pins.root.opacity = 0
            return []
        }
        return pins.place(flight.look().grown(to: look.size, from: flight.landing), own: own, markStyle: style, moving: look.size < 1)
    }

    /// Makes the pins' gels, all but clear, while only the page moves before the first comment. Drawing them is
    /// `drawPrepared`, in a later frame, so neither frame takes both.
    func prepare() {
        guard prepared == nil else { return }
        let style = InkDemoPlayer.markStyle(), rest = Self.frame(on: layer.bounds.size, ui: Settings.shared.data.ui)
        let tint = PinGel.Tint.pin(.person, resolved: false, over: CGRect(x: rest.minX, y: rest.minY, width: style.pin.side, height: style.pin.side),
                                   backdrop: nil, markStyle: style)
        let flight = SentPinsFlight(landed: [1], at: Self.tip(on: rest), tint: tint, style: style.pin)
        pins.root.opacity = 0.001
        prepared = pins.place(flight.look(), own: [1], markStyle: style, moving: false)
    }

    /// The gels `prepare` made, once, for `PinGel.draw`.
    func drawPrepared() -> [PinGel] {
        defer { prepared = prepared.map { _ in [] } }
        return prepared ?? []
    }

    /// Takes the card away at once, as the demo stops or its comment ends.
    func clear() {
        guard shown != nil || !card.isHidden else { return }
        shown = nil
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        card.isHidden = true
        picture.contents = nil
        pins.root.opacity = 0
        light.root.opacity = 0
        CATransaction.commit()
    }
}
