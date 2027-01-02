import AppKit
import QuartzCore

/// Pins sent to a session leave the screen as copies that fly to the note's card (`SentPinsTrips`), and Don't send puts them
/// back.
extension LiveInk {
    struct SentPin {
        /// In global top-left points, where it was last.
        var mark: Mark
        var window: CGWindowID?
        /// The window's corner when the mark was there.
        var origin: CGPoint
        /// Its number and its words.
        var entry: LivePins.Entry
        /// The tint it was drawn in, or nil when its window was out of sight.
        var tint: PinGel.Tint?
        /// The person saw it at the edge its place is past.
        var isAtEdge = false
    }

    /// The pins `ids` left with `request`: those that fly to its card stay as they are until their copies take off. The pins `hidden`, which
    /// its picture does not show, fade where they are.
    func sendOff(_ ids: Set<Mark.ID>, leavingOut hidden: Set<Mark.ID>, with request: String) {
        let sent = sentPins(ids), leftOut = sentPins(hidden)
        guard !(sent + leftOut).isEmpty, flyPins?(request, sent, leftOut) == true else { return }
        flying.formUnion(sent.map(\.mark.id).filter(asks.isFinishing))
    }

    /// The pins `ids` as they are now, in number order.
    func sentPins(_ ids: Set<Mark.ID>) -> [SentPin] { asDrawn(pins.sent.filter { ids.contains($0.id) }) }

    func asDrawn(_ entries: [LivePins.Entry]) -> [SentPin] {
        guard !entries.isEmpty else { return [] }
        let places = places
        return entries.compactMap { entry in
            guard let place = places[entry.id] else { return nil }
            return SentPin(mark: place.mark, window: place.window, origin: place.window.flatMap { windows.target(id: $0)?.frame.origin } ?? .zero,
                           entry: entry, tint: place.shown ? tint(of: entry.id) : nil, isAtEdge: windows.atEdge == entry.id)
        }
    }

    /// Where each mark is, on its window before a screen.
    private var places: [Mark.ID: (mark: Mark, shown: Bool, window: CGWindowID?)] {
        var places: [Mark.ID: (mark: Mark, shown: Bool, window: CGWindowID?)] = [:]
        for pin in windows.marks where places[pin.mark.id] == nil { places[pin.mark.id] = (pin.mark, pin.shown, pin.window) }
        for mark in surfaces.lazy.flatMap(\.marks) where places[mark.id] == nil { places[mark.id] = (mark, true, nil) }
        return places
    }

    /// `pin` where it is drawn now, unless its window is out of sight.
    func shown(_ pin: SentPin) -> SentPin? {
        guard let place = places[pin.entry.id], place.shown else { return nil }
        var now = pin
        now.mark = place.mark
        now.window = place.window
        now.origin = place.window.flatMap { windows.target(id: $0)?.frame.origin } ?? .zero
        return now
    }

    func tint(of id: Mark.ID) -> PinGel.Tint? { pinLayers.lazy.compactMap { $0.pinTint(id) }.first }

    private var pinLayers: [LiveMarksLayer] { windows.marksLayers + surfaces.map(\.overlay.marks) }

    /// The copies of these pins can be seen: the pins themselves go at once. One that another ask is about stays.
    func sentPinsTookOff(_ ids: Set<Mark.ID>) {
        let going = ids.intersection(flying)
        flying.subtract(ids)
        for layer in pinLayers {
            for id in going {
                layer.startHandOff(id)
                layer.endHandOff(id)
            }
        }
        finished(going)
    }

    /// The pins have no card to fly to: they fade where they are.
    func fadeSentPins(_ ids: Set<Mark.ID>) {
        flying.subtract(ids)
        showMarks()
        DispatchQueue.main.asyncAfter(deadline: .now() + LiveMarksLayer.finishDuration(.dismissed)) { [weak self] in self?.finished(ids) }
    }

    /// Don't send: the pins are the person's unsent ones again, with their words, where they were on their windows, or on the
    /// screen when their window is gone. With `held` a copy still flies there, and they stay out of sight until
    /// `showPutBack`. No copy flies for `leftOut`, sent with them. Answers `sent` with the numbers they have now, or nothing when live
    /// ink is off.
    func putBack(_ sent: [SentPin], held: Bool, with leftOut: [SentPin] = []) -> [SentPin] {
        guard isOn else { return [] }
        let all = (sent + leftOut).sorted { $0.entry.number < $1.entry.number }, flown = Set(sent.map(\.entry.id))
        // Those still fading out go now, or they would take the pins put back with them.
        finished(Set(all.map(\.mark.id).filter(asks.isFinishing)))
        let back = layOut(all, as: pins.restore(all.map(\.entry)), holdingBack: held ? flown : [])
        Log.write("[live-ink] put \(back.count) pins back unsent")
        // One that is up is for a newer box, and would dim them.
        veil.lift(because: "a send was taken back")
        showMarks()
        showReturn()
        closeEmpty(fade: 0)
        awaitingField = Set(back.map(\.entry.id))
        keepEscapeAfterRelease()
        return back.filter { flown.contains($0.entry.id) }
    }

    /// Draws `gone`, unsent again as `entries`, where they were on their windows, or on the screen when their window is gone.
    /// Those in `heldBack` stay out of sight until `showPutBack`, and the others draw themselves on. Answers them as they are now.
    func layOut(_ gone: [SentPin], as entries: [LivePins.Entry], holdingBack heldBack: Set<Mark.ID> = []) -> [SentPin] {
        let among = inking.isEmpty ? activeSurfaces() : inking
        return zip(gone, entries).map { pin, entry in
            var pin = pin
            pin.entry = entry
            pin.mark.livePin?.number = entry.number
            _ = asks.reduce(.drew(entry.id))
            if heldBack.contains(entry.id) { flyingBack.insert(entry.id) } else { drawingOn.insert(entry.id) }
            if let target = pin.window.flatMap(windows.existing(id:)) {
                pin.mark = LiveWindows.translated(pin.mark, by: CGVector(dx: target.frame.minX - pin.origin.x, dy: target.frame.minY - pin.origin.y))
                pin.origin = target.frame.origin
                windows.pin(pin.mark, to: target)
            } else if let home = home(of: pin.mark, among: among) {
                if pin.window != nil { boxes.stranded.insert(entry.id) }
                pin.window = nil
                add(pin.mark, on: home, among: among, markStyle: Settings.shared.data.ui.markStyle)
            }
            return pin
        }
    }

    /// The field opens on the pins put back, unless the person went elsewhere meanwhile. It waits until they have landed in
    /// sight, since showing it takes long enough to drop a frame of their flight, and until the stack and the annotator are
    /// gone. The main run loop asks before each wait, as it does `holdEscape`.
    func openFieldOnPutBack() {
        guard !awaitingField.isEmpty else { return }
        let personWentElsewhere = escapeAfterRelease == nil
        guard !personWentElsewhere, fieldMayOpen || !mayInk() else { return awaitingField = [] }
        let waiting = waitingPins
        let maySee = pins.unsent.contains { awaitingField.contains($0.id) && !waiting.contains($0.id) }
        guard mayInk(), flyingBack.isDisjoint(with: awaitingField), maySee else { return }
        windows.lookForCovered()
        guard pins.openRestored(awaitingField, waiting: waitingPins) else { return }
        awaitingField = []
        stopListening()
        showNote()
        Log.write("[live-ink] note reopened pins=\(pins.unsent.count)")
    }

    func showPutBack(_ ids: Set<Mark.ID>) {
        flyingBack.subtract(ids)
        for layer in pinLayers { ids.forEach(layer.reveal) }
    }
}
