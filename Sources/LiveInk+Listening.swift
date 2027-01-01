import Foundation

extension LiveInk {
    /// The listening under way, with the microphone on. Those before it may still be getting their final words.
    var listening: LiveListening? { listenings.last { !$0.finishing } }

    /// Words may still come: from the listening under way, or from one getting its final words.
    var isListening: Bool { listenings.contains { !$0.isDone } }

    /// At most this many listenings wait for their words at once, which bounds the sound kept for them
    /// (`KeptSound.mostBytes` each, but for the first). A hold past it is not heard.
    static let mostListenings = 4

    /// Starts listening, with speech on, as the pointer becomes the Comment cursor: the chord on its way to a shortcut
    /// changes no pointer, so it never turns the microphone on either.
    func listen() {
        guard listening == nil, listenings.filter({ !$0.isDone }).count < Self.mostListenings else { return }
        switch transcriberForHold() {
        case .success(let transcriber):
            listen(through: transcriber)
        case .failure(let problem):
            Log.write("[speech] \(problem.detail)")
            speechProblem = problem.reason
        case nil:
            speechProblem = nil
        }
    }

    func listen(through transcriber: Transcriber) {
        speechProblem = nil
        let listening = LiveListening(transcriber: transcriber, keysDown: keysDown)
        listening.onWords = { [weak self] in self?.showHeard() }
        listening.onLevels = { [weak self] levels in self?.hearLevels(levels) }
        listening.onFinished = { [weak self] in self?.wordsCame() }
        listening.onFailed = { [weak self, weak listening] failure in
            guard let self else { return }
            self.listenings.removeAll { $0 === listening }
            self.speechProblem = failure.reason
            self.wordsCame()
        }
        let othersGetWords = isListening
        listening.start(waitsForTurn: othersGetWords)
        listenings.append(listening)
        let fieldHasWords = note.map { !$0.isEmpty } ?? false
        typedOver = fieldHasWords && (typedOver || !othersGetWords)
        let returnWaits = returnForWords?.takenBack == false
        if returnWaits {
            listening.isAfterReturn = true
        } else if typedOver {
            listening.turns.turn(to: nil, at: 0)
        } else if note != nil, let id = notePlace?.anchor {
            turnSpeech(to: id, at: listening.began)
        }
        if !typedOver, !returnWaits { note?.startListening() }
    }

    /// The field is on pin `id`, so what is said from `time` on goes there, or nowhere while the field's words are the
    /// person's, and so does what was heard before any pin. A pin whose typed words were all deleted takes speech
    /// again, without what was said on it before.
    func turnSpeech(to id: Mark.ID, at time: Date) {
        guard !listenings.isEmpty else { return }
        if !typedOver, pins.takeSpeech(on: id) { listenings.forEach { $0.turns.forget(id) } }
        var spokenOnBefore = false
        for listening in listenings {
            let isFirstTurn = listening.turns.isEmpty
            if isFirstTurn || listening.heard(at: time) {
                listening.turns.turn(to: typedOver ? nil : id, at: time.timeIntervalSince(listening.began),
                                     carriedOver: isFirstTurn && spokenOnBefore)
            }
            spokenOnBefore = spokenOnBefore || listening.turns.takers.contains(id)
        }
    }

    /// A pin placed or opened with the keys held is listened to, though typing ended the listening before.
    func listenForNextPin() {
        emptiedByPick = nil
        guard isInking, chordShowsCursor else { return }
        listen()
    }

    /// A comment an `@` pick left without words, with the keys held: typing the `@` ended the listening, and the
    /// pick starts it again.
    struct EmptiedByPick {
        let pin: Mark.ID?
        let hold: Int
        var isWaiting = true
    }

    /// The `@` in the comment picked. Its listening waits a turn, in which the keys behind that Return are typed.
    func pickedInNote() {
        guard isInking else { return }
        emptiedByPick = EmptiedByPick(pin: notePlace?.anchor, hold: inkings)
        DispatchQueue.main.async { [weak self] in self?.listenAfterPick() }
    }

