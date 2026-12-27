import AppKit
import QuartzCore

/// The marks of one live ink surface, a screen's or a window's. Not `MarkLayers`, which shows a
/// drawing on an image; these marks are on no image. Each mark sits in a holder of its own, which
/// fades it, as its window minimises (`LiveWindows`) or its answer points elsewhere.
@MainActor
final class LiveMarksLayer: CALayer {
    @MainActor
    struct Drawn {
        let holder = CALayer()
        /// Inside the holder: what `finish` fades out.
        let previewed = CALayer()
        /// A person's shape, or an agent's shown as the person's while a click would pick it.
        var ink: InkMarkLayer?
        /// An agent's shape.
        var light: LightMarkLayer?
        var note: NoteLayer?
        /// A person's pin.
        var pin: LivePinLayer?
        /// An agent's focus, under every other mark.
        var focus: FocusLayer?
        var mark: Mark?
        /// `finish` has started on it; the mark is removed once that ends.
        var finished = false
    }

    private(set) var drawn: [Mark.ID: Drawn] = [:]
    /// The brightness of the page the pins it makes lie on, in its coordinates, for marks over a page of their own.
    /// Without it, as on live ink's screens, each pin reads the screen behind it.
    var page: (() -> LivePacket.Luminance?)? { didSet { spares = [] } }
    /// How many pin layers it keeps once their pins are gone, for the next pins it shows. Live ink's screens keep none.
    var sparePins = 0 { didSet { spares = Array(spares.prefix(sparePins)) } }
    private var spares: [LivePinLayer] = []
    /// Pins another layer has taken over, drawn here until that one's copy can be seen (`PinHandOff`).
    private var handedOff: [Mark.ID: Drawn] = [:]
    /// Draws the pins handed off, in the marks' coordinates. A surface puts it under its pointer field, as a window's
    /// overlay is, so a pin looks the same when the overlay's copy takes its place.
    let handedOffLayer = CALayer()
    var isHandingOff: Bool { !handedOff.isEmpty }
    private var previewing: Mark.ID?
    private var markStyle: MarkStyle?
    let scale: CGFloat
    /// An answer's reply is a popover from this view, the one whose layer holds the marks, rather
    /// than a note drawn here.
    weak var host: NSView?
    var popovers: [Mark.ID: ReplyPopover] = [:]
    /// The person's note, hung from one of these marks as a reply is, or from a point by the pointer
    /// when its `anchor` is nil: `place` is in the marks' coordinates.
    var note: (panel: LiveNotePopover, place: PopoverPlace, takingKeys: Bool)?
    var holdsNote: Bool { note != nil }

    init(scale: CGFloat) {
        self.scale = scale
        super.init()
        anchorPoint = .zero
        contentsScale = scale
        handedOffLayer.anchorPoint = .zero
    }

