import Foundation

/// What the person changed on their unsent comments, which Z with the chord held takes back, newest first. A pure
/// value: `LiveInk+Undo.swift` tells it how the comments are before each wait of the main run loop, and it finds the changes.
///
/// A comment being written in the field changes nothing here until the field leaves it, so a sitting is one step.
struct LiveCommentHistory {
    /// A pin with its words, as it was at one moment.
    struct Comment {
        var pin: LiveInk.SentPin
        /// Where the caret was in the words, when the field was on it.
        var caret: Int?

        var id: Mark.ID { pin.entry.id }
        var words: String { pin.entry.words }
        var hasWords: Bool { pin.entry.hasWords }
        /// It where `other` is.
        fileprivate func placed(as other: Comment) -> Comment {
            var moved = self
            (moved.pin.mark, moved.pin.window, moved.pin.origin, moved.pin.isAtEdge) = (other.pin.mark, other.pin.window, other.pin.origin, other.pin.isAtEdge)
            return moved
        }
        fileprivate var said: String { words.trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    /// A comment as it was before a step, or nil when it had no words yet, and so was no comment.
    struct Change {
        let id: Mark.ID
        let before: Comment?
        /// For a move or a resize, where the box was, in points from its window's top left. Its words are left as they are.
        var place: Pin.Place?
    }

    /// The comment the field is on.
    private struct Sitting {
        var last: Comment
        /// How it was before the deletion under way, or `last` when the person is not deleting.
        var beforeDeleting: Comment

        init(_ comment: Comment) {
            last = comment
            beforeDeleting = comment
        }

        mutating func go(on comment: Comment) {
            let isSame = comment.words == last.words
            if !isSame, !Self.isDeletion(from: last.words, to: comment.words) { beforeDeleting = comment }
            last = comment
        }

        /// Whether `words` are `old` with one stretch taken out.
        private static func isDeletion(from old: String, to words: String) -> Bool {
            guard words.count < old.count else { return false }
            return old.commonPrefix(with: words, options: .literal).count + zip(old.reversed(), words.reversed()).prefix { $0 == $1 }.count >= words.count
        }
    }

    static let mostSteps = 100

    private var steps: [[Change]] = []
    /// Each comment as its last step left it.
    private var settled: [Mark.ID: Comment] = [:]
    /// The pins an ask took. Their steps are passed over, and count again once the pins are unsent again.
    private var sent: Set<Mark.ID> = []
    private var sitting: Sitting?
    /// The unsent comments at the last look.
    private var there: Set<Mark.ID> = []
    /// Those of them whose box the person could move.
    private var movable: Set<Mark.ID> = []

    var count: Int { count(inSight: { _, _ in true }) }
    var hasStep: Bool { hasStep(inSight: { _, _ in true }) }
    /// Whether there is a comment that could have changed.
    var isFollowing: Bool { sitting != nil || !settled.isEmpty }

    /// Whether the person sees this comment, or would see it once it came back: `gone` is then the pin as it was.
    typealias Sight = (_ id: Mark.ID, _ gone: LiveInk.SentPin?) -> Bool

    func count(inSight: Sight) -> Int {
        var count = 0
        walk(inSight: inSight) { _, _ in
            count += 1
            return true
        }
        return count
    }

    func hasStep(inSight: Sight) -> Bool {
        var found = false
        walk(inSight: inSight) { _, _ in
            found = true
            return false
        }
        return found
    }

    /// Whether the step an Undo would take back is a move or a resize.
    func endsInMove(inSight: Sight) -> Bool {
        var isMove = false
        walk(inSight: inSight) { index, ids in
            isMove = steps[index].contains { ids.contains($0.id) && $0.place != nil }
            return false
        }
        return isMove
    }

    /// Visits the steps that count, newest first, until `visit` answers false, each with the comments it would change: those
    /// not sent and `inSight`. One comment's steps all count or none does, so they are taken back in order.
    private func walk(inSight: Sight, visit: (_ index: Int, _ ids: Set<Mark.ID>) -> Bool) {
        var counts: [Mark.ID: Bool] = [:]
        for index in steps.indices.reversed() {
            var ids: Set<Mark.ID> = []
            for change in steps[index] where !sent.contains(change.id) && (change.place == nil || movable.contains(change.id)) {
                let inSight = counts[change.id] ?? inSight(change.id, settled[change.id] == nil ? change.before?.pin : nil)
                counts[change.id] = inSight
                if inSight { ids.insert(change.id) }
            }
            if !ids.isEmpty, !visit(index, ids) { return }
        }
    }

    /// How the comments are now: the `unsent` pins and those `asked` about, with the field and its keys on `field`. `there`
    /// are the unsent pins, those with no place on a screen included, and `movable` the ones whose box can be moved.
    mutating func record(unsent: [Comment], there: Set<Mark.ID>, movable: Set<Mark.ID> = [], asked: [Comment], field: Mark.ID?) {
        let taken = Set(asked.map(\.id))
        (self.there, self.movable) = (there, movable)
        sent.subtract(there)
        let now = Dictionary((unsent + asked).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        if let ended = sitting, ended.last.id != field || !there.contains(ended.last.id) {
            sitting = nil
            let id = ended.last.id
            var last = now[id] ?? ended.last
            last.caret = ended.last.caret
            if !last.hasWords { settle(ended.beforeDeleting.placed(as: last)) }
            if last.hasWords || there.contains(id) || taken.contains(id) { settle(last) }
        }
        for comment in unsent {
            if comment.id == field {
                if sitting == nil { sitting = Sitting(comment) } else { sitting?.go(on: comment) }
            } else if let old = settled[comment.id] {
                // Words recognised after the field left belong to the step they were said in.
                settled[comment.id] = Comment(pin: comment.pin, caret: old.said == comment.said ? old.caret : nil)
            } else {
                settle(comment)
            }
        }
        sent.formUnion(taken)
        let gone = settled.values.filter { !there.contains($0.id) && !sent.contains($0.id) }.sorted { $0.pin.entry.number < $1.pin.entry.number }
        add(gone.filter(\.hasWords).map { Change(id: $0.id, before: $0) })
        gone.forEach { settled[$0.id] = nil }
    }

    /// The person moved or resized the box of comment `id`, which was at `place`. What they wrote on it before is a step of its own.
    mutating func moved(_ id: Mark.ID, from place: Pin.Place) {
        if let writing = sitting, writing.last.id == id {
            if !writing.last.hasWords { settle(writing.beforeDeleting.placed(as: writing.last)) }
            settle(writing.last)
            sitting = nil
        }
        add([Change(id: id, before: nil, place: place)])
    }

    /// `words` were recognised on a comment once it was deleted: an Undo of its deletion brings them back too. `deleted` is the
    /// comment as it went, or as the words before these left it.
    mutating func hear(_ words: String, on deleted: LiveInk.SentPin) {
        let id = deleted.entry.id
        var heard = deleted
        heard.entry.words = words
        let deletion = Change(id: id, before: Comment(pin: heard))
        let step = steps.lastIndex { $0.contains { $0.id == id } }
        if let step, let place = steps[step].firstIndex(where: { $0.id == id }), deleted.entry.hasWords, steps[step][place].before?.words == deleted.entry.words {
            steps[step][place] = deletion
        } else {
            if step == nil { add([Change(id: id, before: nil)]) }
            add([deletion])
        }
    }

    /// The field left this comment: what changed since its last step is one step.
    private mutating func settle(_ comment: Comment) {
        let old = settled[comment.id]
        guard old != nil || comment.hasWords else { return }
        settled[comment.id] = comment
        if old?.said != comment.said { add([Change(id: comment.id, before: old)]) }
    }

    private mutating func add(_ step: [Change]) {
        guard !step.isEmpty else { return }
        steps.append(step)
        guard steps.count > Self.mostSteps else { return }
        steps.removeFirst(steps.count - Self.mostSteps)
        let forgotten = sent.subtracting(steps.joined().map(\.id))
        sent.subtract(forgotten)
        forgotten.forEach { settled[$0] = nil }
    }

    /// The newest step that counts, which is gone from here then, but for its comments out of sight.
    mutating func undo(inSight: Sight = { _, _ in true }) -> [Change]? {
        var newest: (index: Int, ids: Set<Mark.ID>)?
        walk(inSight: inSight) { index, ids in
            newest = (index, ids)
            return false
        }
        guard let (index, ids) = newest else { return nil }
        let changes = steps[index].filter { ids.contains($0.id) }
        steps[index].removeAll { ids.contains($0.id) }
        if steps[index].isEmpty { steps.remove(at: index) }
        for change in changes where change.place == nil { settled[change.id] = change.before }
        return changes
    }
}
