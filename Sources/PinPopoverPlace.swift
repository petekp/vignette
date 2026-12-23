import AppKit

/// Where the popover by a pin hangs, in the coordinates of the editor's flipped view. It opens to the
/// right of the teardrop. A point pin with no room there has it on the left. An area pin has it under
/// the area, or over it when there is no room under it, from the teardrop's column, so the area stays
/// in view: left to itself, `NSPopover` flips to the left and covers the area.
///
/// `NSPopover` centres itself on its arrow and slides off that centre only at the screen's edge. So
/// beside the stack, where a popover centred on the teardrop would reach the column, the arrow moves
/// instead: to the nearest place to the teardrop that leaves the popover beside the column.
struct PinPopoverPlace: Equatable {
    /// The side of its pin the popover is on, chosen as it opens and kept while it is open.
    enum Side: CaseIterable {
        case right, left, under, over
        /// Left of the area, whichever corner of it the teardrop is on.
        case leftOfArea

        var edge: NSRectEdge {
            switch self {
            case .right: .maxX
            case .left, .leftOfArea: .minX
            case .under: .maxY
            case .over: .minY
            }
        }

        /// Where the arrow's tip is for a popover hung from `rect` on this side.
        func tip(of rect: CGRect) -> CGPoint {
            switch self {
            case .right: CGPoint(x: rect.maxX, y: rect.midY)
            case .left, .leftOfArea: CGPoint(x: rect.minX, y: rect.midY)
            case .under: CGPoint(x: rect.midX, y: rect.maxY)
            case .over: CGPoint(x: rect.midX, y: rect.minY)
            }
        }
    }

    let side: Side
    let rect: CGRect
    var edge: NSRectEdge { side.edge }

    /// The place on `side` for a popover of `size`. With the stack beside the editor, `room` is the
    /// screen beside its column, and the popover stays inside it. With none, AppKit keeps the popover
    /// on the screen.
    init(_ side: Side, teardrop: CGRect, area: CGRect?, size: CGSize, room: CGRect?) {
        self.side = side
        let pin = area.map(teardrop.union) ?? teardrop, reach = Self.reach(size)
        switch side {
        case .right:
            let tip = room.map { min(teardrop.maxX, ($0.maxX - reach.width).rounded(.down)) } ?? teardrop.maxX
            rect = teardrop.offsetBy(dx: tip - teardrop.maxX, dy: 0)
        case .left, .leftOfArea:
            let from = side == .left ? teardrop : pin
            let tip = room.map { min(max(from.minX, ($0.minX + reach.width).rounded(.up)), $0.maxX) } ?? from.minX
            let middle = side == .left ? teardrop.midY : area.map { min(max(teardrop.midY, $0.minY), $0.maxY) } ?? teardrop.midY
            rect = CGRect(x: tip, y: middle - teardrop.height / 2, width: teardrop.width, height: teardrop.height)
        case .under, .over:
            let middle = room.map { min(teardrop.midX, ($0.maxX - reach.width / 2).rounded(.down)) } ?? teardrop.midX
            var top = pin.minY, bottom = pin.maxY
            if let room, side == .under {
                bottom = min(bottom, (room.maxY - reach.height).rounded(.down))
                top = min(top, bottom - teardrop.height)
            } else if let room {
                top = max(top, (room.minY + reach.height).rounded(.up))
                bottom = max(bottom, top + teardrop.height)
            }
            rect = CGRect(x: middle - teardrop.width / 2, y: top, width: teardrop.width, height: bottom - top)
        }
    }

    /// The side a popover of `size` opens on. `roomOnRight` is whether the screen has room right of
    /// the teardrop, which decides alone with no stack beside the editor (`room` nil).
    static func side(teardrop: CGRect, area: CGRect?, size: CGSize, room: CGRect?, roomOnRight: Bool) -> Side {
        guard let room else { return area == nil || roomOnRight ? .right : .under }
        let reach = reach(size)
        if teardrop.maxX + reach.width <= room.maxX { return .right }
        guard let area else { return .left }
        let pin = teardrop.union(area)
        var clear: [Side] = []
        if pin.maxY + reach.height <= room.maxY { clear.append(.under) }
        if pin.minY - reach.height >= room.minY { clear.append(.over) }
        let centredOnTeardropFits = teardrop.midX + reach.width / 2 <= room.maxX
        if centredOnTeardropFits, let first = clear.first { return first }
        if pin.minX - reach.width >= room.minX { clear.append(.leftOfArea) }
        func distance(_ side: Side) -> CGFloat {
            PinPopoverPlace(side, teardrop: teardrop, area: area, size: size, room: room).distance(to: teardrop)
        }
        return clear.min { distance($0) < distance($1) } ?? .left
    }

    /// Where the arrow's tip is.
    var tip: CGPoint { side.tip(of: rect) }

    private func distance(to teardrop: CGRect) -> CGFloat {
        hypot(max(teardrop.minX - tip.x, 0, tip.x - teardrop.maxX), max(teardrop.minY - tip.y, 0, tip.y - teardrop.maxY))
    }

    /// How far from its arrow's tip a popover of `size` reaches on screen, and how wide and tall it is
    /// there: with its arrow or its shadow on every side, all of which `NSPopover` keeps on the screen.
    static func reach(_ size: CGSize) -> CGSize {
        CGSize(width: size.width + 2 * PopoverPlace.windowMargin, height: size.height + 2 * PopoverPlace.windowMargin)
    }
}
