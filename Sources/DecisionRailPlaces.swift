import QuartzCore

/// The heights the decision rail moves between, as it folds, opens or grows with the message.
struct DecisionRailPose: Equatable {
    var head: CGFloat = 0
    var options: CGFloat = 0
    var foot: CGFloat = 0
    var under: CGFloat = 0
    var shownQuestion: CGFloat = 0
    var words: CGFloat = 0
    var height: CGFloat = 0
    /// 0 with every option showing, 1 with only the answer.
    var fold: CGFloat = 0
    /// How far the question is scrolled.
    var scroll: CGFloat = 0

    init() {}

    init(_ fit: DecisionRailFit, isFolded: Bool, scroll: CGFloat) {
        head = fit.head
        options = fit.options
        foot = fit.foot
        under = fit.under
        shownQuestion = fit.shownQuestion
        words = fit.words
        height = fit.height
        fold = isFolded ? 1 : 0
        self.scroll = scroll
    }

    func adding(_ other: Self, times share: CGFloat) -> Self {
        var sum = self
        sum.head += other.head * share
        sum.options += other.options * share
        sum.foot += other.foot * share
        sum.under += other.under * share
        sum.shownQuestion += other.shownQuestion * share
        sum.words += other.words * share
        sum.height += other.height * share
        sum.fold += other.fold * share
        sum.scroll += other.scroll * share
        return sum
    }
}

/// The rail's way to its newest pose. Each change adds a spring that takes the distance to the new pose down to
/// nothing, and the springs before it run on, so a change on the way keeps the place and the speed.
struct DecisionRailMotion {
    private struct Leg {
        let distance: DecisionRailPose
        let start: CFTimeInterval
        let duration: Double

        func left(at time: CFTimeInterval) -> CGFloat {
            time < start ? 1 : Tween.spring(value: 1, velocity: 0, target: 0, omega: Tween.omega(swiftUI: duration), dt: time - start).value
        }

        /// A spring of SwiftUI's `duration` is within a tenth of a point of any height on a screen after twice that.
        var end: CFTimeInterval { start + 2 * duration }
    }

    private(set) var target: DecisionRailPose
    private var legs: [Leg] = []

    init(at pose: DecisionRailPose) { target = pose }

    /// The person scrolled the question, which no spring follows.
    mutating func scrolled(to offset: CGFloat) { target.scroll = offset }

    mutating func move(to pose: DecisionRailPose, duration: Double, at time: CFTimeInterval) {
        guard pose != target else { return }
        legs.removeAll { $0.end <= time }
        if duration > 0 {
            legs.append(Leg(distance: target.adding(pose, times: -1), start: time, duration: duration))
        } else {
            legs = []
        }
        target = pose
    }

    func pose(at time: CFTimeInterval) -> DecisionRailPose {
        legs.reduce(target) { $1.end <= time ? $0 : $0.adding($1.distance, times: $1.left(at: time)) }
    }

    func isMoving(at time: CFTimeInterval) -> Bool { end > time }

    var end: CFTimeInterval { legs.map(\.end).max() ?? 0 }
}

/// Where each part of the decision rail is for one pose. The parts at rest, each step of a move and what a press on
/// the way lands on are all read from here. Every place is from the top of what holds the part.
struct DecisionRailPlaces {
    struct RowSize: Equatable {
        var isAnswer = false
        /// An option's card with its half of the gap over it and under it.
        var full: CGFloat = 0
        /// The same without the description.
        var folded: CGFloat = 0
    }

    struct Row: Equatable {
        /// From the top of the list.
        var top: CGFloat
        var height: CGFloat
        var opacity: CGFloat
        var words: CGFloat
        var detail: CGFloat
    }

    /// The list starts this far under the options' own top, which is over the first card's half of the gap.
    static let listTop: CGFloat = 10 - DecisionRailView.optionGap / 2
    static let cardTop: CGFloat = 10
    static let cardFoot: CGFloat = 11
    /// Words are clear while an edge that opens over them is on them, and fully drawn once it is this far past them.
    private static let fadeRoom: CGFloat = 10

    let pose: DecisionRailPose
    /// The rail's top under the top of the room.
    let top: CGFloat
    let rows: [Row]

    init(_ pose: DecisionRailPose, rows sizes: [RowSize], pictureTop: CGFloat, room: CGFloat) {
        self.pose = pose
        top = DecisionRailFit.top(height: pose.height, pictureTop: pictureTop, room: room)
        let halfGap = DecisionRailView.optionGap / 2, fold = pose.fold
        let first = sizes.firstIndex(where: \.isAnswer) ?? 0, last = sizes.lastIndex(where: \.isAnswer) ?? sizes.count
        let listFoot = pose.options - Self.listTop
        var y = -fold * sizes[..<first].reduce(0) { $0 + $1.full }
        rows = sizes.enumerated().map { index, size in
            let isBetweenAnswers = first < index && index < last
            let folded = size.isAnswer ? size.folded : isBetweenAnswers ? 0 : size.full
            let height = size.full + (folded - size.full) * fold
            defer { y += height }
            guard !size.isAnswer else {
                return Row(top: y, height: height, opacity: 1, words: 1, detail: Self.share(height - size.full + Self.cardFoot))
            }
            let wordsTop = y + halfGap + Self.cardTop, wordsFoot = y + size.full - halfGap - Self.cardFoot
            let past = min(listFoot - wordsFoot, y + height - wordsFoot, wordsTop + Self.listTop - Self.fadeRoom)
            return Row(top: y, height: height, opacity: min(1, max(0, 1 - fold)), words: Self.share(past), detail: 1)
        }
    }

    private static func share(_ past: CGFloat) -> CGFloat { min(1, max(0, past / fadeRoom)) }

    /// The options' height with every one showing, or only the answers.
    static func optionsHeight(_ sizes: [RowSize], isFolded: Bool) -> CGFloat {
        guard isFolded else { return listTop - DecisionRailView.optionGap / 2 + sizes.reduce(0) { $0 + $1.full } }
        return listTop - DecisionRailView.optionGap / 2 + sizes.reduce(0) { $0 + ($1.isAnswer ? $1.folded : 0) }
    }
}
