import CoreGraphics
import Foundation

/// A box just drawn with the Rectangle tool offers to become a comment: a small hollow teardrop just past
/// the corner square where its drag ended. A press on it, Shift or Option+Return, or VoiceOver's
/// "Make it a comment" turns the box into an area pin with the box's frame and that corner, with its
/// popover open (docs/editor/tools.md). The offer ends with the box's note wait (`noteMark`), at the next
/// press, key or toolbar press.
extension EditorCore {
    struct CommentOffer: Equatable {
        let box: Mark.ID
        /// The corner the drag ended at, where the pin's teardrop goes.
        let corner: Pin.Corner
        /// The teardrop's tip and orientation, in image px.
        let tip: CGPoint
        let orientation: PinTeardrop.Orientation
        /// The square of the teardrop at a pin's full size, which it grows to under the pointer, in image px.
        let whole: CGRect
        let hovered: Bool
        /// Where a press takes it, in image px: the small teardrop and the hit margin round it, or the
        /// whole teardrop while the pointer is on it. A corner handle wins where the two meet.
        let hitArea: CGRect
    }

    var commentOffer: CommentOffer? {
        guard let note = noteMark, let corner = note.corner, note.toolLetter.toolBefore == nil, selection == [note.id],
              let box = mark(note.id), case .rectangle = box.geometry, gesture == nil, typing == nil, composer == nil,
              drawing.pins.count < Pin.maxCount, let outline = geometry.selectionFrame(of: [box]) else { return nil }
        let image = geometry.image
        let square = corner.point(of: outline)
        // Past the corner square by the gap on each side, or back toward the box on a side where that leaves the picture.
        let away = geometry.screen(metrics.handleSize / 2 + markStyle.pin.offerGap)
        func past(_ at: CGFloat, outward: Bool, within length: CGFloat) -> CGFloat {
            let out = outward ? at + away : at - away
            return (0...length).contains(out) ? out : (outward ? at - away : at + away)
        }
        let tip = CGPoint(x: past(square.x, outward: corner.isRight, within: image.width),
                          y: past(square.y, outward: corner.isBottom, within: image.height))
        let side = pinSide
        let orientation = PinTeardrop.facing(tip: tip, side: side, edge: geometry.pt(markStyle.edgeWidth), in: drawing.pixels,
                                             area: outline, leftward: !corner.isRight)
        let hovered = hover == .commentOffer(box.id)
        let small = PinTeardrop.square(tip: tip, orientation: orientation, side: side * min(max(markStyle.pin.offerSize, 0), 1))
        let whole = PinTeardrop.square(tip: tip, orientation: orientation, side: side)
        let band = geometry.screen(metrics.hitMargin)
        return CommentOffer(box: box.id, corner: corner, tip: tip, orientation: orientation, whole: whole, hovered: hovered,
                            hitArea: hovered ? whole : small.insetBy(dx: -band, dy: -band))
    }

    /// The offer `input` takes: a press on it, Shift or Option+Return, or VoiceOver's action.
    func commentOfferTaken(by input: Input) -> CommentOffer? {
        guard let offer = commentOffer else { return nil }
        switch input {
        case .makeComment:
            return offer
        case .pointerPressed(let pointer, _):
            let pressesOffer = !pointer.modifiers.contains(.control) && target(at: pointer.location) == .commentOffer(offer.box)
            return pressesOffer ? offer : nil
        case .keyDown(.returnKey, let modifiers, isRepeat: false):
            let convertKey = !modifiers.isDisjoint(with: [.shift, .option]) && !modifiers.contains(.command)
            return convertKey ? offer : nil
        default:
            return nil
        }
    }

    /// The box becomes an area pin with its frame and the offer's corner, selected, with its popover
    /// open. Its first comment makes one "Convert to Comment" undo step; closing the popover with
    /// nothing posted puts the box back.
    mutating func makeComment(of offer: CommentOffer) {
        guard let index = index(of: offer.box), case .rectangle(let frame) = drawing.marks[index].geometry else { return }
        let box = PlacedMark(mark: drawing.marks[index], index: index)
        noteMark = nil
        edit = newEdit
        remove(offer.box)
        let pin = Pin(id: UUID(), number: 0, place: .area(frame, tip: offer.corner), comments: [])
        drawing.pins.append(pin)
        selection = [pin.id]
        composer = Composer(pin: pin.id, draft: "", box: box)
    }

    /// The open popover is on a box made a comment, with nothing posted yet.
    var convertsUnposted: Bool { composer?.box != nil }

    static var convertUndoTitle: String { "Undo \(StepName.convertToComment.title)" }
}
