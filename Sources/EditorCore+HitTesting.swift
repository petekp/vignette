import CoreGraphics
import Foundation

extension EditorCore {
    /// The selection's handles and dots, the hover, and the brush, as the view draws them and as
    /// `target(at:)` tests them.
    var overlay: Overlay {
        let chosen = drawing.marks.filter { selection.contains($0.id) }
        var overlay = Overlay(selected: chosen.map(\.id))
        if case .mark(let id)? = hover, id != typing?.id { overlay.hovered = id }
        if chosen.count > 1 {
            overlay.frame = geometry.selectionFrame(of: chosen)
        } else if let only = chosen.first {
            // The handles sit on the frame's corners, outside the mark's ink with the outline.
            switch only.geometry {
            case .rectangle(let frame), .ellipse(let frame):
                let outline = geometry.selectionFrame(of: [only]) ?? frame
                overlay.frame = outline
                overlay.handles = geometry.handles(around: outline, of: only.id, markSize: frame.size)
            case .text(let text):
                let box = geometry.layout(text, of: only).box
                let outline = geometry.selectionFrame(of: [only]) ?? box
                overlay.frame = outline
                if typing?.id != only.id { overlay.handles = geometry.handles(around: outline, of: only.id, markSize: box.size) }
            case .arrow:
                break
            }
        }
        overlay.handles += areaPinHandles
        if chosen.count == 1, let mark = chosen.first, case .arrow(let arrow) = mark.geometry {
            for (kind, center) in geometry.dotCenters(of: arrow) {
                overlay.dots.append(Dot(mark: mark.id, kind: kind, center: center, radius: geometry.screen(metrics.dotRadius),
                                        hitRadius: geometry.screen(metrics.dotHitRadius), hovered: hover == .dot(mark.id, kind)))
            }
        }
        if let gesture, gesture.phase == .brushing {
            let a = gesture.press.location, b = gesture.pointer
            overlay.brush = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
        }
        if let gesture, gesture.phase == .wrapping {
            let span = wrapSpan(gesture), size = metrics.newTextSize
            let top = geometry.textOrigin(at: geometry.inside(gesture.press.location), size: size).y
            overlay.wrap = CGRect(x: span.minX, y: top, width: span.width, height: geometry.tagHeight(size: size))
        }
        return overlay
    }

    /// The part of the image a Text tool drag spans across, from the press to the pointer.
    func wrapSpan(_ gesture: Gesture) -> (minX: CGFloat, width: CGFloat) {
        let width = geometry.image.width
        let left = min(max(min(gesture.press.location.x, gesture.pointer.x), 0), width)
        let right = min(max(max(gesture.press.location.x, gesture.pointer.x), 0), width)
        return (left, right - left)
    }

    /// What a press at `point` acts on: a handle or dot of the selection first, with end dots before
    /// middle ones, then the comment offer, then a pin or a mark by the hit rules, or nil for empty space.
    func target(at point: CGPoint) -> Target? {
        let overlay = self.overlay
        let dots = overlay.dots.filter { $0.kind != .middle } + overlay.dots.filter { $0.kind == .middle }
        if let dot = dots.first(where: { hypot(point.x - $0.center.x, point.y - $0.center.y) <= $0.hitRadius }) {
            return .dot(dot.mark, dot.kind)
        }
        if let handle = overlay.handles.first(where: { $0.hitArea.encloses(point) }) {
            return .handle(handle.mark, handle.position)
        }
        if let offer = commentOffer, offer.hitArea.encloses(point) { return .commentOffer(offer.box) }
        if let pin = pinTarget(at: point) { return pin }
        return markHit(at: point).map(Target.mark)
    }

    /// The mark a point hits. The closest stroke wins; a text's box beats every stroke under it and
    /// loses to a stroke over it; the inside of a selected rectangle or ellipse counts in Select,
    /// after any stroke.
    private func markHit(at point: CGPoint) -> Mark.ID? {
        var closest: (id: Mark.ID, distance: CGFloat)?
        var inside: Mark.ID?
        for mark in drawing.marks.reversed() {
            switch geometry.hit(mark, at: point, insideCounts: tool == .select && selection.contains(mark.id)) {
            case .stroke(let distance)?:
                if closest.map({ distance < $0.distance }) ?? true { closest = (mark.id, distance) }
            case .box?:
                return closest?.id ?? mark.id
            case .inside?:
                if inside == nil { inside = mark.id }
            case nil:
                break
            }
        }
        return closest?.id ?? inside
    }
}
