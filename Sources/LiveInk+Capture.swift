import AppKit

// MARK: The capture made as a pin is placed

extension LiveInk {
    /// The person's own marks on screen now, by number, but for the area being drawn and the unsent pins another
    /// window covers: a failure's note is in their colour, but Vignette's.
    var ink: [Mark] {
        let waiting = waitingPins
        return asks.ink(among: shownMarks).filter { $0.id != press?.id && !waiting.contains($0.id) }
    }

    /// The person's marks no ask has been about yet, by number.
    var newInk: [Mark] { asks.newInk(among: ink) }

    /// A packet, being captured or done, and what it was captured of. With one made as a pin is placed, the ask
    /// need not capture again.
    struct Prepared {
        var of: LiveCapturedInk
        let plan: LivePacket.Plan
        var packet: Task<LivePacket, Error>
        var glance: Task<LivePacket.Glance?, Never>?
        /// The newest packet of these pins on these windows that is done, for one that cannot be taken.
        let done: Done

        @MainActor
        init(of: LiveCapturedInk, plan: LivePacket.Plan, packet: Task<LivePacket, Error>, glance: Task<LivePacket.Glance?, Never>? = nil,
             done before: LivePacket? = nil) {
            let done = Done(before)
            (self.of, self.plan, self.packet, self.glance, self.done) = (of, plan, packet, glance, done)
            Task { if let packet = try? await packet.value { done.packet = packet } }
        }

        @MainActor
        final class Done {
            fileprivate(set) var packet: LivePacket?
            init(_ packet: LivePacket?) { self.packet = packet }
        }
    }

    /// How long the menus open under a new pin wait for their picture before they are closed.
    static let revealLimit: TimeInterval = 0.8

    /// Starts capturing the window under the pins as one is placed, so the ask
    /// need not wait for a capture and shows the menus open now (`showingMenu`). The glance at the window comes
    /// long before the packet.
    func prefetch(at point: CGPoint, showingMenu: Bool = false) {
        let person = ink
        let new = newInk
        let plan = picturePlan(for: new), windows = windowFrames(of: person)
        let earlier = prepared.flatMap { $0.of.canStandIn(for: person, windows: windows) && $0.plan == plan ? $0.done.packet : nil }
        // Text is read one picture at a time, so one still being read would hold this one up, and Return with it.
        dropPrepared()
        let inkWindows = inkWindows(of: person)
        let ui = Settings.shared.data.ui
        let (glances, glanced) = AsyncStream<LivePacket.Glance>.makeStream()
        let packet = Task { @MainActor in
            defer { glanced.finish() }
            do {
                let taken = try await LivePacket.build(plan, at: point, ink: person, inkWindows: inkWindows, style: ui.textStyle,
                                                       markStyle: ui.markStyle, glanced: { glanced.yield($0) })
                if earlier == nil || taken.shows(plan) { return taken }
            } catch where earlier == nil || Task.isCancelled { throw error } catch {}
            // The window closed before it was captured again.
            guard let earlier else { throw CancellationError() }
            return try await earlier.redrawn(with: person, style: ui.textStyle, markStyle: ui.markStyle)
        }
        let glance = Task { @MainActor () -> LivePacket.Glance? in
            for await glance in glances { return glance }
            return nil
        }
        let captured = LiveCapturedInk(ink: person, new: Set(new.map(\.id)), windows: windows, showsMenu: showingMenu)
        prepared = Prepared(of: captured, plan: plan, packet: packet, glance: glance, done: earlier)
    }

    /// The pins stayed where they were as their window closed, so its picture is the last of it.
    func keepLastPicture(under ids: Set<Mark.ID>) {
        prepared?.of.windowClosed(under: ids)
        for id in captures.keys { captures[id]?.of.windowClosed(under: ids) }
        if isOfPinsNow(prepared) { redrawLastPicture() } else { takeBackPicture() }
    }

    /// The pins an ask gave back are asked about again with its picture.
    func takeBackPicture() {
        guard !newInk.isEmpty, let latest = captures.keys.filter({ isOfPinsNow(captures[$0]) }).max() else { return }
        dropPrepared()
        prepared = captures.removeValue(forKey: latest)
        // A window still open may show something else by now: with no glance, opening the field captures it again.
        if prepared?.of.isLastPicture == false { prepared?.glance = nil } else { redrawLastPicture() }
    }

