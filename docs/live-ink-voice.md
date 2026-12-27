# Live ink's voice in the comment field

With `liveInkSpeech` on, the note shows what the person says while they say it, after a waveform
that stands where the caret will be. `docs/live-ink-note.md` has the rest of listening: when it starts
and ends, typing over it, and what the agent gets.

| Part | Where |
| --- | --- |
| Opening the note while the chord is held | `LiveInk+Listening.swift` (`showHeard`, `listen(into:)`) |
| Which pin each word goes to | `SpokenTurns.swift` |
| The note by the pointer, before any pin | `LiveInk+Note.swift` (`showNoteOnTheVoice`, `noteMayMove`), `LiveNotePopover+Place.swift` (`pointerPlace`) |
| The pointer field's light following the voice | `PointerFieldMotion.swift` (`hear`, `voice`), `PointerField.swift` (`ringVoice`) |
| The note's side: starting, words, levels, the end | `LiveNotePopover+Voice.swift` |
| The waveform, the letters and the levels, as pure values | `VoiceCaret.swift` (`VoiceCaret`, `HeardLetters`, `VoiceLevels`) |
| Drawing them in the note | `LiveNoteVoice.swift` (`NoteVoice`, `VoiceCaretView`, `NoteWordsLayout`) |
| The input's level | `Microphone.swift` (`levels(of:)`) |
| The sound of a hold whose recognition waits for the one before | `Microphone.swift` (`KeptSound`), `LiveListening.swift` (`takeTurn`) |
| Tests | `Tests/VoiceCaretTests.swift`, `Tests/LiveInkTests+Voice.swift`, `Tests/SpokenTurnsTests.swift`, `Tests/LiveInkListeningTests.swift`, `Tests/LiveInkQuickHoldsTests.swift`, `Tests/LiveInkReturnForWordsTests.swift` |

## Opening while the chord is held

From the moment live ink listens, the pointer field's light follows the voice: the lamp grows
brighter and wider with the input's level, by `ui.liveInkLampVoice` (0.8), and settles over about
0.45 s once the sound stops.

The first word heard opens the note without the keys, `ui.liveInkNoteClearance` (40 pt) from the
pointer, to its right where it fits, then its left, below or above. The chord alone opens nothing,
since the person may be about to place a pin in silence. When the pointer comes within half that
distance of the note, the note slides out of its way on a spring and keeps its side while it fits.

A pin placed moves the note to it with its words, or opens the field there when nothing has been heard
yet. A pin clicked that has words already keeps them, and the words heard go. The note takes the keys once it hangs from a pin, or at the chord's release. Words heard over an open
menu open no note until the release, which closes the menu first. A tooltip or a floating panel does not hold the note back.
While it listens the words but the newest show at full strength, keys or not, and the empty note shows no prompt.
The waveform shows only on a comment that is still to get words, so the words of a pin the field has left bring none.

Let go with words and no pin, and the note stays by the pointer with the keys and the words. It
sends nothing on its own: `liveInkSendWhenQuiet` waits for a pin. Return asks about the window under
the point the note hangs from, with that window's picture, no pins, and the point as `pointer`
in the ask's JSON (`LivePacket.message`). Vignette's overlays and note never count, but its titled
windows, such as Settings, do, so with the pointer on the note it is the window under the note, and
with no window there, the desktop. The answer's conversation takes the note's place, and its marks
go on that window. To an agent session, Return sends a card of that window with the words and no
pins. With no words left, Return closes the note. A pin placed on a later hold takes the note and its
words. Esc closes the note, and one Esc stops its ask with no
note to reopen. With no pin and no note, listening runs 0.3 s past the release, and words heard by
then open the note by the pointer; once words are heard, Esc in that time stops it. With nothing
heard and no pin, nothing opens. When inking is cut short, by sleep or a screen change, or the stack
or the annotator comes up, a note by the pointer closes.

## Limits

Words past the note's five lines are cut off, and the waveform with them.
