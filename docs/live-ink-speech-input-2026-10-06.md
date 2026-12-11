# Live ink: speech input (2026-10-06)

Status: steps 1 to 3 are built on `live-ink`. Steps 1 and 2 were tried by voice on 2026-10-06 and
worked well; step 3 passes its unit tests and has not been tried by voice.

## What it does

You talk while you draw. Your words appear in the note beside your ink as you say them, and
"this" and "that" are tied to what you were drawing when you said them. Speech is turned into words
on the Mac and never leaves it. This is the first step on speech in `docs/vision-2026-10-06.md`.

## Decided

- **On device only.** Audio never leaves the Mac, which keeps the principle that only what the
  person pointed at leaves it.
- **Apple's `SFSpeechRecognizer` first**, behind an interface that another engine can replace. It
  is the on-device recognizer that runs on macOS 15. `docs/live-ink-apis-2026-10-04.md` has its
  limits, and the options compared are in the conversation of 2026-10-06: Apple's `SpeechAnalyzer`
  (macOS 26), Parakeet through FluidAudio, WhisperKit, and cloud services.
- **Two experiments**, each with a switch, so both ways can be tried:
  1. **When listening ends:** when you let go of ⌃⌥, or when you pause after letting go.
  2. **When the ask is sent:** when you stop talking, or when you press Return.

## The parts

### 1. The transcriber, which can be replaced

`Transcriber` is a protocol: it takes audio buffers and answers timed words, partial while you speak
and final at the end. Each engine is one file that conforms to it.

The microphone is kept out of it. Every engine considered takes PCM audio, but each has its own way
of being fed. With the microphone outside, a recorded file can be fed through any engine in place of
a voice, which is how the engines are tested and compared.

```swift
struct SpokenWord { let text: String; let start: TimeInterval; let duration: TimeInterval }

protocol Transcriber: AnyObject {
    /// The format `append` takes; the microphone converts to it.
    var format: AVAudioFormat { get }
    /// Words partial so far, each time they change.
    var onWords: (([SpokenWord]) -> Void)? { get set }
    /// `hints` are words likely to be said, such as the text on the window under the ink.
    func begin(hints: [String]) throws
    func append(_ buffer: AVAudioPCMBuffer)
    /// The final words, once the audio so far is transcribed.
    func finish() async -> [SpokenWord]
    func cancel()
}
```

`AppleTranscriber` is the first engine. It sets `requiresOnDeviceRecognition`, and fails when the
Mac has no on-device model rather than sending audio to Apple. It passes the hints as
`contextualStrings`, so a word on the page, such as "Arno", can be primed before it is said. Times
come from each segment's `timestamp` and `duration`. `SpeechEngine.make` is the one place that
picks the engine.

Live ink passes no hints yet. Listening starts as the glow shows, before the first stroke, and the
window's text is read after it. Priming would mean holding the audio until the text is read, then
starting the request with it.

### 2. The microphone

`Microphone` taps `AVAudioEngine`'s input, converts each buffer to the transcriber's format, and
reports the level, which the pause check reads. It runs only while listening. macOS shows its orange
microphone dot in the menu bar for exactly that time, which is the honest sign that Vignette is
listening.

Each time it starts, `MicrophoneChoice` picks the input device, with no setting. Recording from
Bluetooth headphones switches them to the hands-free profile, which stops their music and plays it
again in low quality, so a Bluetooth default input is avoided unless it is already recording. In
order: a default input that is not Bluetooth; a Bluetooth default that another app is already
recording from, as in a call; the Mac's built-in microphone; the Bluetooth default. The rule is a
pure function over a description of the devices (`MicrophoneChoice.choose`). CoreAudio's transport
type fills in the description, and so do its process objects, which say which other apps are
recording (`kAudioProcessPropertyIsRunningInput`) and from which devices
(`kAudioProcessPropertyDevices`). That device list can be wrong: on 2026-10-23 CoreSpeech,
recording, listed the MacBook's speakers as an input. So a device counts as recorded only when an
app lists it as an input and not also as an output (`MicrophoneChoice.recordedByOtherApps`).
AirPods are two CoreAudio devices, one for input and one for output, so a call on them counts. A
headset that is one device never counts, even during a call: Vignette then listens on the
built-in microphone, which never stops the headset's music. The engine's input
is pointed at the device with `kAudioOutputUnitProperty_CurrentDevice` before its format is read.
One `[speech] microphone rule=… device=…` line says which rule decided. A device that cannot be
read or set leaves the default input, with the reason in the log.

