import CoreGraphics
import Foundation

/// The person's live ink pins, in number order, each with the words typed or
/// said for it, and which one the comment field is on. A pure value, so what Return, Esc and a click do
/// has tests: `LiveInk+Pins.swift` draws the pins and moves the field.
struct LivePins: Equatable {
    /// An answer's mark a pin took the place of, and the window it was pinned to.
    struct Taken: Equatable {
        var mark: Mark
        var window: CGWindowID?
    }

    struct Entry: Equatable {
        let id: Mark.ID
        /// Unsent, it can change (`comeBack`), and once an ask took the pin it never does.
        fileprivate(set) var number: Int
        var words = ""
        /// The words are the person's to keep, typed or edited, so nothing said replaces them. Deleting them all
        /// changes nothing until listening starts on the pin (`takeSpeech`).
        var typed = false
        /// Off the screen while the pin is there, and back if the pin goes before it is asked about.
        var taken: Taken?

        var hasWords: Bool { !words.allSatisfy(\.isWhitespace) }
    }

    /// Where the field goes, or what is sent.
    enum Step: Equatable {
        case open(Mark.ID)
        case send([Mark.ID])
        case close
    }

    /// What Return did: the pins it took away, and what comes next.
    struct Turn: Equatable {
        var removed: [Entry] = []
        var step: Step
    }

    /// What the field's button says Return does.
    enum Button: Equatable {
        case plain, next
        case send(Int)
    }

    private(set) var unsent: [Entry] = []
    /// Pins an ask took, kept until they leave the screen, so an ask that is stopped or fails can give them back.
    private(set) var sent: [Entry] = []
    /// The unsent pin the field is on.
    private(set) var open: Mark.ID? {
        didSet { if let open { givenBack.remove(open) } }
    }
    /// Pins given back with no field on them, by an ask that failed, or by the × or a send taken back while the field
    /// could not open (`LiveInk.fieldMayOpen`), until it opens on them. The ask that goes as the person stops
    /// talking passes over them (`LiveInk.sendSaidPins`).
    private(set) var givenBack: Set<Mark.ID> = []
    /// The numbers asks took since the screen last had no pin.
    private var sentNumbers: Set<Int> = []

    /// The number the next pin takes, one past the highest in use. A pin that goes unsent gives its number back, and
    /// `waiting`, the unsent pins out of sight, use none. A sent pin's is used again only once no other pin is on the
    /// screen, since an answer may name it. Nil past the most pins there may be.
    func nextNumber(waiting: Set<Mark.ID> = []) -> Int? {
        let number = (numbersInUse(waiting: waiting).max() ?? 0) + 1
        return number <= Pin.maxCount ? number : nil
    }

    /// The numbers no other pin may take: those the person sees, those of the sent pins, and those an answer may name.
    private func numbersInUse(waiting: Set<Mark.ID>) -> Set<Int> {
        let inUse = Set((unsent.filter { !waiting.contains($0.id) } + sent).map(\.number))
        return inUse.isEmpty ? [] : inUse.union(sentNumbers)
    }

    func entry(_ id: Mark.ID?) -> Entry? { unsent.first { $0.id == id } }

    // MARK: Placing and typing

    /// A pin was placed, with `number` or else `nextNumber`, and the field goes to it. Without a number left, nothing
    /// changes.
    mutating func place(_ id: Mark.ID, number: Int? = nil, taking taken: Taken? = nil, waiting: Set<Mark.ID> = []) {
        guard let number = number ?? nextNumber(waiting: waiting) else { return }
        if numbersInUse(waiting: waiting).isEmpty { sentNumbers = [] }
        unsent.append(Entry(id: id, number: number, taken: taken))
        open = id
    }

    /// The field goes to an unsent pin, or to none. The pin it leaves keeps its words, and stays
    /// without any.
    mutating func open(_ id: Mark.ID?) {
        open = entry(id)?.id
    }

    mutating func write(_ words: String, on id: Mark.ID?) {
        guard let index = unsent.firstIndex(where: { $0.id == id }) else { return }
        unsent[index].words = words
    }

    mutating func type(_ words: String, on id: Mark.ID?) {
        write(words, on: id)
        if let index = unsent.firstIndex(where: { $0.id == id }) { unsent[index].typed = true }
    }

    /// Listening starts on a pin. One without words counts as typed on no longer, so what is said fills it. Answers
    /// whether it was typed on.
    @discardableResult
    mutating func takeSpeech(on id: Mark.ID) -> Bool {
        guard let index = unsent.firstIndex(where: { $0.id == id }), unsent[index].typed, !unsent[index].hasWords else { return false }
        unsent[index].typed = false
        return true
    }

    // MARK: Return

