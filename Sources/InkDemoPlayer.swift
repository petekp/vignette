import AppKit
import Combine

/// Plays `InkDemoScript` on a small Mac: the page's picture twelve steps a second (`InkDemoPicture`),
/// and over it, each display refresh, the pointer, live ink's own pin and area at half size, and the
/// demo's comment field (`InkDemoField`). Nothing is sent. It runs only while it can be seen: no clock
/// and no drawing while hidden, covered or with motion off.
@MainActor
final class InkDemoPlayer: ObservableObject {
    @Published private(set) var playing = false

    let stage = SetupInkStage()
    /// Screen points per desktop point.
    let scale: CGFloat
    private let picture: InkDemoPicture
    private let field = InkDemoField()
    private let keys = InkDemoKeys()
    private let veil = InkDemoVeil()
    private let pointer = CALayer()
    private let hotSpot: CGPoint
    private var began: CFTimeInterval = 0
    /// The comment on screen: its number in the story, its mark, and its press while the area is drawn.
    private var comment: (index: Int, loop: Int, id: Mark.ID, mark: Mark?, press: LivePinPress?, finished: Bool)?
    private var loops = 0
    /// The view is on screen, between its appearing and its going.
    private var shown = false
    /// What placing the first comment's pin would otherwise build for the first time in that one frame,
    /// done one a frame before it, after the field's own parts (`InkDemoField.prepareNext`). The pin's
    /// letters and gel pictures are made off the main thread.
    private enum Preparation { case gel, backdropWatch, pinParts, veilEdges }
    private var preparations: [Preparation] = [.gel, .backdropWatch, .pinParts, .veilEdges]
    /// Preparation waits this long into the page's opening, past the page's own entrance.
    private static let preparingFrom: TimeInterval = 0.5

    /// Live ink's pins and areas at the size the small Mac's screen shows them.
    static let pinScale: CGFloat = 0.5

    /// The agent the demo's comments go to.
    var agent: AgentClient {
        get { field.agent }
        set { field.agent = newValue }
    }

    init(screenWidth: CGFloat) {
        scale = screenWidth / InkDemoDesktop.size.width
        picture = InkDemoPicture(scale: scale)
        let arrow = NSCursor.arrow
        hotSpot = arrow.hotSpot
        pointer.anchorPoint = .zero
        pointer.bounds.size = arrow.image.size
        pointer.contentsScale = 2
        pointer.contents = arrow.image.layerContents(forContentsScale: 2)
        pointer.actions = ["position": NSNull(), "opacity": NSNull()]
        pointer.opacity = 0
        stage.layer?.insertSublayer(picture.layer, at: 0)
        stage.layer?.insertSublayer(veil.layer, above: picture.layer)
        let screen = CGSize(width: screenWidth, height: (InkDemoDesktop.size.height * scale).rounded())
        veil.place(size: screen, corner: InkDemoMasthead.cornerRadius, menuBar: InkDemoDesktop.menuBarHeight * scale)
        stage.layer?.addSublayer(field.layer)
        stage.layer?.addSublayer(pointer)
        stage.layer?.addSublayer(keys.layer)
        placeKeys()
        picture.showStill()
        stage.movedToWindow = { [weak self] in self?.refreshPlaying() }
    }

