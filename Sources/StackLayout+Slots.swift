import Foundation

extension StackLayout {
    /// How far past the view, in viewports, the column builds cards (`CardColumn`).
    static let reach: CGFloat = 1

    /// The cards, by index from the newest, whose slots meet `band` once each is drawn `lifts[index]`
    /// below its slot (none past the end of `lifts`): distances up from the column's bottom, as
    /// `cardSpan` measures them.
    func cards(meeting band: ClosedRange<CGFloat>, sizes: [NSSize], lifts: [CGFloat] = []) -> IndexSet {
        slots(meeting: band, visible: band, sizes: sizes, lifts: lifts).built
    }

    func slots(meeting band: ClosedRange<CGFloat>, visible: ClosedRange<CGFloat>, sizes: [NSSize], lifts: [CGFloat])
        -> (built: IndexSet, lowest: Int?) {
        var bottom: CGFloat = 0, met = IndexSet()
        var lowest: Int?
        for (index, size) in sizes.enumerated() {
            let lift = index < lifts.count ? lifts[index] : 0
            let top = bottom + size.height
            if lifts.isEmpty && bottom > band.upperBound { break }
            let span = (bottom - lift)...(top - lift)
            if span.overlaps(band) { met.insert(index) }
            if lowest == nil && span.overlaps(visible) { lowest = index }
            bottom = top + spacing
        }
        return (met, lowest)
    }

    func cardIndex(at point: NSPoint, sizes: [NSSize], panelFrame: NSRect, scroll: CGFloat, safeBottom: CGFloat) -> Int? {
        let right = panelFrame.maxX - inset
        var y = panelFrame.minY + inset + safeBottom - scroll
        for (index, size) in sizes.enumerated() {
            if point.y < y { break }
            let frame = NSRect(x: right - size.width, y: y, width: size.width, height: size.height)
            if frame.contains(point) { return index }
            y += size.height + spacing
        }
        return nil
    }
}
