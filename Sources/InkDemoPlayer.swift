import AppKit
import Combine
import Metal

/// Plays `InkDemoScript` on a small Mac: the page's picture twelve steps a second (`InkDemoPicture`),
/// and over it, each display refresh, the pointer, live ink's own pin and area at half size, the
/// demo's comment field (`InkDemoField`), and the card each comment leaves as (`InkDemoCard`). Nothing is sent. It runs only while it can be seen: no clock
/// and no drawing while hidden, covered, scrolled away or with motion off.
@MainActor
final class InkDemoPlayer: ObservableObject {
    @Published private(set) var playing = false

    let stage = InkDemoStage()
    let keysView = InkDemoKeysView()
    /// Screen points per desktop point.
    let scale: CGFloat
    private let picture: InkDemoPicture
    private let field = InkDemoField()
    private let keys = InkDemoKeys()
    private let veil = InkDemoVeil()
    private let card: InkDemoCard
    private let pointer = CALayer()
    private let commentCursor = EditorView.cursor(.comment(Settings.shared.data.ui.pinStyle.personColor))
    private var pointerCursor: NSCursor?
    private var began: CFTimeInterval = 0
    /// The comment on screen: its number in the story, its mark, and its press while the area is drawn.
    private var comment: (index: Int, loop: Int, id: Mark.ID, mark: Mark?, press: LivePinPress?, finished: Bool)?
    private var loops = 0
    /// The view is on screen, between its appearing and its going.
    private var shown = false
    /// What placing the first comment's pin would otherwise build for the first time in that one frame,
    /// done one a frame before it, after the field's own parts (`InkDemoField.prepareNext`). The pin's
    /// letters and gel pictures, and the gel's pipelines (`InkGel.buildAhead`), are made off the main thread.
    private enum Preparation { case pageBrightness, pinParts, sentPins, sentPinsLaid, sentPinsPictures, sentPinsDrawn }
    private var preparations: [Preparation] = [.pageBrightness, .pinParts, .sentPins, .sentPinsLaid, .sentPinsPictures, .sentPinsDrawn]
    /// The page's brightness, which the pins choose their edge from, as a pin on a page does (`LivePinLayer`).
    /// The page is the same night sky in either appearance.
    private var pageBrightness: LivePacket.Luminance?
    /// Preparation waits this long into the page's opening, past the page's own entrance.
    private static let preparingFrom: TimeInterval = 0.5
    /// Once the gels' Metal work has been idle for more than 1.0 to 1.7 s, the next gel commit waits 4 to 6 ms on the main
    /// thread to be scheduled (`GelDrawable.show`). A one-pixel clear this often while the demo plays keeps it from idling.
    private static let warmEvery: TimeInterval = 0.5
    private var warmedAt: CFTimeInterval = -.infinity
    private var warmTarget: MTLTexture?

    /// Live ink's pins and areas at the size the small Mac's screen shows them.
    static let pinScale: CGFloat = 0.5

    init(screenWidth: CGFloat) {
        scale = screenWidth / InkDemoDesktop.size.width
        picture = InkDemoPicture(scale: scale)
        card = InkDemoCard(scale: stage.marks.contentsScale, host: stage)
        pointer.anchorPoint = .zero
        pointer.contentsScale = 2
        pointer.actions = ["position": NSNull(), "opacity": NSNull()]
        pointer.opacity = 0
        stage.layer?.insertSublayer(picture.layer, at: 0)
        stage.layer?.insertSublayer(veil.layer, above: picture.layer)
        let screen = CGSize(width: screenWidth, height: (InkDemoDesktop.size.height * scale).rounded())
        veil.place(size: screen, corner: InkDemoMasthead.cornerRadius, menuBar: InkDemoDesktop.menuBarHeight * scale)
        card.place(size: screen, corner: InkDemoMasthead.cornerRadius)
        // Over the field, as Vignette's cards are over a live note's popover, which hangs from live ink's overlay.
        stage.layer?.addSublayer(field.layer)
        stage.layer?.addSublayer(card.layer)
        stage.layer?.addSublayer(pointer)
        keysView.layer?.addSublayer(keys.layer)
        placeKeys()
        picture.showStill()
        stage.movedToWindow = { [weak self] in self?.refreshPlaying() }
        stage.scrolledAwayChanged = { [weak self] in self?.refreshPlaying() }
        stage.marks.page = { [weak self] in self?.pageBrightness }
    }

    private var canPlay: Bool {
        let settings = Settings.shared
        return (settings.motionScale > 0 || settings.reduceMotion) && stage.window?.occlusionState.contains(.visible) == true
            && !stage.isScrolledAway
    }