    private func listenAfterPick() {
        guard let picked = emptiedByPick, picked.isWaiting else { return }
        emptiedByPick = nil
        let keysAreHeld = isInking && releaseWatch == nil && chordShowsCursor && picked.hold == inkings
        let fieldIsOnIt = notePlace?.anchor == picked.pin && pins.open == picked.pin
        guard keysAreHeld, fieldIsOnIt, note?.waitsForWords == true else { return }
        emptiedByPick = EmptiedByPick(pin: picked.pin, hold: picked.hold, isWaiting: false)
        listen()
    }

    /// A Return, or ⌘Return with `command`, pressed while words it needs were still on their way.
    struct ReturnForWords {
        let command: Bool
        /// Esc took it back, so the words are not sent as they come, by it or by themselves.
        var takenBack = false
    }

    /// The pins whose final words have not come.
    var pinsOwedWords: Set<Mark.ID> {
        listenings.reduce(into: []) { owed, listening in
            if !listening.isDone { owed.formUnion(pinsTaking(from: listening)) }
        }
    }

    /// The unsent pins that take what `listening` hears, less those whose words are now typed, and those its words would
    /// bring back.
    private func pinsTaking(from listening: LiveListening) -> Set<Mark.ID> {
        listening.turns.takers.filter { pins.entry($0)?.typed == false || undo.goneOwedWords[$0] != nil }
    }

    /// Whether what `listening` hears waits for a pin, in the comment by the pointer once there is one.
    private func isForNoPin(_ listening: LiveListening) -> Bool { listening.turns.isEmpty && !listening.isAfterReturn }

    /// Whether the field's pin, or the comment by the pointer, is still to get its final words.
    private var fieldIsOwedWords: Bool {
        guard let pin = notePlace?.anchor else { return listenings.contains { !$0.isDone && isForNoPin($0) } }
        return pinsOwedWords.contains(pin)
    }

    /// Whether the comment by the pointer, or a pin that Return would send, take away or go on to, is still to get its
    /// final words.
    private func returnIsOwedWords(command: Bool) -> Bool {
        guard pins.open != nil else { return fieldIsOwedWords }
        return !pinsOwedWords.isDisjoint(with: pins.reached(byReturn: command, waiting: waitingPins))
    }

    /// Whether Return waits for words. Listening ends now, and `wordsCame` presses Return again once they are in. A
    /// second Return changes nothing, but ⌘Return makes it one. Typing, the field moving or closing, and Esc take it
    /// back.
    func returnWaitsForWords(command: Bool) -> Bool {
        guard returnIsOwedWords(command: command) else { return false }
        let waiting = returnForWords.flatMap { $0.takenBack ? nil : $0 }
        returnForWords = ReturnForWords(command: command || waiting?.command == true)
        if waiting == nil {
            Log.write("[live-ink] return waits for the last words")
            listening?.finish()
        }
        return true
    }

    /// Esc took back the Return that waits. What a hold begun since then hears goes on in the field.
    func takeBackReturn() {
        returnForWords?.takenBack = true
        for listening in listenings where listening.isAfterReturn {
            listening.isAfterReturn = false
            guard listening.turns.isEmpty, let pin = notePlace?.anchor else { continue }
            listening.turns.turn(to: typedOver ? nil : pin, at: 0, carriedOver: true)
        }
        showHeard()
    }

    /// Presses the Return that waited, once the words it needs are in. Answers whether it did. With the field's pin
    /// out of sight, as on another Space, Return would send nothing and close the field, so it is taken back.
    private func pressReturnThatWaited() -> Bool {
        guard let waiting = returnForWords, !waiting.takenBack else { return false }
        let fieldIsOutOfSight = pins.open.map(waitingPins.contains) ?? false
        guard !fieldIsOutOfSight else {
            takeBackReturn()
            return false
        }
        guard !returnIsOwedWords(command: waiting.command) else { return false }
        returnForWords = nil
        whenHandLetsGo { $0.pressReturn(command: waiting.command) }
        return true
    }

