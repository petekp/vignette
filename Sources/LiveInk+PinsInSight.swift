import AppKit

// MARK: The pins in sight

extension LiveInk {
    /// The unsent pins out of sight: on a minimized window, on another Space, or under another window. The one the
    /// person is typing on is in sight as long as its field is, whatever covers its marker.
    var waitingPins: Set<Mark.ID> {
        guard !pins.unsent.isEmpty else { return [] }
        let unsent = Set(pins.unsent.map(\.id))
        var covered = windows.covered
        if let open = pins.open, note?.hasKeys == true { covered.remove(open) }
        return unsent.subtracting(marksInSight).union(covered.intersection(unsent))
    }

    /// The unsent pins that use no number: those out of sight, but for the ones about to show again.
    var pinsAway: Set<Mark.ID> { waitingPins.subtracting(windows.landing) }

    /// Pins that come back in sight take a new number when another one has theirs by then, and the field's button
    /// counts the pins in sight. The main run loop asks before each wait, whatever hid or showed them. During a press
    /// it waits, since the pin being drawn keeps its number.
    func followPinsInSight() {
        guard press == nil else { return }
        let away = pinsAway
        guard away != pinsAwayBefore else { return }
        let changed = pins.comeBack(pinsAwayBefore.subtracting(away), waiting: away)
        pinsAwayBefore = away
        for entry in changed {
            for surface in surfaces {
                for index in surface.marks.indices where surface.marks[index].id == entry.id { surface.marks[index].livePin?.number = entry.number }
            }
            windows.changeMark(entry.id) { $0.livePin?.number = entry.number }
        }
        if !changed.isEmpty {
            showMarks()
            Log.write("[live-ink] \(changed.count) pins back in sight took new numbers")
        }
        showReturn()
    }

    /// `marks` with the person's pins by number, and the rest after them in the order given. The windows'
    /// marks come window by window, in no order.
    func inDrawnOrder(_ marks: [Mark]) -> [Mark] {
        let number = { (index: Int) in marks[index].livePin?.number ?? .max }
        return marks.indices.sorted { (number($0), $0) < (number($1), $1) }.map { marks[$0] }
    }
}
