import CoreGraphics

extension LiveInk {
    /// The least offset that puts `rect` inside `frame`, or its top-left corner at `frame`'s on a side
    /// where it is the larger.
    static func offset(moving rect: CGRect, into frame: CGRect) -> CGVector {
        func shift(_ min: CGFloat, _ max: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat {
            Mark.shiftInside(from: min - low, to: max - low, within: high - low) ?? low - min
        }
        return CGVector(dx: shift(rect.minX, rect.maxX, frame.minX, frame.maxX), dy: shift(rect.minY, rect.maxY, frame.minY, frame.maxY))
    }

    /// The least offset that puts `rect` inside one of `frames`.
    static func offset(moving rect: CGRect, intoNearestOf frames: [CGRect]) -> CGVector {
        frames.map { offset(moving: rect, into: $0) }.min { hypot($0.dx, $0.dy) < hypot($1.dx, $1.dy) } ?? .zero
    }

    /// The least offset that puts `mark`, on no window, clear of the menu bar, the Dock and the screens' edges, which is none
    /// when the person can see some of it already.
    func offsetIntoSight(of mark: Mark) -> CGVector {
        let extent = Self.drawnExtent(of: mark, sizes: answerSizes) ?? .zero, frames = StateReport.visibleFrames
        let parts = mark.livePin.map { LiveWindows.parts(of: $0, Settings.shared.data.ui.markStyle.pin) } ?? [extent]
        let isInSight = parts.contains { LiveWindows.isSeen($0, past: [], on: frames) }
        return isInSight ? .zero : Self.offset(moving: extent, intoNearestOf: frames)
    }
}