    private func isOfPinsNow(_ capture: Prepared?) -> Bool {
        capture?.of.isOf(Set(ink.map(\.id)), fresh: Set(newInk.map(\.id))) == true
    }

    /// Lets go of the capture, and stops its reading, which others wait for.
    func dropPrepared() {
        keepPictures()
        prepared?.packet.cancel()
        prepared = nil
    }

    /// The capture is about to go. It stays the picture of each unsent pin whose place it shows.
    private func keepPictures() {
        guard let prepared, let packet = prepared.done.packet else { return }
        let kept = Prepared(of: prepared.of, plan: prepared.plan, packet: Task { packet }, done: packet)
        for entry in pins.unsent where shows(prepared, placeOf: entry.id) { waiting.pictures[entry.id] = kept }
    }

    /// Lets go of a pin's kept picture once the pin is not the person's to send, or a newer picture shows its place. The main
    /// run loop asks before each wait.
    func letGoOfPictures() {
        guard !waiting.pictures.isEmpty else { return }
        let unsent = Set(pins.unsent.map(\.id)), newest = prepared.flatMap { $0.done.packet == nil ? nil : $0 }
        waiting.pictures = waiting.pictures.filter { id, _ in unsent.contains(id) && newest.map { shows($0, placeOf: id) } != true }
    }

    private func shows(_ capture: Prepared, placeOf id: Mark.ID) -> Bool {
        windows.window(of: id).map { capture.of.showsPlace(of: id, on: $0) } == true
    }

    /// The picture made before this ask that it takes, if one will do, and where the marks are in it. `fresh` are the pins no ask has been about.
    func pictureMade(of asking: [Mark], fresh: Set<Mark.ID>) -> (ink: [Mark], prepared: Prepared)? {
        keepPictures()
        return lastPictureOfPlace(of: asking, fresh: fresh) ?? prepared.flatMap { prepared in
            prepared.of.marks(for: asking, fresh: fresh, windows: windowFrames(of: asking)).map { ($0, prepared) }
        }
    }

    /// The last picture that shows the place of one of these pins, when its window no longer reaches that place.
    private func lastPictureOfPlace(of asking: [Mark], fresh: Set<Mark.ID>) -> (ink: [Mark], prepared: Prepared)? {
        guard let id = fresh.first(where: { windows.edgePast($0) == .window }), let (mark, window) = windows.placed(id), let place = mark.livePin?.place,
              var last = [prepared, waiting.pictures[id]].compactMap({ $0 }).first(where: { shows($0, placeOf: id) }) else { return nil }
        // The person may have moved it since.
        last.move(id, to: place, on: window.id)
        guard shows(last, placeOf: id), let of = last.of.asLastPicture(of: asking, fresh: fresh) else { return nil }
        var picture = Prepared(of: of, plan: last.plan, packet: last.packet, done: last.done.packet)
        picture.redraw()
        Log.write("[live-ink] the picture is the last one that shows the place of pin \(mark.livePin?.number ?? 0)")
        return (of.ink, picture)
    }

    func windowFrames(of marks: [Mark]) -> [CGWindowID: CGRect] {
        Dictionary(uniqueKeysWithValues: Set(inkWindows(of: marks).values).compactMap { id in windows.target(id: id).map { (id, $0.frame) } })
    }

    /// Tells `panel` about the window its pin, `mark`, is on, from the glance the pin's capture took.
    func learnWindow(under mark: Mark, for panel: LiveNotePopover) {
        let hasGlance = prepared?.glance != nil || prepared?.of.isLastPicture == true
        if !isOfPinsNow(prepared) || !hasGlance {
            prefetch(at: mark.livePin?.tip ?? LiveWindows.point(of: mark))
        }
        guard let glance = prepared?.glance else { return }
        Task { @MainActor [weak self, weak panel] in
            guard let glance = await glance.value, let self, let panel, self.note === panel, self.notePlace?.anchor == mark.id else { return }
            self.learn(glance.page, for: panel, on: mark.id)
        }
    }
}
