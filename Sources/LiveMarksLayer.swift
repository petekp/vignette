import AppKit
import QuartzCore

/// The marks of one live ink surface, a screen's or a window's. Not `MarkLayers`, which shows a
/// drawing on an image; these marks are on no image. Each mark sits in a holder of its own, which
/// fades it, as its window minimises (`LiveWindows`) or its answer points elsewhere.
@MainActor
final class LiveMarksLayer: CALayer {
    @MainActor
    struct Drawn {
        /// Faded as its window minimises or shrinks past it (`LiveWindows`).
        let holder = CALayer()
        /// Inside the holder: dimmed for a tap's preview.
        let previewed = CALayer()
        /// A person's shape, or an agent's shown as the person's while a tap would pick it.
        var ink: InkMarkLayer?
        /// An agent's shape.
        var light: LightMarkLayer?
        var note: NoteLayer?
        /// A person's pin.
        var pin: LivePinLayer?
        /// An agent's focus, under every other mark.
        var focus: FocusLayer?
        var mark: Mark?
        /// The done animation has started on it; the mark is removed once it ends.
        var finished = false
    }

    private(set) var drawn: [Mark.ID: Drawn] = [:]
    private var previewing: Preview?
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
    }

    override init(layer: Any) {
        scale = (layer as? LiveMarksLayer)?.scale ?? 2
        super.init(layer: layer)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// `drawingOn` names the marks that draw themselves on as they appear, in the order of `marks`,
    /// `pulsing` the ones that carry the thinking light, `finishing` the ones that leave, and how, `overDark` the
    /// agent's shapes whose window is dark behind them, and `hands` how the person drew their marks. A
    /// person's mark that draws itself on eases from where the hand drew it, when its hand is known.
    func show(_ marks: [Mark], markStyle: MarkStyle, textStyle: TextStyle, drawingOn: Set<Mark.ID>, pulsing: Set<Mark.ID>,
              finishing: [Mark.ID: Finish] = [:], overDark: Set<Mark.ID> = [], hands: [Mark.ID: InkHand] = [:]) {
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
            var record = drawn[mark.id] ?? Drawn()
            let new = drawn[mark.id] == nil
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
                let pin = record.pin ?? LivePinLayer(scale: contentsScale, host: host, blooms: drawingOn.contains(mark.id))
                if record.pin == nil { record.previewed.addSublayer(pin.root); record.pin = pin }
                pin.show(livePin, id: mark.id, markStyle: markStyle)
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

    /// Shows what a tap would do to one mark, and puts the last one back, over a short fade.
    func preview(_ preview: Preview?) {
        guard preview != previewing else { return }
        let old = previewing
        previewing = preview
        CATransaction.begin()
        CATransaction.setAnimationDuration(Settings.shared.motionUI.liveInkHideFade)
        if let old { apply(old, on: false) }
        if let preview { apply(preview, on: true) }
        CATransaction.commit()
    }

    private func apply(_ preview: Preview, on: Bool) {
        guard let record = drawn[preview.id] else { return }
        switch preview {
        case .erase:
            record.previewed.opacity = on ? 0.35 : 1
            showPopover(of: preview.id, fade: CATransaction.animationDuration())
            if preview.id == note?.place.anchor { placeNote(fade: CATransaction.animationDuration()) }
        case .pick:
            guard let mark = record.mark, let markStyle, let light = record.light else { return }
            // The light gives way to the person's ink, which is what a tap would make it.
            let ink: InkMarkLayer
            if let shown = record.ink {
                ink = shown
            } else {
                ink = InkMarkLayer(scale: scale)
                ink.show(Self.persons(mark), hand: nil, markStyle: markStyle)
                record.previewed.addSublayer(ink)
                var record = record
                record.ink = ink
                drawn[preview.id] = record
                // A layer added in this transaction takes its first opacity without animating.
                let appear = CABasicAnimation(keyPath: "opacity")
                appear.fromValue = 0
                appear.duration = CATransaction.animationDuration()
                ink.add(appear, forKey: "pick")
            }
            ink.opacity = on ? 1 : 0
            light.root.opacity = on ? 0 : 1
        }
    }

    /// An answer's mark drawn as the person's.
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

    /// Takes these marks off without a fade, in the turn another layer starts drawing them where they
    /// are, so no frame shows two of one mark.
    func handOff(_ ids: Set<Mark.ID>) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for id in ids {
            if previewing?.id == id { previewing = nil }
            popovers.removeValue(forKey: id)?.close(fade: 0)
            drawn.removeValue(forKey: id)?.holder.removeFromSuperlayer()
        }
        CATransaction.commit()
    }

    /// Fades a mark out and lets it go, rather than taking it off in a frame.
    private func remove(_ id: Mark.ID) {
        if previewing?.id == id { previewing = nil }
        popovers.removeValue(forKey: id)?.close(fade: Self.removalFade)
        guard let holder = drawn.removeValue(forKey: id)?.holder else { return }
        Self.fadeOut(holder)
    }

    /// Fades `layer` out over `removalFade` and takes it off.
    static func fadeOut(_ layer: CALayer) {
        let fade = removalFade
        guard fade > 0, layer.opacity > 0 else { layer.removeFromSuperlayer(); return }
        CATransaction.begin()
        CATransaction.setCompletionBlock { layer.removeFromSuperlayer() }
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

    /// Fades a mark in or out over `duration`, from wherever a fade under way has got to.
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