    /// The view is on screen: plays from the start whenever the demo can be seen.
    func play() {
        shown = true
        refreshPlaying()
    }

    /// The view has gone: stops, and shows every change made, still.
    func stop() {
        shown = false
        refreshPlaying()
    }

    /// The stage joined or left a window, the window was covered or uncovered, the demo was scrolled away or back,
    /// or the motion settings changed: plays or stops to match.
    func refreshPlaying() {
        if shown, canPlay { start() } else { halt() }
    }

    private func start() {
        guard !playing else { return }
        playing = true
        began = CACurrentMediaTime()
        loops = 0
        warmedAt = -.infinity
        InkGel.buildAhead()
        stage.onFrame = { [weak self] in self?.refreshed(showing: $0) }
        stage.isRunning = true
        Log.write("[ink-demo] began")
    }

    private func halt() {
        guard playing else { return }
        playing = false
        stage.isRunning = false
        stage.onFrame = nil
        clear()
        pointer.opacity = 0
        stage.light(from: nil)
        picture.showStill()
        Log.write("[ink-demo] stopped")
    }

    private func clear() {
        comment = nil
        stage.marks.show([], markStyle: Self.markStyle(), textStyle: Settings.shared.data.ui.textStyle, drawingOn: [], pulsing: [])
        field.layer.opacity = 0
        veil.clear()
        card.clear()
        keys.set(chord: [], enter: false, animated: false)
    }

    private func refreshed(showing now: CFTimeInterval) {
        let elapsed = now - began
        let loop = Int(elapsed / InkDemoScript.length)
        if loop != loops {
            loops = loop
            Log.write("[ink-demo] loop \(loop)")
        }
        let reduceMotion = Settings.shared.reduceMotion
        let moment = InkDemoScript.moment(at: elapsed)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        picture.show(at: moment.loop, reduceMotion: reduceMotion)
        movePointer(moment, reduceMotion: reduceMotion)
        showComment(moment, loop: loop, reduceMotion: reduceMotion)
        CATransaction.commit()
        keys.set(chord: InkDemoScript.chordKeys(moment, count: keys.chordCount), enter: InkDemoScript.returnDown(moment))
        if moment.comment == nil, moment.loop >= Self.preparingFrom { prepareNext() }
        if elapsed >= Self.preparingFrom, now - warmedAt >= Self.warmEvery {
            warmedAt = now
            keepGelsWarm()
        }
    }