    override init(layer: Any) {
        scale = (layer as? LiveMarksLayer)?.scale ?? 2
        super.init(layer: layer)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// `drawingOn` names the marks that draw themselves on as they appear, in the order of `marks`,
    /// `heldBack` the pins another layer still shows, `pulsing` the ones that carry the thinking light,
    /// `finishing` the ones that leave, and how, `overDark` the agent's shapes whose window is dark behind
    /// them, and `hands` how the person drew their marks. A person's mark that draws itself on eases from
    /// where the hand drew it, when its hand is known.
    func show(_ marks: [Mark], markStyle: MarkStyle, textStyle: TextStyle, drawingOn: Set<Mark.ID>, heldBack: Set<Mark.ID> = [],
              pulsing: Set<Mark.ID>, finishing: [Mark.ID: Finish] = [:], overDark: Set<Mark.ID> = [], hands: [Mark.ID: InkHand] = [:]) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let ids = Set(marks.map(\.id))
        for id in drawn.keys where !ids.contains(id) { remove(id) }
        var delay: CFTimeInterval = 0
        let motion = Settings.shared.motionUI
        self.markStyle = markStyle
        // One check for what finishes together: on its note, or its last shape when it has none. A
        // reply's popover would cover a check on it.
        let done = marks.filter { finishing[$0.id] == .done && $0.popover == nil }
        let checked = (done.first { if case .text = $0.geometry { true } else { false } } ?? done.last)?.id
        var appearing = Set<Mark.ID>()
        for mark in marks {
            let known = drawn[mark.id] ?? takeBack(mark.id)
            var record = known ?? Drawn()
            let new = known == nil
            if new {
                record.holder.anchorPoint = .zero
                record.previewed.anchorPoint = .zero
                record.holder.addSublayer(record.previewed)
                addSublayer(record.holder)
            }
            record.mark = mark
            if mark.popover != nil, let host {
                if popovers[mark.id] == nil { popovers[mark.id] = ReplyPopover(host: host) }
                if drawingOn.contains(mark.id) { appearing.insert(mark.id) }
            } else if let place = mark.focus {
                let focus = record.focus ?? FocusLayer()
                focus.show(place, spot: mark.shapeExtent ?? place.target)
                if record.focus == nil {
                    record.previewed.addSublayer(focus.root)
                    record.holder.zPosition = -1
                    record.focus = focus
                }
                if drawingOn.contains(mark.id) { focus.appear(duration: Focus.fade * Settings.shared.motionScale) }
            } else if let livePin = mark.livePin {
                let pin = record.pin ?? newPin(blooms: drawingOn.contains(mark.id))
                if record.pin == nil { record.previewed.addSublayer(pin.root); record.pin = pin }
                let isHeld = heldBack.contains(mark.id)
                if isHeld, new {
                    undrawn.insert(mark.id)
                    HeldPins.shared.add(mark.id, number: livePin.number, on: self)
                } else if !isHeld || !undrawn.contains(mark.id) || finishing[mark.id] != nil {
                    undrawn.remove(mark.id)
                    pin.show(livePin, id: mark.id, markStyle: markStyle)
                }
                pin.root.opacity = isHeld ? Self.allButClear : 1
            } else if case .text = mark.geometry {
                let note = record.note ?? NoteLayer(scale: scale)
                note.show(mark, textStyle: textStyle, markStyle: markStyle)
                if record.note == nil { record.previewed.addSublayer(note); record.note = note }
                if drawingOn.contains(mark.id) { note.springIn(after: delay, duration: motion.liveInkDrawOn); delay += motion.liveInkDrawOn * 0.3 }
            } else if mark.agent {
                let light = record.light ?? LightMarkLayer(scale: scale)
                light.show(mark, markStyle: markStyle, dark: overDark.contains(mark.id))
                if record.light == nil { record.previewed.addSublayer(light.root); record.light = light }
                if drawingOn.contains(mark.id) {
                    light.drawOn(after: delay, duration: motion.liveInkDrawOn, settle: Self.lightSettle * Settings.shared.motionScale)
                    delay += motion.liveInkDrawOn * 0.6
                }
            } else {
                let ink = record.ink ?? InkMarkLayer(scale: scale)
                let hand = hands[mark.id]
                ink.show(mark, hand: hand, markStyle: markStyle)
                if record.ink == nil { record.previewed.addSublayer(ink); record.ink = ink }
                if drawingOn.contains(mark.id), let hand {
                    ink.ease(from: hand.drawn(for: mark))
                } else if drawingOn.contains(mark.id) {
                    ink.drawOn(after: delay, duration: motion.liveInkDrawOn)
                    delay += motion.liveInkDrawOn * 0.6
                }
            }
            if let how = finishing[mark.id], !record.finished {
                record.finished = true
                finish(record, how, check: mark.id == checked, markStyle: markStyle, textStyle: textStyle)
            }
            drawn[mark.id] = record
        }
        for mark in marks {
            guard let record = drawn[mark.id] else { continue }
            let thinking = pulsing.contains(mark.id) && finishing[mark.id] == nil
            think(record, thinking, markStyle: markStyle)
            popovers[mark.id]?.think(thinking)
        }
        CATransaction.commit()
        for mark in marks where popovers[mark.id] != nil && finishing[mark.id] == nil {
            showPopover(of: mark.id, appearing: appearing.contains(mark.id))
        }
        placeNote()
    }

    /// Hangs the person's note from `place`'s anchor when this layer draws that mark, or from `place`
    /// itself when it has none, and else lets go of it. `place` is in the marks' coordinates. Without
    /// `takingKeys`, it opens without the keys.
    func hang(_ panel: LiveNotePopover?, place: PopoverPlace?, takingKeys: Bool = true) {
        guard let panel, let place, place.anchor.map({ drawn[$0] != nil }) ?? true else { note = nil; return }
        guard note?.panel !== panel || note?.place != place else { return }
        note = (panel, place, takingKeys)
        placeNote()
    }

    /// The marks go to a screen of another scale. Only pins draw at it; other marks keep the scale they were made at.
    func setScale(_ scale: CGFloat) {
        guard contentsScale != scale else { return }
        contentsScale = scale
        for record in drawn.values { record.pin?.setScale(scale) }
    }

    /// The marks came to rest over something else: each pin takes the edge that stands out there.
    func readScreenBehindPins() {
        for record in drawn.values { record.pin?.readScreen() }
    }

