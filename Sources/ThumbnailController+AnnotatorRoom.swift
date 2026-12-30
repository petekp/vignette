import AppKit
import SwiftUI

// MARK: The editor's room

extension ThumbnailController {
    func targetFrame(for card: Card) -> NSRect {
        layout.annotationFrame(for: card.pointSize, visibleFrame: annotatorRoom(for: card), pixelScale: screen.backingScaleFactor,
                               below: annotatorBelow()) { [annotatorAbove] in
            annotatorAbove(card.shot, $0)
        }
    }

    /// The rect the annotator fits and grows within. The recent stack keeps a strip of the screen
    /// on the right, so a wide image opens and zooms beside the cards instead of over them; a lone
    /// thumbnail leaves the panel when the annotator opens and reserves nothing. A card with a
    /// question keeps the decision rail's width instead, and the stack steps aside for it.
    func annotatorRoom(for card: Card) -> NSRect {
        let v = screen.visibleFrame
        if Agent.decision(of: card.shot.url) != nil {
            return NSRect(x: v.minX, y: v.minY, width: max(1, v.width - DecisionRailPanel.reservedWidth(ui)), height: v.height)
        }
        guard visible, model.isStack else { return v }
        return layout.annotatorRoom(visibleFrame: v)
    }

    /// What stands beside the editor on the screen, each as it is drawn now: the decision rail or the column,
    /// with the strip of screen it is in, or each thumbnail that is up without a stack.
    var framesBesideEditor: [NSRect] {
        let v = screen.visibleFrame
        func strip(from x: CGFloat) -> NSRect { NSRect(x: x, y: v.minY, width: max(0, v.maxX - x), height: v.height) }
        if let rail = decisionRailFrame?() { return [strip(from: rail.minX)] }
        guard visible, !steppedAside else { return [] }
        if model.isStack { return [strip(from: v.maxX - layout.margin - layout.columnWidth)] }
        return model.cards.filter { !model.outCards.contains($0.id) }.map(cardFrame(of:))
    }

    /// The screen a pin's hover card keeps to: left of the decision rail while a card
    /// with a question is open, otherwise beside the column as it is drawn now, each less the gap the
    /// annotator's frame keeps. Nil with neither beside the editor. Narrower than `annotatorRoom`,
    /// whose strip fits the column at its narrowest, while the frame leaves the column room to be wider.
    var roomBesideStack: NSRect? {
        let v = screen.visibleFrame
        if let rail = decisionRailFrame?() {
            return NSRect(x: v.minX, y: v.minY, width: max(1, rail.minX - ui.annotationToolbarGap - v.minX), height: v.height)
        }
        guard visible, model.isStack, !steppedAside else { return nil }
        return NSRect(x: v.minX, y: v.minY, width: max(1, v.width - layout.margin - layout.columnWidth - ui.annotationToolbarGap), height: v.height)
    }

    func annotatorRefitted(_ frame: NSRect) { annotationFrame = frame }

    /// The annotator's frame moved: a zoom step, or the fit it makes on its way out. The stack
    /// follows it straight rather than through a spring of its own, so the two move together and a
    /// frame that has grown never reaches a card that has not narrowed yet.
    func annotatorFrameMoved(_ frame: NSRect) {
        guard !steppedAside else { return }
        makeRoom(besides: frame, animated: false)
    }

    /// The stack's place beside the card `leaving` for the editor, or with nothing beside it once
    /// the editor lets go: narrowed beside the card's frame, or slid off the screen's edge for a
    /// card with a question, whose rail stands where the column was.
    func makeRoom(for leaving: Card?) {
        let decides = leaving.map { Agent.decision(of: $0.shot.url) != nil } ?? false
        stepAside(decides, keeping: leaving?.id)
        makeRoom(besides: decides ? nil : leaving.map { targetFrame(for: $0) }, animated: true)
    }

    /// Slides the column off the screen's edge, or back. The card that leaves for the editor keeps
    /// its slot, which is empty while it is out, so it flies from where it sits and home to it.
    private func stepAside(_ aside: Bool, keeping id: UUID?) {
        guard visible, model.isStack else {
            steppedAside = false
            return
        }
        guard aside != steppedAside else { return }
        steppedAside = aside
        outOfSightAt = CACurrentMediaTime() + outOfSightSeconds
        model.slidingOut = aside
        model.offscreen = aside ? Set(model.cards.map(\.id)).subtracting(id.map { [$0] } ?? []) : []
        Log.write("[stack] \(aside ? "stepped aside" : "came back") for a question")
    }

    /// How wide the stack is drawn: the widest that still clears the annotator's frame by the gap,
    /// down to `ui.stackMinScale`, and back to full width when nothing is beside it.
    private func makeRoom(besides frame: NSRect?, animated: Bool) {
        guard visible, model.isStack else { return }
        let wanted = frame.map { layout.widthScale(clearing: $0, visibleFrame: screen.visibleFrame) } ?? 1
        // In hundredths: a zoom moves the frame at every display refresh, and a step under two
        // points of a card's width is not worth laying the column out for. Rounded down, so the
        // gap the stack keeps is never smaller than the one asked for.
        let next = min(1, (wanted * 100).rounded(.down) / 100)
        guard abs(next - model.widthScale) > 0.0001 else { return }
        var transaction = Transaction(animation: animated ? Anim.spring(ui.relayoutDuration) : nil)
        transaction.disablesAnimations = !animated
        // Narrower cards are a shorter column; the panel keeps the height it has at rest. The
        // scroll follows the column's height, so the cards in view stay in view and the column
        // comes back to the same place when the stack widens again.
        let before = drawnContentHeight
        withTransaction(transaction) {
            model.widthScale = next
            let after = drawnContentHeight
            let followed = before > 0 ? model.scroll * after / before : model.scroll
            model.scroll = min(followed, max(0, after - model.viewport))
        }
        followSlots(over: animated ? ui.relayoutDuration : 0)
    }
}
