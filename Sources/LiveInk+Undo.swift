import AppKit

// MARK: Undo

extension LiveInk {
    /// The comment an Undo changed or put back last in this hold, and where its caret was.
    struct Undone {
        let id: Mark.ID
        let caret: Int?
    }

    /// What an Undo needs from one turn of the main run loop to the next.
    struct CommentUndo {
        /// The changes to the unsent comments that Undo takes back.
        var history = LiveCommentHistory()
        /// Z with the chord's modifiers, held while there is a change to take back (`holdUndo`).
        var key: (key: HotKey, modifiers: UInt32, code: UInt32)?
        /// Watches for the Z that undid a change to come up. Until it does, its repeats go nowhere.
        var repeats: (watch: Timer, keys: [HotKey])?
        /// The comment this hold's last Undo changed or put back, which the field opens on once the chord is let go.
        var undone: Undone?
        /// Pins without words that Esc took while words said on them were still being recognised (`rememberOwedWords`).
        var goneOwedWords: [Mark.ID: SentPin] = [:]
        /// Comments deleted while words said on them were still being recognised, with the words heard so far (`hearOnDeleted`).
        var deletedOwedWords: [Mark.ID: SentPin] = [:]
        /// Pins that words or an Undo brought back, until their last words are in (`keepWordsThatBroughtPinsBack`).
        var backByWords: Set<Mark.ID> = []
        /// The comment whose deletion waits for a second press, and when the first came, in seconds of system uptime (`mayDelete`).
        var firstPress: (pin: Mark.ID, at: TimeInterval)?
        /// Where the steps of the field's own undo end (`splitTypingUndo`).
        var typing = LiveTypingUndo()
        var typingPause: Timer?

        /// Whether pin `id` is gone and what is heard for it is still wanted.
        func isOwedWords(gone id: Mark.ID) -> Bool { goneOwedWords[id] != nil || deletedOwedWords[id] != nil }

        /// No pin waits for words any more, but those `owed` some.
        mutating func forgetOwedWords(but owed: Set<Mark.ID> = []) {
            goneOwedWords = goneOwedWords.filter { owed.contains($0.key) }
            deletedOwedWords = deletedOwedWords.filter { owed.contains($0.key) }
            backByWords.formIntersection(owed)
        }
    }

    /// The main run loop calls this before each wait, as it does `holdEscape`, so whatever changed a comment makes a step.
    func followChanges() {
        recordChanges()
        holdUndo()
    }

    /// Finds what changed on the unsent comments.
    func recordChanges() {
        guard !pins.unsent.isEmpty || undo.history.isFollowing else { return }
        let field = note.flatMap { $0.hasKeys && !$0.standsAside ? notePlace?.anchor : nil }
        let caret = field == nil ? nil : note?.messageText?.selectedRange()
        func comments(_ entries: [LivePins.Entry]) -> [LiveCommentHistory.Comment] {
            asDrawn(entries).map { .init(pin: $0, caret: $0.entry.id == field ? caret.map(NSMaxRange) : nil) }
        }
        undo.history.record(unsent: comments(pins.unsent), there: Set(pins.unsent.map(\.id)),
                            movable: Set(pins.unsent.map(\.id).filter { room(for: $0) != nil }), asked: comments(pins.sent), field: field)
    }

    /// Whether an Undo may change a comment: the person sees it, or a comment that is gone would come back in sight. With a box
    /// selected, it changes only that one.
    var undoSight: LiveCommentHistory.Sight {
        let waiting = waitingPins, only = note == nil ? nil : boxes.selected
        var targets: [CGWindowID: LiveWindows.Target?] = [:]
        return { [windows] id, gone in
            if let only, id != only { return false }
            guard let gone else { return !waiting.contains(id) }
            guard let window = gone.window else { return true }
            let target = targets[window] ?? windows.existing(id: window)
            targets.updateValue(target, forKey: window)
            return windows.wouldShow(gone, on: target)
        }
    }

    /// Takes back the newest change to an unsent comment in sight. No field opens while the chord is held, since it would take
    /// the next Z as a letter (`openFieldOnUndone`).
    func undoLastChange() {
        recordChanges()
        windows.lookForCovered()
        guard let changes = undo.history.undo(inSight: undoSight) else { return }
        var going: [LivePins.Entry] = [], returning: [SentPin] = []
        for change in changes {
            let entry = pins.entry(change.id)
            if let place = change.place {
                putBoxBack(change.id, at: place)
                undo.undone = Undone(id: change.id, caret: nil)
                continue
            }
            guard let before = change.before else {
                if let entry { going.append(entry) }
                continue
            }
            if entry == nil { returning.append(before.pin) } else { pins.type(before.words, on: change.id) }
            undo.undone = Undone(id: change.id, caret: before.caret)
        }
        drop(going)
        let owedWords = Set(returning.map(\.entry.id)).intersection(undo.deletedOwedWords.keys)
        owedWords.forEach { undo.deletedOwedWords[$0] = nil }
        undo.backByWords.formUnion(owedWords)
        bringBack(returning.filter { !owedWords.contains($0.entry.id) })
        bringBack(returning.filter { owedWords.contains($0.entry.id) }, typed: false)
        Log.write("[live-ink] undo changed=\(changes.count) back=\(returning.count) gone=\(going.count) left=\(undo.history.count(inSight: undoSight))")
    }

