import AppKit

/// What live ink hears, shown in the note: the words, and the waveform while it listens.
extension LiveNotePopover {
    /// Shows what the person is saying, until they type: a word typed is theirs to keep. While the
    /// waveform shows, the words come a letter at a time.
    func hear(_ words: String) {
        guard let voice, !sent, !closing else { return put(words) }
        voice.hear(words)
    }

    /// No words typed or heard.
    var isEmpty: Bool { content.field.stringValue.allSatisfy(\.isWhitespace) }

    /// It has the keys and no words, and no `@` lists sessions, so what is said can fill it.
    var waitsForWords: Bool { hasKeys && canSearchFromMessage && search.open == nil && isEmpty }

    /// Live ink is listening into the empty note: the waveform stands where the words will go, and the
    /// prompt fades for it. One still folding away from the listening before goes.
    func startListening() {
        guard voice?.listening != true, !sent, !closing, isEmpty else { return }
        dropVoice()
        let voice = NoteVoice(content: content)
        voice.onResize = { [weak self] in self?.refit() }
        voice.onDone = { [weak self, weak voice] in
            guard let self, let voice, self.voice === voice else { return }
            self.voice = nil
            self.content.showsListening(false, duration: Self.focusFade * Settings.shared.motionScale)
            self.showPlaceholder()
        }
        self.voice = voice
        content.showsListening(true, duration: Self.focusFade * Settings.shared.motionScale)
        showPlaceholder()
    }

    /// The input's level while live ink listens, for the waveform.
    func hearLevels(_ levels: [Float]) { voice?.add(levels: levels) }

    /// Listening ended: the last words show, and the waveform folds into the caret.
    func stopListening() { voice?.end() }

    func dropVoice() {
        voice?.cancel()
        voice = nil
    }

    /// The field goes to another pin: the waveform goes at once, since what it still shows is the last pin's.
    func dropWaveform() {
        guard voice != nil else { return }
        dropVoice()
        content.showsListening(false, duration: 0)
    }

    /// Puts `words` in the field, the caret after them.
    func put(_ words: String) {
        guard !sent, !closing else { return }
        search.end()
        messageNumber += 1
        replaceWords(with: words)
        hanging.panel.forgetUndo()
        caret = nil
        (content.field.currentEditor() as? NSTextView)?.setSelectedRange(NSRange(location: (words as NSString).length, length: 0))
        refit()
    }
}