    /// Puts every reply and the note where their marks are now, after the layer moved in its window.
    func placePopovers() {
        for (id, record) in drawn where popovers[id] != nil && !record.finished { showPopover(of: id) }
        placeNote()
    }

    /// Puts a reply's popover where its mark is now, faded as its mark is, over `fade` seconds.
    private func showPopover(of id: Mark.ID, appearing: Bool = false, fade: CFTimeInterval = 0) {
        guard let popover = popovers[id], let record = drawn[id], let mark = record.mark, let place = mark.popover,
              let hostLayer = host?.layer else { return }
        popover.show(mark, place: place, at: record.holder.convert(place.at, to: hostLayer), appearing: appearing)
        popover.fade(to: Self.opacity(of: record), duration: fade)
    }

    /// Puts the note where the mark it hangs from is now, faded as that mark is, over `fade` seconds.
    private func placeNote(fade: CFTimeInterval = 0) {
        guard let note, let host, let hostLayer = host.layer else { return }
        let record = note.place.anchor.flatMap { drawn[$0] }
        guard note.place.anchor == nil || record != nil else { return }
        note.panel.hang(from: host, at: (record?.holder ?? self).convert(note.place.at, to: hostLayer), place: note.place,
                        takingKeys: note.takingKeys)
        note.panel.follow(record.map(Self.opacity) ?? 1, duration: fade)
    }

    /// How strongly a mark shows, and a popover hung from it with it.
    private static func opacity(of record: Drawn) -> CGFloat { CGFloat(record.holder.opacity * record.previewed.opacity) }

    func popover(of id: Mark.ID) -> ReplyPopover? { popovers[id] }

    /// Shows an answer's mark in the person's colour, as a click where the pointer is would make it, and
    /// puts the last one back, over a short fade.
    func preview(_ picked: Mark.ID?) {
        guard picked != previewing else { return }
        let old = previewing
        previewing = picked
        CATransaction.begin()
        CATransaction.setAnimationDuration(Settings.shared.motionUI.liveInkHideFade)
        if let old { showPicked(old, false) }
        if let picked { showPicked(picked, true) }
        CATransaction.commit()
    }

    private func showPicked(_ id: Mark.ID, _ picked: Bool) {
        guard var record = drawn[id], let mark = record.mark, let markStyle, let light = record.light else { return }
        let ink: InkMarkLayer
        if let shown = record.ink {
            ink = shown
        } else {
            ink = InkMarkLayer(scale: scale)
            ink.show(Self.persons(mark), hand: nil, markStyle: markStyle)
            record.previewed.addSublayer(ink)
            record.ink = ink
            drawn[id] = record
            // A layer added in this transaction takes its first opacity without animating.
            let appear = CABasicAnimation(keyPath: "opacity")
            appear.fromValue = 0
            appear.duration = CATransaction.animationDuration()
            ink.add(appear, forKey: "pick")
        }
        ink.opacity = picked ? 1 : 0
        light.root.opacity = picked ? 0 : 1
    }

    private static func persons(_ mark: Mark) -> Mark {
        var own = mark
        own.agent = false
        return own
    }

    /// How long an erased or cleared mark takes to fade out.
    static var removalFade: CFTimeInterval { Settings.shared.motionUI.liveInkHideFade * 1.5 }