    /// These pins are unsent again where they were, with their words and no field on them, and each takes the answer's mark
    /// it had taken before, if that is still there. They appear as a pin just placed does.
    func bringBack(_ gone: [SentPin], typed: Bool = true) {
        guard isOn, !gone.isEmpty else { return }
        _ = layOut(gone, as: pins.restore(gone.map(\.entry), typed: typed))
        for pin in gone {
            guard let taken = pin.entry.taken, asks.isAnswer(taken.mark.id) else { continue }
            pins.take(taken, with: pin.entry.id)
            takeOff([taken.mark.id])
        }
        veil.lift(because: "a pin came back")
        showMarks()
        closeEmpty(fade: LiveMarksLayer.removalFade)
    }

    /// The chord was let go with no field open: it goes to the comment this hold's last Undo changed, when that is in sight.
    func openFieldOnUndone() -> Undone? {
        defer { undo.undone = nil }
        guard let undone = undo.undone, !chordInterrupted, note == nil, pins.open == nil, pins.entry(undone.id) != nil else { return nil }
        windows.lookForCovered()
        guard !waitingPins.contains(undone.id) else { return nil }
        pins.open(undone.id)
        turnedAt = Date()
        holdUsesNote = true
        return undone
    }

    func putCaret(back undone: Undone?) {
        guard let undone, let caret = undone.caret, notePlace?.anchor == undone.id else { return }
        note?.messageText?.putCaret(at: caret)
    }

    // MARK: Words that come after the pin went

    /// Esc is about to take these pins. Of those without words, the ones whose spoken words are still being recognised are
    /// remembered, so the words bring them back.
    func rememberOwedWords(on ids: Set<Mark.ID>) {
        let owed = ids.intersection(pinsOwedWords)
        for pin in asDrawn(pins.unsent.filter { owed.contains($0.id) && !$0.hasWords }) { undo.goneOwedWords[pin.entry.id] = pin }
    }

    /// Words came for pins Esc took: they are back, unsent, and what else is heard for them goes to them.
    func bringBackPins(for said: [Mark.ID: String]) {
        let back = undo.goneOwedWords.filter { said[$0.key]?.isEmpty == false }.map(\.value)
        guard !back.isEmpty else { return }
        back.forEach { undo.goneOwedWords[$0.entry.id] = nil }
        undo.backByWords.formUnion(back.map(\.entry.id))
        bringBack(back.sorted { $0.entry.number < $1.entry.number }, typed: false)
        Log.write("[live-ink] words brought back \(back.count) pins esc took")
    }

    /// The open comment is about to be deleted. Words said on it that are still being recognised go into the step that brings it back.
    func rememberDeletedOwedWords() {
        guard let open = pins.entry(pins.open), pinsOwedWords.contains(open.id) else { return }
        undo.deletedOwedWords[open.id] = asDrawn([open]).first
    }

    /// What was heard for comments that were deleted. They stay gone until an Undo.
    func hearOnDeleted(_ said: [Mark.ID: String]) {
        for (id, pin) in undo.deletedOwedWords {
            guard let words = said[id], !words.isEmpty, words != pin.entry.words else { continue }
            undo.history.hear(words, on: pin)
            undo.deletedOwedWords[id]?.entry.words = words
        }
    }

    /// The last words are in for pins that words or an Undo brought back: the words are the person's to keep, as on a pin Don't send
    /// gave back, so they send nothing by themselves.
    func keepWordsThatBroughtPinsBack() {
        let settled = undo.backByWords.subtracting(pinsOwedWords)
        undo.backByWords.subtract(settled)
        for entry in pins.unsent where settled.contains(entry.id) { pins.type(entry.words, on: entry.id) }
    }

    // MARK: The field's own undo

    /// Command-Z in the field takes back a few words at a time: its steps end after some words and at a pause.
    func splitTypingUndo() {
        guard let text = note?.messageText, !text.hasMarkedText() else { return }
        if undo.typing.endsStep(typed: text.string, caret: text.selectedRange().location) { note?.messageTypingEnded() }
        undo.typingPause?.invalidate()
        undo.typingPause = Timer.scheduledTimer(withTimeInterval: LiveTypingUndo.pause, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.note?.messageTypingEnded() }
        }
    }
}

/// Where the steps of the comment field's own undo end while the person types. AppKit would make one step of all they typed.
struct LiveTypingUndo {
    static let wordsInStep = 3
    static let pause: TimeInterval = 1

    private var length = 0
    private var words = 0

    /// `text` is what the field holds after a change, with the caret at `caret`. True when a word just ended and the step
    /// has enough of them.
    mutating func endsStep(typed text: String, caret: Int) -> Bool {
        let text = text as NSString
        let grew = text.length > length
        length = text.length
        guard grew else {
            words = 0
            return false
        }
        guard caret > 1, caret <= text.length, Self.isSpace(text.character(at: caret - 1)), !Self.isSpace(text.character(at: caret - 2)) else { return false }
        words += 1
        guard words == Self.wordsInStep else { return false }
        words = 0
        return true
    }

    private static func isSpace(_ unit: unichar) -> Bool { Unicode.Scalar(unit).map(CharacterSet.whitespacesAndNewlines.contains) ?? false }
}
