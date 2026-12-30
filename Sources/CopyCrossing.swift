import Foundation

/// How strongly two copies of one marker show, one over the other in another window, as one takes over from the other. Two windows' commits
/// can reach the display a refresh apart, so no one refresh can swap them. In small steps, one that shows late is a step behind.
struct CopyCrossing: Equatable {
    static let steps = 12
    /// How opaque the marker is taken to be: between its number, which is opaque, its body, at about 0.8, and its glow, which is almost
    /// clear. Two copies at their whole strength would flash, brighter over a dark window and darker over a light one. Taken as clearer than this,
    /// the number and the rim dim midway over a dark window, and taken as more opaque, the body and the glow show twice.
    private static let density: Float = 0.88

    /// The strength of the copy that is over the other, and of the one under it.
    let over: Float
    let under: Float

    /// After `step` steps from the copy over the other to the one under it. Each step hides as much as the last, so none shows more than another if
    /// it is late.
    init(step: Int) {
        let share = Float(min(max(step, 0), Self.steps)) / Float(Self.steps)
        func strength(_ share: Float) -> Float { (1 - pow(1 - Self.density, share)) / Self.density }
        (over, under) = (strength(1 - share), strength(share))
    }
}
