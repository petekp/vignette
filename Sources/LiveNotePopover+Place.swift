import AppKit

/// Where the note is on the screen: its words, and where it hangs by the pointer before any ink.
extension LiveNotePopover {
    /// The words, in global top-left points: where the drawn note's tag goes once they are asked.
    var tagFrame: CGRect? {
        guard let window = content.window else { return nil }
        return StateReport.flipped(window.convertToScreen(content.convert(content.wordsFrame, to: nil)))
    }

    /// Where it hangs now, with its body where AppKit put it, in global top-left points.
    var shownPlace: PopoverPlace? {
        guard let body = globalFrame else { return nil }
        var shown = place
        shown.at = hanging.hungFrom ?? place.at
        shown.edge = hanging.side ?? place.edge
        shown.body = body
        return shown
    }

    /// Keeps it on the screen after its pin moved with a window (`HangingPopover.keepOnScreen`).
    func keepOnScreen(clearOf obstacles: @escaping () -> [CGRect]) {
        guard !closing else { return }
        hanging.keepOnScreen(clearOf: obstacles)
    }

    /// Out of sight while a window of its pin's app lies over it (`HangingPopover.hide`), unless the person is using it:
    /// it has the keys, its menu is open, or it takes down what they say.
    func hide(under frames: [CGRect], keepingHidden: Bool, now: CFTimeInterval) {
        guard !closing else { return }
        hanging.hide(under: frames, inUse: hasKeys || menuOpen || voice != nil, keepingHidden: keepingHidden, now: now)
    }

    /// Where a note of `size` hangs by the pointer at `pointer`, on `screen`'s visible frame, all in
    /// global top-left points: from a square round the pointer, `clearance` from it to
    /// each side, to the right first, then the left, below and above, on the first side where it fits.
    /// A side in `kept` comes first, so a note that moves keeps its side while it fits.
    nonisolated static func pointerPlace(_ size: CGSize, at pointer: CGPoint, clearance: CGFloat, screen: CGRect,
                             keeping kept: PopoverPlace.Edge? = nil) -> PopoverPlace {
        let reach = max(clearance, 1)
        let at = CGRect(x: pointer.x - reach, y: pointer.y - reach, width: reach * 2, height: reach * 2)
        let room = screen.insetBy(dx: PopoverPlace.windowMargin, dy: PopoverPlace.windowMargin)
        let sides = (kept.map { [$0] } ?? []) + [PopoverPlace.Edge.right, .left, .below, .above]
        let places = sides.map { edge in
            PopoverPlace(anchor: nil, at: at, edge: edge, body: PopoverPlace.body(size, hungFrom: at, edge: edge, on: screen),
                         foot: .zero, screen: screen)
        }
        return places.first { room.contains($0.body) } ?? places[0]
    }

    /// The pointer a note by the pointer was placed at by `pointerPlace`.
    nonisolated static func pointer(hungFrom place: PopoverPlace) -> CGPoint {
        CGPoint(x: place.at.midX, y: place.at.midY)
    }

    /// Whether `pointer` has come within half of `clearance` of a note whose body is `body`, so the
    /// note moves out of its way.
    nonisolated static func pointer(_ pointer: CGPoint, crowds body: CGRect, clearance: CGFloat) -> Bool {
        body.insetBy(dx: -clearance / 2, dy: -clearance / 2).contains(pointer)
    }
}