    /// Fades every mark out and lets it go.
    func removeAll() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for id in Array(drawn.keys) { remove(id) }
        CATransaction.commit()
    }

    // MARK: Handing a pin to another layer

    /// Too faint to change a pixel, and yet drawn: the gel's clock keeps it lit, so it looks as the other layer's
    /// copy does once it is revealed.
    private static let allButClear: Float = 0.001

    /// The pins held back that `HeldPins` has yet to draw.
    private var undrawn: Set<Mark.ID> = []

    /// Draws a pin held back for the first time. False when it is drawn already, or gone.
    @discardableResult
    func drawHeldBack(_ id: Mark.ID) -> Bool {
        guard undrawn.remove(id) != nil, let record = drawn[id], let pin = record.pin, let livePin = record.mark?.livePin, let markStyle else { return false }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        pin.show(livePin, id: id, markStyle: markStyle)
        CATransaction.commit()
        return true
    }

    /// Another layer draws this pin from now on, held back. This one keeps it where it is, whatever `show` is given.
    func startHandOff(_ id: Mark.ID) {
        guard let record = drawn.removeValue(forKey: id) else { return }
        handedOff[id] = record
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        handedOffLayer.addSublayer(record.holder)
        CATransaction.commit()
    }

    /// Moves a pin handed off by `offset` from where it was drawn, as its window moves.
    func moveHandedOff(_ id: Mark.ID, by offset: CGPoint) {
        guard let holder = handedOff[id]?.holder, holder.position != offset else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        holder.position = offset
        CATransaction.commit()
    }

    /// The tint a pin is drawn in.
    func pinTint(_ id: Mark.ID) -> PinGel.Tint? { drawn[id]?.pin?.tint ?? handedOff[id]?.pin?.tint }

    /// Shows a pin that was held back.
    func reveal(_ id: Mark.ID) {
        drawHeldBack(id)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        drawn[id]?.pin?.root.opacity = 1
        CATransaction.commit()
    }

    /// Takes a pin handed off away without a fade: the other layer's copy can be seen.
    func endHandOff(_ id: Mark.ID) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let record = handedOff.removeValue(forKey: id)
        record?.holder.removeFromSuperlayer()
        keep(record?.pin)
        CATransaction.commit()
    }

    /// Fades a pin handed off out, as the other layer lost it.
    func cancelHandOff(_ id: Mark.ID) {
        if let holder = handedOff.removeValue(forKey: id)?.holder { Self.fadeOut(holder) }
    }

    /// A pin handed off that is this layer's again, back where it is laid out.
    private func takeBack(_ id: Mark.ID) -> Drawn? {
        guard let record = handedOff.removeValue(forKey: id) else { return nil }
        record.holder.position = .zero
        addSublayer(record.holder)
        return record
    }

    /// Fades a mark out and lets it go, rather than taking it off in a frame.
    private func remove(_ id: Mark.ID) {
        if previewing == id { previewing = nil }
        popovers.removeValue(forKey: id)?.close(fade: Self.removalFade)
        guard let record = drawn.removeValue(forKey: id) else { return }
        Self.fadeOut(record.holder) { [weak self] in self?.keep(record.pin) }
    }

    private func newPin(blooms: Bool) -> LivePinLayer {
        guard let spare = spares.popLast() else { return LivePinLayer(scale: contentsScale, host: host, blooms: blooms, page: page) }
        spare.reuse(scale: contentsScale, blooms: blooms)
        return spare
    }

    /// Keeps a gone pin's layer as a spare, once it is off the screen.
    private func keep(_ pin: LivePinLayer?) {
        guard let pin, spares.count < sparePins else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        pin.putAway()
        CATransaction.commit()
        spares.append(pin)
    }

    /// Fades `layer` out over `removalFade` and takes it off, then runs `gone`.
    static func fadeOut(_ layer: CALayer, then gone: @escaping () -> Void = {}) {
        let fade = removalFade
        guard fade > 0, layer.opacity > 0 else { layer.removeFromSuperlayer(); gone(); return }
        CATransaction.begin()
        CATransaction.setCompletionBlock { layer.removeFromSuperlayer(); gone() }
        let out = CABasicAnimation(keyPath: "opacity")
        out.fromValue = layer.presentation()?.opacity ?? layer.opacity
        out.toValue = 0
        out.duration = fade
        out.timingFunction = CAMediaTimingFunction(name: .easeIn)
        layer.opacity = 0
        layer.add(out, forKey: "fade")
        CATransaction.commit()
    }

    /// Whether a mark is meant to show, whatever a fade under way has got to.
    func isShown(_ id: Mark.ID) -> Bool { (drawn[id]?.holder.opacity ?? 0) > 0 }

    func fade(_ id: Mark.ID, shown: Bool, duration: CFTimeInterval) {
        fade(id, to: shown ? 1 : 0, duration: duration)
    }

    /// Fades a mark to `target`, its opacity, over `duration` from wherever a fade under way has got to.
    func fade(_ id: Mark.ID, to target: Float, duration: CFTimeInterval) {
        guard let holder = drawn[id]?.holder else { return }
        let shown = target > (holder.presentation()?.opacity ?? holder.opacity)
        let from = holder.presentation()?.opacity ?? holder.opacity
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        holder.opacity = target
        CATransaction.commit()
        showPopover(of: id, fade: duration * Double(abs(target - from)))
        if id == note?.place.anchor { placeNote(fade: duration * Double(abs(target - from))) }
        guard duration > 0, from != target else { holder.removeAnimation(forKey: "fade"); return }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = from
        fade.toValue = target
        fade.duration = duration * Double(abs(target - from))
        fade.timingFunction = CAMediaTimingFunction(name: shown ? .easeOut : .easeIn)
        holder.add(fade, forKey: "fade")
    }
}
