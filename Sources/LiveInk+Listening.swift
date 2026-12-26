import Foundation

extension LiveInk {
    /// The listening under way, with the microphone on. Those before it may still be getting their final words.
    var listening: LiveListening? { listenings.last { !$0.finishing } }

    /// Words may still come: from the listening under way, or from one getting its final words.
    var isListening: Bool { listenings.contains { !$0.isDone } }

    /// At most this many listenings wait for their words at once, which bounds the sound kept for them
    /// (`KeptSound.mostBytes` each, but for the first). A hold past it is not heard.
    static let mostListenings = 4

    /// Starts listening, with speech on, as the pointer field shows: the chord on its way to a shortcut
    /// shows no field, so it never turns the microphone on either.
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
        if typedOver || returnWaits {
            listening.turns.turn(to: nil, at: 0)
        } else if note != nil, let id = notePlace?.anchor {
            turnSpeech(to: id, at: listening.began)
        }
        if !typedOver { note?.startListening() }
    }

    /// The field is on pin `id`, so what is said from `time` on goes there, or nowhere while the field's words are the
    /// person's, and so does what was heard before any pin. A pin whose typed words were all deleted takes speech
    /// again, without what was said on it before.
    func turnSpeech(to id: Mark.ID, at time: Date) {
        guard !listenings.isEmpty else { return }
        if !typedOver, pins.takeSpeech(on: id) { listenings.forEach { $0.turns.forget(id) } }
        for listening in listenings where listening.turns.isEmpty || listening.heard(at: time) {
            listening.turns.turn(to: typedOver ? nil : id, at: time.timeIntervalSince(listening.began))
        }
    }

    /// A pin placed or opened with the keys held is listened to, though typing ended the listening before.
    func listenForNextPin() {
        emptiedByPick = nil
        guard isInking, chordShowsField else { return }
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
        let keysAreHeld = isInking && releaseWatch == nil && chordShowsField && picked.hold == inkings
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

    /// The unsent pins that take what `listening` hears, less those whose words are now typed.
    private func pinsTaking(from listening: LiveListening) -> Set<Mark.ID> {
        listening.turns.takers.filter { pins.entry($0)?.typed == false }
    }

    /// Whether the field's pin, or the comment by the pointer, is still to get its final words.
    private var fieldIsOwedWords: Bool {
        guard let pin = notePlace?.anchor else { return listenings.contains { !$0.isDone && $0.turns.isEmpty } }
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
        if waiting == nil { Log.write("[live-ink] return waits for the last words") }
        returnForWords = ReturnForWords(command: command || waiting?.command == true)
        listening?.finish()
        return true
    }

    /// Presses the Return that waited, once the words it needs are in. Answers whether it did.
    private func pressReturnThatWaited() -> Bool {
        guard let waiting = returnForWords, !waiting.takenBack, !returnIsOwedWords(command: waiting.command) else { return false }
        returnForWords = nil
        pressReturn(command: waiting.command)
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
        listenings.filter { $0.turns.isEmpty && !$0.words.isEmpty }.map(\.text).joined(separator: " ")
    }

    var heardWordsForNoPin: Bool { !saidForNoPin.isEmpty }

    /// Words heard: each goes to the pin the field was on when it was said. Before any pin, the first opens
    /// the note by the pointer while the chord is held and no note is up.
    func showHeard() {
        if notePlace?.anchor == nil, heardWordsForNoPin {
            showNoteOnTheVoice()
            note?.hear(saidForNoPin)
        }
        for (id, text) in said(by: listenings) where pins.entry(id)?.typed == false {
            pins.write(text, on: id)
            if !text.isEmpty { veil.lift(from: [id], because: "a word was heard") }
            if id == notePlace?.anchor { note?.hear(text) }
        }
        showReturn()
    }

    /// The input's level, for the note's waveform and for the pointer field, which shows the voice
    /// from the moment listening starts.
    func hearLevels(_ levels: [Float]) {
        note?.hearLevels(levels)
        surfaces.forEach { $0.overlay.hearVoice(levels) }
    }

    /// A listening got its final words, or could not start. The next one's recognition starts, and once none is left the
    /// words may send the pins.
    private func wordsCame() {
        takeNextTurn()
        showHeard()
        if !fieldIsOwedWords { note?.stopListening() }
        let returned = pressReturnThatWaited()
        if !isListening { listeningsEnded(sending: !returned) }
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
        let sendsNow = sending && !tookReturnBack && Settings.shared.data.liveInkSendWhenQuiet && !isInking && note != nil
        let passedOver = waitingPins.union(pins.givenBack)
        if sendsNow, pins.goAsTalkingStops(heard: heard, waiting: passedOver) { sendSaidPins(passingOver: passedOver) }
    }

    /// A key typed in the note takes over from speech: listening ends, and the words stay the
    /// person's to edit.
    func typedInNote() {
        emptiedByPick = nil
        returnForWords = nil
        if let pin = notePlace?.anchor { veil.lift(from: [pin], because: "a letter was typed") }
        if let note { pins.type(note.content.field.stringValue, on: notePlace?.anchor) }
        showReturn()
        guard isListening else { return }
        typedOver = true
        for listening in listenings where listening.turns.isEmpty { listening.turns.turn(to: nil, at: 0) }
        listening?.finish()
    }

    /// The microphone goes off, and what was heard for no pin goes. The pins still get the final words of what was said
    /// on them.
    private func endListening() { endListenings(besides: nil) }

    private func endListenings(besides kept: LiveListening?) {
        for listening in listenings where listening !== kept {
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
    func stopListening() { stopListenings(besides: nil) }

    /// The field closes or what it holds is asked. While the chord is held, what is said next waits for the next pin.
    /// Otherwise listening stops.
    func stopListeningInField() {
        let thisHold = isInking ? listening : nil
        thisHold?.turns.turn(to: nil, at: thisHold.map { Date().timeIntervalSince($0.began) } ?? 0)
        stopListenings(besides: thisHold)
    }

    private func stopListenings(besides kept: LiveListening?) {
        returnForWords = nil
        tailMayOpenNote = false
        endListenings(besides: kept)
        for listening in listenings where listening !== kept { listening.maySend = false }
    }
}
