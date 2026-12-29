import CoreGraphics

/// How high a marker or an outline is over what it lies on, in points of the marker's own size. Its shadow falls farther
/// from it, and softer, the higher it is, and its light spreads (`InkGlass.h`).
enum PinHeight {
    /// How much higher a marker is under the pointer, selected or open, and how much more while a hand moves it.
    static let raised: CGFloat = 8, held: CGFloat = 12

    /// A marker whose `PinStyle.elevation` is `elevation`. One whose light is `out` nearly touches the page, and a resolved
    /// one is half as high. `raised` and `held` are how far it is on those ways up, `held` a little past 1 as its spring
    /// passes its target.
    static func marker(_ elevation: CGFloat, resolved: Bool = false, out: CGFloat = 0, raised: CGFloat = 0, held: CGFloat = 0) -> CGFloat {
        let atRest: CGFloat = resolved ? 0.5 : 1
        return max(elevation * (atRest + (0.15 - atRest) * out) + raised * Self.raised + held * Self.held, 0)
    }

    static func outline(_ elevation: CGFloat) -> CGFloat { elevation * 0.2 }

    /// The square on an area's corner, which lies on the outline.
    static func handle(_ elevation: CGFloat) -> CGFloat { outline(elevation) + 1 }

    /// The share of its size a marker has at `height`. It comes nearer to the eye as it rises.
    static func size(at height: CGFloat, elevation: CGFloat) -> CGFloat { 1 + 0.004 * max(height - elevation, 0) }

    /// The heights a gel makes room for: an outline and its corners, a marker at rest, a raised one, and one in the hand.
    static func rooms(_ elevation: CGFloat) -> [CGFloat] { [handle(elevation), elevation, elevation + raised, elevation + raised + held] }
}
