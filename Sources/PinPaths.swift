import CoreGraphics

/// The outlines of the teardrops drawn last, from their squares' corners, so a flight finds those that the card or the editor
/// it leaves worked out already.
@MainActor
enum PinPaths {
    enum Part: Hashable {
        case body
        /// The body with a rim this wide round it, which casts its shadow.
        case rimmed(CGFloat)
        case lettering(PinFace)
    }

    private struct Key: Hashable {
        let teardrop: PinTeardrop.Outline
        let part: Part
    }

    /// The paths of a few pictures full of pins. Past that it starts afresh.
    private static let most = 1200
    private static var made: [Key: CGPath] = [:]

    static func path(_ part: Part, of teardrop: PinTeardrop, _ make: () -> CGPath) -> CGPath {
        let key = Key(teardrop: teardrop.outline, part: part)
        if let path = made[key] { return path }
        if made.count >= most { made = [:] }
        let path = make()
        made[key] = path
        return path
    }
}
