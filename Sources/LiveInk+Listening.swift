import Foundation

extension LiveInk {
    /// Starts listening, with speech on, as the pointer field shows: the chord on its way to a shortcut
    /// shows no field, so it never turns the microphone on either.
    func listen() {
        // A listening still finishing that heard nothing ends now, so this hold is heard from its start.
        // One that heard words is waited for, since they may be the note's.
        if let listening, listening.finishing, listening.words.isEmpty { stopListening() }
        guard listening == nil else { return }
        heardBeforeNote = nil
        let settings = Settings.shared.data
        guard settings.liveInkSpeech else { speechProblem = nil; return }
        guard SpeechPermission.granted else {
            Log.write("[speech] not listening: the microphone or speech recognition is not allowed")
            speechProblem = Self.speechNotice
            return
        }
        guard let transcriber = SpeechEngine.make() else {
            Log.write("[speech] error no recognizer for \(Locale.current.identifier)")
            speechProblem = AppleTranscriber.noModel
            return
        }
        listen(through: transcriber)
    }

    func listen(through transcriber: Transcriber) {
        speechProblem = nil
        let listening = LiveListening(transcriber: transcriber, keysDown: keysDown)
        listening.onWords = { [weak self] words in self?.heard(words) }
        listening.onLevels = { [weak self] levels in self?.hearLevels(levels) }
        listening.onFinished = { [weak self, weak listening] words in
            guard let self, let listening, self.listening === listening else { return }
            self.doneListening(words, listensAgain: listening.pressedWhileFinishing)
        }
        listening.start { [weak self, weak listening] failure in
            Log.write("[speech] error \(failure.detail)")
            guard let self, let listening, self.listening === listening else { return }
            self.listening = nil
            self.tailMayOpenNote = false
            self.note?.stopListening()
            self.speechProblem = failure.reason
        }
        self.listening = listening
        typedOver = note.map { !$0.isEmpty } ?? false
        spokenTurns = SpokenTurns()
        if note != nil, let id = notePlace?.anchor { turnSpeech(to: id, at: 0) }
        if !typedOver { note?.startListening() }
    }

    /// The field is on pin `id`, so what is said from `time` on goes there, or nowhere while the field's words are the
    /// person's. A pin whose typed words were all deleted takes speech again, without what was said on it before.
    func turnSpeech(to id: Mark.ID, at time: TimeInterval) {
        guard !typedOver else { return spokenTurns.turn(to: nil, at: time) }
        if pins.takeSpeech(on: id) { spokenTurns.forget(id) }
        spokenTurns.turn(to: id, at: time)
    }

    /// A pin placed or opened with the keys held is listened to, though typing ended the listening before.
    func listenForNextPin() {
        guard isInking, chordShowsField else { return }
        if let listening {
            if listening.finishing { listening.pressedAgain() }
        } else {
            listen()
        }
    }

    /// The field shows what was said so far on its pin, or before any pin, with the waveform.
    func listen(into panel: LiveNotePopover) {
        guard let listening, !typedOver else { return }
        panel.startListening()
        let onPin = notePlace?.anchor.flatMap { spokenTurns.texts(of: listening.words)[$0] } ?? ""
        let heard = spokenTurns.isEmpty ? listening.text : onPin
        if !heard.isEmpty { panel.hear(heard) }
    }

    /// The chord was let go and the note settled: what is said goes into the note. With no note,
    /// listening stops, unless `keepingTail`: then words heard by the tail's end open one.
    func listenOnceLetGo(keepingTail: Bool = false) {
        tailMayOpenNote = note == nil && keepingTail && listening != nil
        if note != nil || tailMayOpenNote { listening?.released() } else { stopListening() }
        if note != nil, let heard = heardBeforeNote { doneListening(heard) }
    }

    /// Words heard: each goes to the pin the field was on when it was said. Before any pin, the first opens
    /// the note by the pointer while the chord is held and no note is up.
    func heard(_ words: [SpokenWord]) {
        guard !spokenTurns.isEmpty else {
            guard !typedOver else { return }
            if !words.isEmpty { showNoteOnTheVoice() }
            note?.hear(LiveListening.text(of: words))
            return
        }
        for (id, text) in spokenTurns.texts(of: words) where pins.entry(id)?.typed == false {
            let isInField = id == notePlace?.anchor
            guard !isInField || !typedOver else { continue }
            pins.write(text, on: id)
            if !text.isEmpty { veil.lift(from: [id], because: "a word was heard") }
            if isInField { note?.hear(text) }
        }
        showReturn()
    }

    /// The input's level, for the note's waveform and for the pointer field, which shows the voice
    /// from the moment listening starts.
    func hearLevels(_ levels: [Float]) {
        note?.hearLevels(levels)
        surfaces.forEach { $0.overlay.hearVoice(levels) }
    }

    /// Words were heard before any pin had the field: in the listening under way, or in one that ended
    /// before the note opened.
    var heardWordsForNoPin: Bool { spokenTurns.isEmpty && (listening?.words.isEmpty == false || heardBeforeNote?.isEmpty == false) }

    /// Listening ended: the final words replace the partial ones, and with `liveInkSendWhenQuiet` the
    /// ask goes once the chord is let go, when some words went to a pin, every pin has words and none are typed,
    /// but for those an ask gave back with no field opening on them since. Words heard before the note opened
    /// wait for it. With `listensAgain`, a pin was placed or a hold began while they were
    /// finishing, and it listens once they are in place. With no note for them, it does not: listening
    /// again would drop the words waiting for one.
    func doneListening(_ words: [SpokenWord], listensAgain: Bool = false) {
        listening = nil
        heardBeforeNote = nil
        let opensNote = tailMayOpenNote && !isInking && !words.isEmpty
        tailMayOpenNote = false
        guard note != nil || !spokenTurns.isEmpty else {
            heardBeforeNote = words
            if opensNote { settleInking(opensNote: true) }
            return
        }
        defer { if listensAgain, isInking, chordShowsField { listen() } }
        if spokenTurns.isEmpty, let id = notePlace?.anchor { turnSpeech(to: id, at: 0) }
        if !words.isEmpty { heard(words) }
        note?.stopListening()
        let sendsNow = Settings.shared.data.liveInkSendWhenQuiet && !isInking && note != nil
        let passedOver = waitingPins.union(pins.givenBack)
        if sendsNow, pins.goAsTalkingStops(heard: spokenTurns.texts(of: words), waiting: passedOver) { sendSaidPins(passingOver: passedOver) }
    }

    /// A key typed in the note takes over from speech: listening ends, and the words stay the
    /// person's to edit.
    func typedInNote() {
        if let pin = notePlace?.anchor { veil.lift(from: [pin], because: "a letter was typed") }
        if let note { pins.type(note.content.field.stringValue, on: notePlace?.anchor) }
        showReturn()
        guard let listening else { return }
        typedOver = true
        listening.finish()
    }

    /// Stops listening and drops what was heard.
    func stopListening() {
        note?.stopListening()
        listening?.cancel()
        listening = nil
        heardBeforeNote = nil
        tailMayOpenNote = false
    }
}