    private var canPlay: Bool {
        let settings = Settings.shared
        return (settings.motionScale > 0 || settings.reduceMotion) && stage.window?.occlusionState.contains(.visible) == true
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

    /// The stage joined or left a window, the window was covered or uncovered, or the motion settings
    /// changed: plays or stops to match.
    func refreshPlaying() {
        if shown, canPlay { start() } else { halt() }
    }

    private func start() {
        guard !playing else { return }
        playing = true
        began = CACurrentMediaTime()
        loops = 0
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
        picture.showStill()
        Log.write("[ink-demo] stopped")
    }

    private func clear() {
        comment = nil
        stage.marks.show([], markStyle: Self.markStyle(), textStyle: Settings.shared.data.ui.textStyle, drawingOn: [], pulsing: [])
        field.layer.opacity = 0
        veil.clear()
        keys.set(chord: false, enter: false, animated: false)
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
        keys.set(chord: InkDemoScript.chordDown(moment), enter: InkDemoScript.returnDown(moment))
        if moment.comment == nil, moment.loop >= Self.preparingFrom { prepareNext() }
    }

    private var dark: Bool { stage.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }

    /// While only the page moves, does one piece a frame of what the first comment would otherwise do
    /// for the first time in one frame: the field's colours and words, then a pin.
    private func prepareNext() {
        if field.prepareNext(dark: dark) || preparations.isEmpty { return }
        switch preparations.removeFirst() {
        case .gel: _ = InkGel.metal
        // A pin starts it as it first shows: it asks the window server and waits for the answer.
        case .backdropWatch: InkBackdrop.shared.keepFresh()
        case .pinParts:
            let pin = Self.markStyle().pin, scale = stage.marks.contentsScale
            DispatchQueue.global(qos: .userInitiated).async { PinTeardrop.readFace(side: pin.side * scale, style: pin) }
            if let device = InkGel.metal?.device {
                GelSheet.makeAhead(GelSheet.most, fitting: PinGelPieces.teardropRoom(scale: scale), device: device)
            }
        case .veilEdges: LiveVeilEdge.makeReady()
        }
    }

    /// The keys' gap from the browser window's left and bottom edges.
    private static let keysInset: CGFloat = 8

    /// Puts the person's chord on the keys, in the browser window's bottom left corner.
    func placeKeys() {
        let window = InkDemoDesktop.window, height = InkDemoDesktop.size.height
        let bottom = ((height - window.maxY) * scale + Self.keysInset).rounded()
        let corner = CGPoint(x: (window.minX * scale + Self.keysInset).rounded(), y: (height * scale).rounded() - bottom)
        keys.place(glyphs: Settings.shared.data.liveInkChordChoice.keys.map(\.glyph), bottomLeft: corner)
    }

    private func screen(_ desk: CGPoint) -> CGPoint { CGPoint(x: desk.x * scale, y: desk.y * scale) }

    /// The browser window's page, in the screen's points.
    private var page: CGRect { picture.layer.frame }

    /// The arrow follows the hand; with Reduce Motion it waits at each comment's place instead of travelling.
    private func movePointer(_ moment: InkDemoScript.Moment, reduceMotion: Bool) {
        var place = InkDemoScript.pointer(moment)
        if reduceMotion {
            place = InkDemoScript.rest
            if moment.isLive, let index = moment.comment, let times = moment.times, moment.time >= times.keys, moment.time < times.send + 0.3 {
                place = InkDemoScript.comments[index].place.end
            }
        }
        let tip = screen(place), pixels = stage.window?.backingScaleFactor ?? 2
        pointer.position = CGPoint(x: ((tip.x - hotSpot.x) * pixels).rounded() / pixels, y: ((tip.y - hotSpot.y) * pixels).rounded() / pixels)
        pointer.opacity = 1
    }

    /// The pin and its field through one comment, by its times: the press, the area as it is drawn, the
    /// field and its words, the thinking light once it is sent, and the done light as the drawing changes.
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
        let finishing = u >= times.change
        let gone = u >= times.change + LiveMarksLayer.finishDuration(.done)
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
            if gone {
                stage.marks.show([], markStyle: style, textStyle: ui.textStyle, drawingOn: [], pulsing: [])
            } else if finishing, !current.finished {
                current.finished = true
                stage.marks.show([mark], markStyle: style, textStyle: ui.textStyle, drawingOn: [], pulsing: [], finishing: [mark.id: .done])
            } else if !finishing {
                stage.marks.show([mark], markStyle: style, textStyle: ui.textStyle, drawingOn: appearing,
                                 pulsing: u >= times.send ? [mark.id] : [])
            }
        }
        comment = current
        if let pin = current.mark?.livePin {
            showVeil(round: pin, id: current.id, placed: current.press == nil, written: InkDemoScript.typed(moment) > 0 || u >= times.send)
        }
        showField(moment, times: times, index: index, reduceMotion: reduceMotion)
    }

    /// Dims the screen round the pin as live ink does: while its area is drawn, and once it is `placed`, round its
    /// field too, until something is `written` in the field.
    private func showVeil(round pin: LivePin, id: Mark.ID, placed: Bool, written: Bool) {
        if written { return veil.lift(from: id) }
        let style = Self.markStyle()
        let body = placed ? Self.fieldPlace(for: pin, markStyle: style, page: page).frame : nil
        veil.show(pin, id: id, markStyle: style, body: body, placed: placed)
    }

    private func showField(_ moment: InkDemoScript.Moment, times: InkDemoScript.Times, index: Int, reduceMotion: Bool) {
        let u = moment.time
        guard u >= times.open, u < times.send + 0.95, let pin = comment?.mark?.livePin else {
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
                                       leaving: InkDemoScript.clamp((u - times.send - 0.6) / 0.35),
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
            if edge == .right || edge == .left {
                origin.y = min(max(origin.y, room.minY), room.maxY - size.height)
            } else {
                origin.x = min(max(origin.x, room.minX), room.maxX - size.width)
            }
            origin = CGPoint(x: origin.x.rounded(), y: origin.y.rounded())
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
        style.pin.gelRod *= k
        style.pin.gelHandle *= k
        style.pin.gelHandleCore *= k
        style.pin.gelHandleRounding *= k
        style.pin.gelHandleCoreShadowRadius *= k
        style.pin.gelRing *= k
        style.pin.gelRingGap *= k
        style.pin.gelFaceShadowRadius *= k
        style.pin.offerGap *= k
        return style
    }
}
