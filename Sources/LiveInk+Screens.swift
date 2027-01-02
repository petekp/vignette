import AppKit

// MARK: Spaces and screens

extension LiveInk {
    /// The surfaces on the Space the person sees. A surface on another Space keeps its marks out of sight.
    var surfacesInSight: [Surface] { surfaces.filter(\.overlay.isOnActiveSpace) }

    /// The active Space's surface on every screen, made for the screens that have none there yet.
    func activeSurfaces() -> [Surface] {
        NSScreen.screens.compactMap { screen in
            guard let display = Self.display(of: screen) else { return nil }
            if let surface = surfaces.first(where: { $0.overlay.display == display && $0.overlay.isOnActiveSpace }) { return surface }
            let overlay = LiveInkOverlay(screen: screen, display: display)
            let surface = Surface(overlay)
            overlay.onInput = { [weak self] input in self?.pointerActed(input) }
            surfaces.append(surface)
            return surface
        }
    }

    /// Inking stops, since its surfaces are on the Space just left.
    func spaceChanged() {
        veil.lift(because: "the Space changed")
        guard isInking else { return }
        cutInkingShort(because: "the Space changed")
    }

    /// Inking ends with no release to come, so listening, which a release would end, ends too.
    func cutInkingShort(because reason: String) {
        // A note by the pointer waits for the release; with none coming, it has no pin to stay with.
        if noteHangsAtPointer { closeNote() }
        stopListening()
        stopInking(because: reason)
    }

    /// Each surface covers its screen again; one whose screen is gone closes.
    func screensChanged() {
        let screens = Dictionary(NSScreen.screens.compactMap { screen in Self.display(of: screen).map { ($0, screen) } },
                                 uniquingKeysWith: { first, _ in first })
        // The Dock changing size posts this too, and leaves every screen where it was: inking goes on.
        if isInking, inking.contains(where: { screens[$0.overlay.display]?.frame != $0.overlay.frame }) {
            cutInkingShort(because: "the screens changed")
        }
        veil.screensChanged(to: screens.mapValues(\.frame))
        var dropped: [Mark.ID: Mark] = [:]
        for surface in surfaces {
            if let screen = screens[surface.overlay.display] {
                surface.overlay.fit(to: screen)
            } else {
                if surface.overlay.marks.holdsNote, noteHangsAtPointer { closeNote() }
                for mark in surface.marks { dropped[mark.id] = mark }
                surface.marks = []
            }
        }
        // A mark that reaches onto a screen still here stays, with its part in the asks.
        let here = Set(marks.map(\.id))
        let offScreen = dropped.values.filter { !here.contains($0.id) }
        let gone = Set(offScreen.map(\.id)).subtracting(keepOnScreen(offScreen, asWindowClosed: false))
        if !gone.isEmpty { run(asks.reduce(.removed(gone))); pinsLeft(gone) }
        bringOntoScreens()
        closeEmpty(fade: 0)
        showMarks()
    }

    /// Marks that went with their window, given where they stood on the screen.
    func windowClosed(on marks: [Mark]) {
        let kept = keepOnScreen(marks, asWindowClosed: true)
        if !kept.isEmpty {
            let taken = pins.forgetTaken(by: kept)
            if !taken.isEmpty { run(asks.reduce(.removed(taken))) }
            closeEmpty(fade: 0)
        }
        let gone = Set(marks.map(\.id)).subtracting(kept)
        guard !gone.isEmpty else { return }
        run(asks.reduce(.windowGone(gone)))
        pinsLeft(gone)
        showMarks()
    }

    /// The pins `LivePins.staying` keeps stay where they stood when their window closes, or on the nearest screen
    /// when their display goes, where the person can see them, and the field keeps the keys. Answers which stayed.
    private func keepOnScreen(_ marks: [Mark], asWindowClosed: Bool) -> Set<Mark.ID> {
        keepWords()
        let owed = pinsOwedWords, chosen = waiting.coming.map { [$0.pin] } ?? []
        let staying = pins.staying(of: Set(marks.map(\.id)), asking: asks.askingFirst, owed: owed.union(chosen))
        guard !staying.isEmpty else { return [] }
        boxes.stranded.formUnion(staying)
        keptForWords.formUnion(staying.intersection(owed).filter { $0 != pins.open })
        var moved = false
        let hadKeys = note?.hasKeys == true
        let among = inking.isEmpty ? activeSurfaces() : inking
        for mark in marks where staying.contains(mark.id) {
            let offset = offsetIntoSight(of: mark)
            if offset != .zero { moved = true }
            let mark = LiveWindows.translated(mark, by: offset)
            if var place = notePlace, place.anchor == mark.id {
                // The field's place was taken before its window or its box moved, and a field that is hidden has none on the screen.
                let fieldStays = offset == .zero && windows.atEdge != mark.id
                place = (fieldStays ? note?.shownPlace : nil) ?? firstPlace(beside: mark) ?? place
                place.anchor = mark.id
                notePlace = place
            }
            if let home = home(of: mark, among: among) { add(mark, on: home, among: among, markStyle: Settings.shared.data.ui.markStyle) }
        }
        staying.forEach(stayWhereMoved)
        if moved, !asWindowClosed { dropPrepared() } else { keepLastPicture(under: staying) }
        showMarks()
        hangNote(takingKeys: hadKeys)
        if hadKeys { note?.takeKeys() }
        Log.write("[live-ink] kept \(staying.count) pins on the screen")
        return staying
    }

    /// A mark on no window that a smaller screen left with no part on any screen moves the least way
    /// back into the part of a screen the person sees, as macOS moves a window.
    func bringOntoScreens() {
        let frames = StateReport.screenFrames
        var moves: [Mark.ID: CGVector] = [:]
        for surface in surfaces {
            for mark in surface.marks where moves[mark.id] == nil {
                guard let extent = Self.drawnExtent(of: mark, sizes: answerSizes), !frames.contains(where: { $0.intersects(extent) }) else { continue }
                moves[mark.id] = Self.offset(moving: extent, intoNearestOf: StateReport.visibleFrames)
            }
        }
        guard !moves.isEmpty else { return }
        dropPrepared()
        for surface in surfaces {
            surface.marks = surface.marks.map { mark in moves[mark.id].map { LiveWindows.translated(mark, by: $0) } ?? mark }
        }
        Log.write("[live-ink] moved \(moves.count) onto the screen")
    }

    /// A surface with no marks closes, unless it takes presses, holds the note or still draws a pin it is
    /// handing off, so an idle live ink puts no full-screen window over every app.
    func closeEmpty(fade: TimeInterval) {
        let empty = surfaces.filter { surface in
            surface.marks.isEmpty && !inking.contains { $0 === surface } && !surface.overlay.marks.holdsNote
                && !surface.overlay.marks.isHandingOff
        }
        empty.forEach { $0.overlay.close(after: fade) }
        surfaces.removeAll { surface in empty.contains { $0 === surface } }
    }

    /// Adds `mark` to `surface`, and to each other one of `among` whose screen it draws on: its stroke,
    /// its arrowhead, its edge and its shadows, which reach less than `Mark.shadowSize` past the edge.
    func add(_ mark: Mark, on surface: Surface, among: [Surface], markStyle: MarkStyle) {
        let drawn = Self.shapeExtent(of: mark, markStyle: markStyle) ?? .null
        for other in among where other === surface || other.overlay.globalFrame.intersects(drawn) {
            other.marks.append(mark)
        }
    }
}
