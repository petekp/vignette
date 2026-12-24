extension LiveInk {
    /// What a press did, as `[live-ink]` lines and `live-ink-stroke` answer it.
    enum Outcome {
        enum Placed: String { case point, area }

        case placed(Placed)
        /// A click on an unsent pin, which has this number.
        case opened(Int)
        /// A click on an answer's mark, which made it the person's.
        case picked(MarkKind)
        case nothing

        var description: String {
            switch self {
            case .placed(let place): "placed \(place.rawValue)"
            case .opened(let number): "opened \(number)"
            case .picked(let kind): "picked \(kind.rawValue)"
            case .nothing: "nothing"
            }
        }
    }
}