    /// The field moves to another pin. Text still being composed stays on the pin it leaves. When the comment a pick
    /// listened for went, its listening stops.
    func fieldLeavesPin() {
        note?.endComposing()
        returnForWords = nil
        guard let pin = emptiedByPick?.pin, pins.entry(pin) == nil else { return }
        endListeningAfterPick()
    }

    /// The field closed or its comment went in the hold a pick listened again in: the microphone goes off, and the
    /// other pins get their final words.
    func endListeningAfterPick() {
        guard let picked = emptiedByPick, picked.hold == inkings else { return }
        emptiedByPick = nil
        endListening()
    }

    /// The field shows what was said so far on its pin, or before any pin, with the waveform while more may come.
    func listen(into panel: LiveNotePopover) {
        guard !typedOver else { return }
        if fieldIsOwedWords { panel.startListening() }
        let heard = notePlace?.anchor.map { said(by: listenings)[$0] ?? "" } ?? saidForNoPin
        if !heard.isEmpty { panel.hear(heard) }
    }

    /// The chord was let go and the note settled: what is said goes into the note. With no note,
    /// listening stops, unless `keepingTail`: then words heard by the tail's end open one.
    func listenOnceLetGo(keepingTail: Bool = false) {
        tailMayOpenNote = note == nil && keepingTail && isListening
        if note != nil || tailMayOpenNote { listening?.released() } else { stopListening() }
        let wordsWaitedForNote = note != nil && !listenings.isEmpty && !isListening
        if wordsWaitedForNote { listeningsEnded() }
    }

    /// What `listenings` heard on each pin, in the order it was said.
    private func said(by listenings: [LiveListening]) -> [Mark.ID: String] {
        listenings.reduce(into: [:]) { said, listening in
            said.merge(listening.turns.texts(of: listening.words)) { [$0, $1].filter { !$0.isEmpty }.joined(separator: " ") }
        }
    }

    /// What was heard before any pin had the field.
    private var saidForNoPin: String {
        listenings.filter { isForNoPin($0) && !$0.words.isEmpty }.map(\.text).joined(separator: " ")
    }

    var heardWordsForNoPin: Bool { !saidForNoPin.isEmpty }

    /// Words heard: each goes to the pin the field was on when it was said. Before any pin, the first opens
    /// the note by the pointer while the chord is held and no note is up.
    func showHeard() {
        if notePlace?.anchor == nil, heardWordsForNoPin {
            showNoteOnTheVoice()
            note?.hear(saidForNoPin)
        }
        let said = said(by: listenings)
        bringBackPins(for: said)
        for (id, text) in said where pins.entry(id)?.typed == false {
            pins.write(text, on: id)
            if !text.isEmpty { veil.lift(from: [id], because: "a word was heard") }
            if id == notePlace?.anchor { note?.hear(text) }
        }
        showReturn()
    }

    /// The input's level, for the note's waveform.
    func hearLevels(_ levels: [Float]) {
        let returnWaits = returnForWords?.takenBack == false
        if !returnWaits { note?.hearLevels(levels) }
    }

    /// A listening got its final words, or could not start. The next one's recognition starts, and once none is left the
    /// words may send the pins.
    private func wordsCame() {
        takeNextTurn()
        showHeard()
        keepWordsThatBroughtPinsBack()
        undo.goneOwedWords = undo.goneOwedWords.filter { pinsOwedWords.contains($0.key) }
        dropPinsKeptForNothing()
        if !fieldIsOwedWords { note?.stopListening() }
        let returned = pressReturnThatWaited()
        if !isListening { listeningsEnded(sending: !returned) }
    }

    /// Pins that outlived their window for the words owed them, and got none, go as it did.
    private func dropPinsKeptForNothing() {
        let settled = keptForWords.subtracting(pinsOwedWords)
        keptForWords.subtract(settled)
        drop(pins.unsent.filter { settled.contains($0.id) && !$0.hasWords && $0.id != pins.open })
    }