    private func keepGelsWarm() {
        guard let metal = InkGel.metal else { return }
        if warmTarget == nil {
            let described = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: 1, height: 1, mipmapped: false)
            described.usage = .renderTarget
            described.storageMode = .private
            warmTarget = metal.device.makeTexture(descriptor: described)
        }
        guard let warmTarget, let commands = metal.queue.makeCommandBuffer() else { return }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = warmTarget
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        commands.makeRenderCommandEncoder(descriptor: pass)?.endEncoding()
        commands.commit()
    }

    private var dark: Bool { stage.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }

    /// While only the page moves, does one piece a frame of what the first comment would otherwise do
    /// for the first time in one frame: the field's colours and words, then a pin.
    private func prepareNext() {
        if field.prepareNext(dark: dark) || preparations.isEmpty { return }
        switch preparations.removeFirst() {
        case .pageBrightness: pageBrightness = picture.brightness
        case .pinParts:
            let pin = Self.markStyle().pin, scale = stage.marks.contentsScale
            DispatchQueue.global(qos: .userInitiated).async { PinTeardrop.readFace(side: pin.side * scale, style: pin) }
        case .sentPins: card.prepare()
        case .sentPinsLaid: card.layPrepared()
        case .sentPinsPictures: card.makePreparedPictures()
        case .sentPinsDrawn:
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            PinGel.draw(card.drawPrepared())
            CATransaction.commit()
        }
    }

    /// The keys' gap below the screen.
    static let keysGap: CGFloat = 4

    /// Puts the person's chord on the keys, centred under the screen.
    func placeKeys() {
        keys.place(glyphs: Settings.shared.data.liveInkChordChoice.keys.map(\.glyph), across: InkDemoDesktop.size.width * scale, top: Self.keysGap)
    }

    private func screen(_ desk: CGPoint) -> CGPoint { CGPoint(x: desk.x * scale, y: desk.y * scale) }

    /// The browser window's page, in the screen's points.
    private var page: CGRect { picture.layer.frame }

    /// Draws the pointer as `cursor`, at its own size.
    private func showPointer(as cursor: NSCursor) {
        guard cursor !== pointerCursor else { return }
        pointerCursor = cursor
        pointer.bounds.size = cursor.image.size
        pointer.contents = cursor.image.layerContents(forContentsScale: 2)
    }

    /// The pointer follows the hand, as the Comment cursor while the chord is down, and the pins' light follows it; with
    /// Reduce Motion it waits at each comment's place instead of travelling.
    private func movePointer(_ moment: InkDemoScript.Moment, reduceMotion: Bool) {
        var place = InkDemoScript.pointer(moment)
        if reduceMotion {
            place = InkDemoScript.rest
            if moment.isLive, let index = moment.comment, let times = moment.times, moment.time >= times.keys, moment.time < times.send + 0.3 {
                place = InkDemoScript.comments[index].place.end
            }
        }
        let cursor = InkDemoScript.chordDown(moment) ? commentCursor : .arrow
        showPointer(as: cursor)
        let tip = screen(place), hotSpot = cursor.hotSpot, pixels = stage.window?.backingScaleFactor ?? 2
        pointer.position = CGPoint(x: ((tip.x - hotSpot.x) * pixels).rounded() / pixels, y: ((tip.y - hotSpot.y) * pixels).rounded() / pixels)
        pointer.opacity = 1
        stage.light(from: tip)
    }

    /// The pin and its field through one comment, by its times: the press, the area as it is drawn, the
    /// field and its words, the thinking light once it is sent, and the card, which the pin leaves the window for.
    private func showComment(_ moment: InkDemoScript.Moment, loop: Int, reduceMotion: Bool) {
        guard let index = moment.comment, let times = moment.times, moment.isLive, moment.time >= times.click else {
            if comment != nil { clear() }
            return
        }
        let u = moment.time
        if comment?.index != index || comment?.loop != loop {
            clear()
            comment = (index, loop, UUID(), nil, LivePinPress(at: screen(InkDemoScript.comments[index].place.start)), false)
        }
        guard var current = comment else { return }
        let style = Self.markStyle(), ui = Settings.shared.data.ui
        // The copy takes the pin's place in the frame the pin goes. With Reduce Motion nothing flies: the pin fades.
        let leaving = u >= times.takeOff
        let gone = leaving && (!reduceMotion || u >= times.takeOff + LiveMarksLayer.finishDuration(.dismissed))
        let tint = current.mark.flatMap { stage.marks.pinTint($0.id) }
        var appearing = Set<Mark.ID>()
        if var press = current.press {
            // With Reduce Motion the area is whole from the click, as the pointer waits at its far corner.
            let hand = reduceMotion ? InkDemoScript.comments[index].place.end : InkDemoScript.pointer(moment)
            press.move(to: screen(hand), dragDistance: ui.dragDistance)
            let released = u >= times.open
            if let place = released ? press.placed(smallest: ui.smallestRectangle) : press.area {
                if current.mark == nil { appearing.insert(current.id) }
                current.mark = Mark(id: current.id, LivePin(number: index + 1, at: place, on: stage.bounds, markStyle: style), markStyle: style)
            }
            current.press = released ? nil : press
        }
        if let mark = current.mark {
            if gone, !reduceMotion, !current.finished {
                // Taken off with no fade, as a sent pin is (`LiveInk.sentPinsTookOff`): its copy shows in this frame.
                current.finished = true
                stage.marks.startHandOff(mark.id)
                stage.marks.endHandOff(mark.id)
            } else if gone {
                stage.marks.show([], markStyle: style, textStyle: ui.textStyle, drawingOn: [], pulsing: [])
            } else if leaving, !current.finished {
                current.finished = true
                stage.marks.show([mark], markStyle: style, textStyle: ui.textStyle, drawingOn: [], pulsing: [], finishing: [mark.id: .dismissed])
            } else if !leaving {
                stage.marks.show([mark], markStyle: style, textStyle: ui.textStyle, drawingOn: appearing,
                                 pulsing: u >= times.send && u < times.card ? [mark.id] : [])
            }
        }
        comment = current
        if let pin = current.mark?.livePin {
            showVeil(round: pin, id: current.id, written: InkDemoScript.typed(moment) > 0 || u >= times.send)
        }
        showField(moment, times: times, index: index, reduceMotion: reduceMotion)
        PinGel.draw(card.show(index, loop: loop, at: u, times: times, pin: current.mark?.livePin, tint: tint,
                              page: { [picture] in picture.shownPage }, dark: dark, reduceMotion: reduceMotion))
    }

    /// Dims the screen round the pin's box as live ink does, until something is `written` in the field.
    private func showVeil(round pin: LivePin, id: Mark.ID, written: Bool) {
        if written { return veil.lift(from: id) }
        veil.show(pin, id: id)
    }

    private func showField(_ moment: InkDemoScript.Moment, times: InkDemoScript.Times, index: Int, reduceMotion: Bool) {
        let u = moment.time
        // The field leaves as the request is stored, as a sent note does (`LiveMarksLayer.popoverLeave`).
        let leave = reduceMotion ? LiveMarksLayer.doneFade : LiveMarksLayer.doneAway
        guard u >= times.open, u < times.card + leave, let pin = comment?.mark?.livePin else {
            field.layer.opacity = 0
            return
        }
        let place = Self.fieldPlace(for: pin, markStyle: Self.markStyle(), page: page)
        field.place(at: place.frame.origin, edge: place.edge, tip: place.tip)
        let words = InkDemoScript.comments[index].words
        let typed = InkDemoScript.typed(moment)
        // A pin with no area blooms out of its tip as the field opens: the field waits until it is half grown.
        let opening = times.open + (pin.area == nil ? Settings.shared.motionUI.pinBloomDuration / 2 : 0)
        let state = InkDemoField.State(words: String(words.prefix(typed)), open: InkDemoScript.clamp((u - opening) / 0.18),
                                       leaving: InkDemoScript.clamp((u - times.card) / leave),
                                       settled: InkDemoScript.smooth(times.send, times.send + 0.2, u), thinking: u >= times.send,
                                       time: u, typing: typed > 0 && typed < words.count)
        field.show(state, dark: dark, motion: !reduceMotion)
    }

    /// Where the field hangs from a pin, in the screen's points: its top left, the pin's side it hangs on,
    /// and how far along its own side its arrow points at the pin.
    struct FieldPlace {
        let frame: CGRect
        let edge: PopoverPlace.Edge
        let tip: CGFloat
    }

    /// Where the field hangs from `pin`, as live ink hangs its field (`LiveAnswerLayout.fieldHang`): beside
    /// the teardrop, right of it first, then left, above and below, on the first side where it stays on
    /// `page` and off the pin's own area. On each side it is centred on the teardrop, then slid along that
    /// side onto the page, as AppKit places a popover, on whole points.
    static func fieldPlace(for pin: LivePin, markStyle: MarkStyle, page: CGRect) -> FieldPlace {
        let standOff = LiveAnswerLayout.standOff * pinScale
        let at = pin.square(markStyle.pin).insetBy(dx: -standOff, dy: -standOff)
        let size = InkDemoField.size, arrow = InkDemoField.arrow, room = page.insetBy(dx: 6, dy: 6)
        let own = pin.area?.insetBy(dx: -4 * pinScale, dy: -4 * pinScale)
        let places = [PopoverPlace.Edge.right, .left, .above, .below].map { edge -> FieldPlace in
            var origin = switch edge {
            case .right: CGPoint(x: at.maxX + arrow, y: at.midY - size.height / 2)
            case .left: CGPoint(x: at.minX - arrow - size.width, y: at.midY - size.height / 2)
            case .above: CGPoint(x: at.midX - size.width / 2, y: at.minY - arrow - size.height)
            case .below: CGPoint(x: at.midX - size.width / 2, y: at.maxY + arrow)
            }
            origin = CGPoint(x: origin.x.rounded(), y: origin.y.rounded())
            if edge == .right || edge == .left {
                origin.y = min(max(origin.y, room.minY.rounded(.up)), (room.maxY - size.height).rounded(.down))
            } else {
                origin.x = min(max(origin.x, room.minX.rounded(.up)), (room.maxX - size.width).rounded(.down))
            }
            return FieldPlace(frame: CGRect(origin: origin, size: size), edge: edge,
                              tip: edge == .right || edge == .left ? at.midY - origin.y : at.midX - origin.x)
        }
        return places.first { room.contains($0.frame) && !(own?.intersects($0.frame) ?? false) } ?? places[0]
    }

    /// The person's mark style, with every length halved for the small screen.
    static func markStyle() -> MarkStyle {
        var style = Settings.shared.data.ui.markStyle
        let k = pinScale
        style.strokeWidth *= k
        style.edgeWidth *= k
        style.pin.side *= k
        style.pin.rimWidth *= k
        style.pin.shadowRadius *= k
        style.pin.shadowOffset *= k
        style.pin.gelHandle *= k
        style.pin.gelHandleCore *= k
        style.pin.gelHandleRounding *= k
        style.pin.gelHandleCoreShadowRadius *= k
        style.pin.gelOutline *= k
        style.pin.gelOutlineCorner *= k
        style.pin.gelRing *= k
        style.pin.gelRingGap *= k
        style.pin.gelFaceShadowRadius *= k
        style.pin.offerGap *= k
        return style
    }
}