    /// Return in the field. With words, the field goes on to the first pin without any, and with none
    /// left every pin is sent. Without words, the pin goes and nothing is sent: the field goes to the
    /// first pin without words, or else to the newest. `waiting` are the pins out of sight, on a
    /// minimized or covered window or another Space: they are passed over, and keep their words.
    mutating func pressReturn(waiting: Set<Mark.ID> = []) -> Turn {
        guard let current = entry(open) else { return Turn(step: .close) }
        if current.hasWords {
            if let next = firstWithoutWords(waiting: waiting) { return Turn(step: go(to: next)) }
            return Turn(step: send(waiting: waiting))
        }
        unsent.removeAll { $0.id == current.id }
        let next = firstWithoutWords(waiting: waiting) ?? newest(waiting: waiting)
        return Turn(removed: [current], step: go(to: next))
    }

    /// ⌘Return in the field: the pins with words are sent now, and the others go. With no words on any
    /// pin it is Return.
    mutating func pressCommandReturn(waiting: Set<Mark.ID> = []) -> Turn {
        let inSight = unsent.filter { !waiting.contains($0.id) }
        guard inSight.contains(where: \.hasWords) else { return pressReturn(waiting: waiting) }
        let removed = inSight.filter { !$0.hasWords }
        unsent.removeAll { entry in removed.contains { $0.id == entry.id } }
        return Turn(removed: removed, step: send(waiting: waiting))
    }

    /// The pins that Return now, or ⌘Return with `command`, would send, take away, or go on to for their words.
    func reached(byReturn command: Bool, waiting: Set<Mark.ID> = []) -> Set<Mark.ID> {
        var after = self
        let turn = command ? after.pressCommandReturn(waiting: waiting) : after.pressReturn(waiting: waiting)
        let removed = turn.removed.map(\.id)
        return switch turn.step {
        case .send(let sent): Set(sent + removed)
        case .open(let next) where removed.isEmpty: [next]
        case .open, .close: Set(removed)
        }
    }

    /// `Next` while another pin has no words, and how many go with this one once all have. A lone pin's
    /// button, and an empty pin's among pins with words, only shows the key.
    func button(waiting: Set<Mark.ID> = []) -> Button {
        let inSight = unsent.filter { !waiting.contains($0.id) }
        if inSight.contains(where: { !$0.hasWords && $0.id != open }) { return .next }
        return inSight.count > 1 && entry(open)?.hasWords == true ? .send(inSight.count) : .plain
    }

    /// Every pin in sight has words, all of them said, so they may go as the person stops talking.
    func isAllSaid(waiting: Set<Mark.ID> = []) -> Bool {
        let inSight = unsent.filter { !waiting.contains($0.id) }
        return !inSight.isEmpty && inSight.allSatisfy { $0.hasWords && !$0.typed }
    }

    /// Whether the pins go by themselves as the person stops talking, with `heard` what that listening heard for each:
    /// some of it went to a pin not `givenBack`, and `isAllSaid`.
    func goAsTalkingStops(heard: [Mark.ID: String], waiting: Set<Mark.ID> = []) -> Bool {
        heard.contains { entry($0.key) != nil && !givenBack.contains($0.key) && !$0.value.isEmpty } && isAllSaid(waiting: waiting)
    }

    /// The words of the pins sent together, as the conversation quotes them: each after its number, or
    /// a lone pin's alone.
    func quote(_ ids: [Mark.ID]) -> String {
        let quoted = (unsent + sent).filter { ids.contains($0.id) }.map { ($0.number, $0.words.trimmingCharacters(in: .whitespacesAndNewlines)) }
        return quoted.count == 1 ? quoted[0].1 : quoted.map { "\($0.0). \($0.1)" }.joined(separator: "\n")
    }

    func isSent(_ id: Mark.ID) -> Bool { sent.contains { $0.id == id } }

    // MARK: Going and coming back

    /// Esc in the field: it closes, and a pin without words goes with it.
    mutating func closeField() -> Entry? {
        defer { open = nil }
        guard let current = entry(open), !current.hasWords else { return nil }
        unsent.removeAll { $0.id == current.id }
        return current
    }

    /// The field closes, and the pin it is on goes, with its words.
    mutating func removeOpen() -> Entry? {
        defer { open = nil }
        guard let current = entry(open) else { return nil }
        unsent.removeAll { $0.id == current.id }
        return current
    }

    /// The unsent pins Esc takes with the field closed: those without words, but `waiting`, the pins out of sight.
    func takenByEsc(waiting: Set<Mark.ID> = []) -> [Entry] {
        unsent.filter { !$0.hasWords && !waiting.contains($0.id) }
    }

    /// Esc with the field closed: the pins it takes go.
    mutating func discardTakenByEsc(waiting: Set<Mark.ID> = []) -> [Entry] {
        let gone = takenByEsc(waiting: waiting)
        unsent.removeAll { entry in gone.contains { $0.id == entry.id } }
        open = nil
        return gone
    }

    /// Of `ids`, whose window closed or whose display went, the pins that stay on the screen: the unsent ones with
    /// words, the one the field is on, those `owed` words still on their way, and those an ask under way, `asking`, may
    /// give back.
    func staying(of ids: Set<Mark.ID>, asking: Set<Mark.ID>, owed: Set<Mark.ID> = []) -> Set<Mark.ID> {
        let kept = unsent.filter { $0.hasWords || $0.id == open || owed.contains($0.id) } + sent.filter { asking.contains($0.id) }
        return ids.intersection(kept.map(\.id))
    }