### 3. Listening in live ink

- **Listening starts** when you press ⌃⌥, if speech is on, so a word said as the first stroke begins
  is heard.
- **Words appear in the note.** The note opens when you let go, as it does now, already holding what
  you said while drawing. After that it fills as you speak. Typing in the note stops listening: the
  keyboard wins.
- **Listening ends** by the first experiment:
  - *On release:* 0.3 s after you let go of ⌃⌥, which catches the end of the last word. The note
    opens with its usual placeholder, not "Listening…", since listening is ending as it opens.
  - *On a pause:* after you let go, once the level stays under the speech threshold for
    `ui.liveInkSpeechPause`, 1.2 s to start. The note says "Listening…" until then.
- **Sending** follows the second experiment:
  - *When you stop talking:* the ask goes as Return would send it, to the note's target.
  - *On Return:* the words wait in the note, where you can fix a misheard word first.
- **Nothing said** leaves the note as it is now, waiting for typing.

### 4. Tying words to ink

Each stroke the person draws records when it began and ended. Every ask's picture has a small
numbered badge beside each of the person's strokes, in the order they were drawn, and the ink in the
responder's JSON carries the same number as `n`. The numbers are drawn on every ask, typed or
spoken, so they never depend on when the note was typed, and the person never sees them: the badges
are only in the picture the agent gets.

A spoken note sent as it was said gets `[n]` put into its words where stroke `n` was drawn
(`SpokenNote.marked`): after the nearest "this", "that", "these", "those", "here", "there" or "it"
said within a second of the stroke, or, with none near, where the stroke began among the words. A
word takes one stroke's number at most. "Make this [1] the same size as that [2]" goes to the
agent; the note on the screen keeps the words as they were said. A note the person edited, or typed,
gets no numbers.

The responder's prompt says what `n` and `[n]` mean and not to mention them. A session's line adds
one sentence saying that each `[n]` is where the ink numbered `n` in the picture was drawn.

### 5. Permissions and the build

- **The microphone entitlement.** Vignette runs with the hardened runtime, which blocks the
  microphone unless the app has `com.apple.security.device.audio-input`. project.yml gains an
  entitlements file with that one key. This changes what every signed build may do, so it needs
  Pete's approval.
- **Usage strings.** `NSMicrophoneUsageDescription` and `NSSpeechRecognitionUsageDescription` in
  project.yml, written to `docs/voice.md`.
- **Prompts come from a press.** A "Speak while you draw" switch under Live ink in Settings raises
  macOS's microphone and speech recognition prompts when turned on, as the Live ink switch raises
  Screen Recording's. A refused permission shows a row like the Screen Recording one. Nothing asks at
  launch.

### 6. The switches

| Key | Values | Default |
|---|---|---|
| `liveInkSpeech` | on or off | off |
| `liveInkListenUntil` | `release` or `pause` | `pause` |
| `liveInkSendWhenQuiet` | on or off | on |
| `ui.liveInkSpeechPause` | seconds | 1.2 |

Settings shows the last three under the speech switch while the experiments run. Once each is
decided, its switch and key go, and the chosen behaviour stays.

## Checking it

- **Without a microphone.** `.scratch/speech-check/check <audio> [hint …]` feeds a recorded file
  through an engine and prints each word with its time; `say -o` makes the recordings, so engines
  can be compared on the same audio. Apple's recognizer needs the Speech Recognition permission even
  for a file, so its first run raises that prompt once. A debug command that feeds a file through
  live ink as if spoken is not built.
- **Unit tests.** Putting ink numbers into the words, and the pause check.
- **By voice.** Pete tries it with the microphone.
- **What to measure.** Words misheard, especially words on the page; the time from the last word to
  the words showing; and how far "this" falls from its stroke in time.

## Steps

1. The transcriber, the Apple engine, the microphone, and the file check. Done.
2. Listening in live ink: words in the note, and both experiments. Done.
3. Tying words to ink, and the session route. Done.
4. Words on the page as hints: read the window as the glow shows, hold the audio until its words are
   in, and start recognition with the most useful 100. Without the hint, "Arno" was heard as
   "the RO"; with it, as "Arno".
