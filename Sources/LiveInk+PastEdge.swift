import AppKit

// MARK: A comment past an edge, while its field is open

/// The person chose a comment, or stopped the answer to one, whose place is past the edge of its window or of the screen. Its marker and its field are at the
/// nearest point they can see for as long as the field is open. Its place stays the same, and with it what the comment points
/// at, its picture and its steps of Undo.
extension LiveInk {
    /// How far outside the edge a marker starts when it comes in. It is out of sight there, however far its own place is.
    private static let comesInFrom: CGFloat = 60

    /// Shows comment `id` at the edge its place is past, and keeps it there until its field closes, the person moves it, or its
    /// window shows its own place again.
    func showAtEdge(_ id: Mark.ID) {
        guard let place = windows.placeAtEdge(of: id) else { return }
        windows.atEdge = id
        // It was out of sight, so what was left of its last motion is over.
        boxes.motions[id] = nil
        draw(id, at: place, from: Self.comesInFrom)
        if windows.edgePast(id) == .window { say("This spot is outside the window. Make the window larger to include it in the picture.") }
        Log.write("[live-ink] the comment is shown at the edge it is past")
    }

    /// The main run loop asks before each wait, so the marker goes along as its window moves or grows.
    func followEdge() {
        guard let id = windows.atEdge else { return }
        let isOpen = pins.open == id && pins.entry(id) != nil && !pins.isSent(id)
        if !isOpen { windows.atEdge = nil }
        draw(id, at: isOpen ? windows.placeAtEdge(of: id) : nil)
    }

    /// The person moved comment `id`, so what they gave it is its own place now.
    func stayWhereMoved(_ id: Mark.ID) { if windows.atEdge == id { windows.atEdge = nil } }

    /// Draws comment `id` at `place`, or with nil at its own. It goes there from where it is drawn now, or from no further than
    /// `most` away.
    private func draw(_ id: Mark.ID, at place: Pin.Place?, from most: CGFloat = .infinity) {
        guard let own = boxPin(id)?.pin.place, let before = windows.drawnPlace(of: id), before != place ?? own else { return }
        let way = LiveBoxSides(from: place ?? own, to: before)
        var motion = boxes.motions[id] ?? LiveBoxMotion()
        motion.isReduced = Settings.shared.motionScale == 0
        motion.jumped(by: way * min(1, most / way.largest))
        boxes.motions[id] = motion
        windows.draw(id, at: place)
        windows.lookForCovered()
        drawBox(id)
        stepBoxes()
    }

    /// Where comment `id`'s box is drawn, in the points of `boxPin`, once its motion is over.
    func boxPlace(_ id: Mark.ID) -> Pin.Place? { windows.drawnPlace(of: id) ?? boxPin(id)?.pin.place }

    /// `mark`, in global top-left points, where it is drawn.
    func drawn(_ mark: Mark) -> Mark { mark.id == windows.atEdge ? windows.drawnMark(mark.id) ?? mark : mark }

    /// The marks on screen now, each where it is drawn.
    var drawnMarks: [Mark] { shownMarks.map(drawn) }
}