    /// Only one recognition runs at a time, in the order the holds began.
    private func takeNextTurn() { listenings.first { !$0.isDone }?.takeTurn() }

    /// Every listening ended: with `liveInkSendWhenQuiet` the ask goes once the chord is let go, when some words went to
    /// a pin, every pin has words and none are typed, but for those an ask gave back with no field opening on them since.
    /// Words heard before the note opened wait for it.
    private func listeningsEnded(sending: Bool = true) {
        let wordsWaitForNote = note == nil && heardWordsForNoPin
        let opensNote = wordsWaitForNote && tailMayOpenNote && !isInking
        tailMayOpenNote = false
        guard !wordsWaitForNote else {
            if opensNote { settleInking(opensNote: true) }
            return
        }
        let heard = said(by: listenings.filter(\.maySend))
        listenings = []
        note?.stopListening()
        let tookReturnBack = returnForWords?.takenBack == true
        returnForWords = nil
        if sending, !tookReturnBack, Settings.shared.data.liveInkSendWhenQuiet { sendAsTalkingStopped(heard: heard) }
    }

    /// Nothing leaves from under a hand that drags its box.
    private func sendAsTalkingStopped(heard: [Mark.ID: String]) {
        guard boxes.drag == nil else { return whenHandLetsGo { $0.sendAsTalkingStopped(heard: heard) } }
        let passedOver = waitingPins.union(pins.givenBack)
        guard !isInking, note != nil, pins.goAsTalkingStops(heard: heard, waiting: passedOver) else { return }
        sendSaidPins(passingOver: passedOver)
    }

    /// A key typed in the note takes over from speech: listening ends, and the words stay the
    /// person's to edit.
    func typedInNote() {
        emptiedByPick = nil
        returnForWords = nil
        if let pin = notePlace?.anchor { veil.lift(from: [pin], because: "a letter was typed") }
        if let note { pins.type(note.content.field.stringValue, on: notePlace?.anchor) }
        splitTypingUndo()
        showReturn()
        guard isListening else { return }
        typedOver = true
        for listening in listenings where listening.turns.isEmpty { listening.turns.turn(to: nil, at: 0) }
        listening?.finish()
    }

    /// The microphone goes off, and what was heard for no pin goes. The pins still get the final words of what was said
    /// on them.
    private func endListening() { endListenings(besides: []) }

    private func endListenings(besides kept: [LiveListening]) {
        for listening in listenings where !kept.contains(where: { $0 === listening }) {
            if pinsTaking(from: listening).isEmpty {
                listening.cancel()
                listenings.removeAll { $0 === listening }
            } else {
                listening.finish()
            }
        }
        if !isListening { listenings = [] }
        takeNextTurn()
        if !fieldIsOwedWords { note?.stopListening() }
    }

    /// Ends listening as `endListening` does, and no words still to come send the pins by themselves.
    func stopListening() { stopListenings(besides: []) }

    /// The field closes or what it holds is asked. While the chord is held, what is said next waits for the next pin.
    /// Otherwise listening stops. What a hold begun after a Return that waited said goes on to the next comment.
    func stopListeningInField() {
        let saidAfterReturn = listenings.filter { $0.isAfterReturn && $0.turns.isEmpty }
        var kept = saidAfterReturn
        if isInking, let listening, !saidAfterReturn.contains(where: { $0 === listening }) {
            listening.turns.turn(to: nil, at: Date().timeIntervalSince(listening.began))
            kept.append(listening)
        }
        stopListenings(besides: kept)
        tailMayOpenNote = !isInking && !saidAfterReturn.isEmpty
    }

    private func stopListenings(besides kept: [LiveListening]) {
        returnForWords = nil
        tailMayOpenNote = false
        endListenings(besides: kept)
        for listening in listenings where !kept.contains(where: { $0 === listening }) { listening.maySend = false }
    }
}
