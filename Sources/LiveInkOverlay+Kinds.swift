import CoreGraphics

extension LiveInkOverlay {
    /// What the pointer did while inking, in global top-left points: from the overlay's own events, or
    /// from `LiveInkTap`, which takes them before the window server delivers them.
    enum Input {
        case pressed(CGPoint)
        case dragged(CGPoint)
        case released(CGPoint)
        case moved(CGPoint)
    }
}

extension LiveMarksLayer {
    /// How marks leave: done, when the session's turn ended, which turns them green with a check; or
    /// dismissed, which undraws them.
    enum Finish {
        case done, dismissed
    }
}