    /// The answer marks these pins took are gone with their window, so none comes back. Answers those marks.
    mutating func forgetTaken(by ids: Set<Mark.ID>) -> Set<Mark.ID> {
        var forgotten: Set<Mark.ID> = []
        func forget(_ entries: inout [Entry]) {
            for index in entries.indices where ids.contains(entries[index].id) {
                if let taken = entries[index].taken { forgotten.insert(taken.mark.id) }
                entries[index].taken = nil
            }
        }
        forget(&unsent)
        forget(&sent)
        return forgotten
    }

    /// These marks left the screen for another reason, such as their window closing. When the field's
    /// pin is one of them, the step is where the field goes. The entries that went are answered too.
    mutating func left(_ ids: Set<Mark.ID>, waiting: Set<Mark.ID> = []) -> (gone: [Entry], step: Step?) {
        let gone = (unsent + sent).filter { ids.contains($0.id) }
        guard !gone.isEmpty else { return ([], nil) }
        unsent.removeAll { ids.contains($0.id) }
        sent.removeAll { ids.contains($0.id) }
        guard let current = open, ids.contains(current) else { return (gone, nil) }
        return (gone, go(to: newest(waiting: waiting)))
    }

    /// The ask about these pins was stopped or failed: they are unsent again, with their words. With
    /// `openingField`, the field goes to the newest of them.
    mutating func giveBack(_ ids: Set<Mark.ID>, openingField: Bool) {
        let back = sent.filter { ids.contains($0.id) }
        guard let newest = back.last else { return }
        sent.removeAll { ids.contains($0.id) }
        unsent = (unsent + back).sorted { $0.number < $1.number }
        if openingField {
            givenBack.subtract(back.map(\.id))
            open = newest.id
        } else {
            givenBack.formUnion(back.map(\.id))
        }
    }

    /// Unsent pins that were out of sight show again. One whose number another pin took meanwhile takes the next, so no
    /// two on the screen show the same. `waiting` are the pins still out of sight. Answers those that changed.
    mutating func comeBack(_ ids: Set<Mark.ID>, waiting: Set<Mark.ID>) -> [Entry] {
        var hidden = waiting.union(ids), changed: [Entry] = []
        for id in unsent.map(\.id) where ids.contains(id) && !waiting.contains(id) {
            guard let index = unsent.firstIndex(where: { $0.id == id }) else { continue }
            let isTaken = numbersInUse(waiting: hidden).contains(unsent[index].number)
            if isTaken, let number = nextNumber(waiting: hidden) {
                unsent[index].number = number
                changed.append(unsent[index])
            }
            hidden.remove(id)
        }
        unsent.sort { $0.number < $1.number }
        return changed
    }

    /// Pins that left with a note taken back before it was sent are unsent again, with their words and no field open on
    /// them. All take new numbers when one of theirs was used meanwhile. Without `typed`, words still being recognised go to
    /// them. Answers them as they are now.
    mutating func restore(_ entries: [Entry], typed: Bool = true) -> [Entry] {
        let used = Set((unsent + sent).map(\.number)), areTaken = entries.contains { used.contains($0.number) }
        if used.isEmpty { sentNumbers = [] }
        let highest = sentNumbers.union(used).max() ?? 0
        let back = entries.enumerated().map { index, entry in
            Entry(id: entry.id, number: areTaken ? highest + index + 1 : entry.number, words: entry.words, typed: typed)
        }
        unsent = (unsent + back).sorted { $0.number < $1.number }
        givenBack.formUnion(back.map(\.id))
        return back
    }

    /// An unsent pin takes the place of an answer's mark, as it had before it went.
    mutating func take(_ taken: Taken, with id: Mark.ID) {
        if let index = unsent.firstIndex(where: { $0.id == id }) { unsent[index].taken = taken }
    }

    /// The field goes to the newest of these pins, whose send was taken back, but `waiting`. False when there is none.
    mutating func openRestored(_ ids: Set<Mark.ID>, waiting: Set<Mark.ID>) -> Bool {
        guard let newest = unsent.last(where: { ids.contains($0.id) && !waiting.contains($0.id) }) else { return false }
        givenBack.subtract(ids)
        open = newest.id
        return true
    }

    // MARK: Parts

    private func firstWithoutWords(waiting: Set<Mark.ID>) -> Entry? {
        unsent.first { !$0.hasWords && !waiting.contains($0.id) }
    }

    private func newest(waiting: Set<Mark.ID>) -> Entry? {
        unsent.last { !waiting.contains($0.id) }
    }

    private mutating func go(to entry: Entry?) -> Step {
        open = entry?.id
        return entry.map { .open($0.id) } ?? .close
    }

    private mutating func send(waiting: Set<Mark.ID>) -> Step {
        let going = unsent.filter { !waiting.contains($0.id) }
        unsent.removeAll { !waiting.contains($0.id) }
        sent = (sent + going).sorted { $0.number < $1.number }
        sentNumbers.formUnion(going.map(\.number))
        open = nil
        return .send(going.map(\.id))
    }
}
