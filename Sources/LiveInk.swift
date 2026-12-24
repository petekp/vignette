import AppKit

/// Live ink: comment pins placed straight on the screen, over any app, while Control and Option are
/// held (docs/live-ink.md). A click drops a pin and a drag draws an area with its pin (`LivePins`). The
/// comment field opens on it at once, and Return there asks `LiveResponder` about the pins or sends them
/// to a session. The answer is drawn on the screen as marks in the agent's colour. The marks stay where
/// they are, on the Space they were put on, until they are closed or cleared, live ink is turned off, or
/// Vignette quits.
@MainActor
final class LiveInk {
    /// The chord is held and the active Space's surfaces take presses.
    var isInking = false
    /// One per screen per Space that has marks, and the active Space's while inking.
    var surfaces: [Surface] = []
    /// The surfaces taking presses: the active Space's when the chord went down.
    var inking: [Surface] = []
    var chord: ModifierChord?
    private var observers: [(NotificationCenter, Any)] = []
    let ownMenus = LiveMenus.Own()
    /// Runs out the pointer field's delay after the chord goes down.
    var fieldTimer: Timer?
    /// The chord shows the pointer field on the surfaces taking ink: its delay passed, or a press came.
    var chordShowsField = false
    /// Runs while a press outlives the chord, until the button is up: inking ends then.
    var releaseWatch: Timer?
    /// Takes the pointer's events while inking, so no app hears them (`LiveInkTap`).
    var tap: LiveInkTap?
    /// Asked when the chord goes down: false while the stack or the annotator holds the screen, which
    /// the raised overlays would cover and take presses from.
    let mayInk: () -> Bool

    let responders = LiveResponders()
    /// The marks drawn on an app's window, which stay on it (docs/live-ink-step3-2026-10-05.md). The
    /// surfaces keep the rest: marks drawn where no window is.
    let windows = LiveWindows()
    /// The working sessions Send can reach, newest first, as the candidates found so far: once from
    /// the kept lists, then again as each client's fresh answer arrives.
    var listSessions: ((@escaping (DestinationChoice.Candidates) -> Void) -> Void)?
    /// Send's kept pick while it holds, which a note starts on when it is newer than the note before.
    var keptPick: (() -> DestinationChoice.KeptPick?)?
    /// Where the cards of Vignette's own stack are, in global top-left points.
    var cardFrames: (() -> [CGRect])?
    /// Sends a note to a session through Send, as the card it becomes, which calls the session `title`,
    /// and answers on the main thread with the request and the session it reached, or why it was refused.
    var sendNote: ((NoteCard, AgentDestination, _ title: String, _ message: String,
                    @escaping (Result<SentNote, ScreenshotRequests.Refusal>) -> Void) -> Void)?
    typealias SentNote = (request: String, session: AgentDestination)
    /// Withdraws a note sent to a session that is still in its grace (Don't send), by its request id.
    var unsendNote: ((String) -> Void)?
    /// The × that dismisses an answer, shown while the pointer is over its note, and the ask it ends.
    var dismissButton: LiveDismissButton?
    var dismissing: LiveAsks.Ask.ID?
    /// Each answer's actions, under its reply while it is on the screen, by its ask.
    var actionsPanels: [LiveAsks.Ask.ID: LiveAnswerActions] = [:]
    var pointerWatch: [Any] = []
    var replyWatch: NSObjectProtocol?
    var focusRun: FocusRun?
    /// The packet for the ink the note is open on, captured when it opened, so its text can move
    /// the note clear of the window's text and the ask need not capture again.
    var prepared: (ink: Set<Mark.ID>, plan: LivePacket.Plan, packet: Task<LivePacket, Error>, glance: Task<LivePacket.Glance?, Never>)?
    /// A key or another modifier cut the chord short, as the start of a shortcut.
    var chordInterrupted = false
    /// The comment field: on the pin `pins.open` names, or by the pointer for words heard before any pin.
    var note: LiveNotePopover?
    /// Where the note hangs, in global top-left points, from the mark its `anchor` names, or by the pointer.
    var notePlace: PopoverPlace?
    /// Listening to the person while the chord is held, with speech on. It can span several presses of the
    /// chord, and several pins (`spokenTurns`).
    var listening: LiveListening?
    /// Why speech cannot listen, or nil when it can. A note says so in its prompt.
    var speechProblem: String? {
        didSet { note?.speechProblem = speechProblem }
    }
    /// The field's words are the person's to keep: typed, or on its pin before the field opened there, so
    /// what they say no longer replaces them.
    var typedOver = false
    /// Which pin each word `listening` hears goes to.
    var spokenTurns = SpokenTurns()
    /// What a listening that reached its limit before the note opened heard, for the note to take.
    var heardBeforeNote: [SpokenWord]?
    /// The chord was let go with no pin and no note, and listening runs on for `ListeningEnd.tail`:
    /// words it hears open the note by the pointer.
    var tailMayOpenNote = false
    /// When the chord last went down, which the log counts the first sound from.
    var keysDown = Date()
    /// Each note asked in, by its ask, on screen until the conversation has taken its place, or until
    /// it fades with nothing to take it.
    private var handing: [LiveAsks.Ask.ID: LiveNotePopover] = [:]
    /// The conversation that takes a note's place, once the note has settled into its look.
    private var handingTo: [LiveAsks.Ask.ID: Mark.ID] = [:]
    /// Who each ask goes to: the agent, and how the conversation's row names it.
    private(set) var answerers: [LiveAsks.Ask.ID: (agent: AgentClient, name: String?)] = [:]
    /// What each ask to the responder sends, from when its packet came until the asks before it end
    /// (`LiveAsks.Effect.send`).
    private var held: [LiveAsks.Ask.ID: LiveResponder.Ask] = [:]
    /// Esc, held while `LiveEscape` has a step for it, with the chord's modifiers while it is held.
    var escapeKey: (key: HotKey, modifiers: UInt32)?
    /// Watches for the Esc that cancelled the hold to come up. Until it does, its repeats go nowhere.
    var escapeRepeats: Timer?
    /// Keeps Esc live ink's from the chord's release until the person goes elsewhere.
    var escapeAfterRelease: LiveEscapeAfterRelease?
    /// Lets the note's field take keys typed with the chord held (`holdKeyTap`), and whether it ended itself
    /// since the chord last went down.
    var keyTap: LiveKeyTap?
    var keyTapEnded = false
    /// The pins placed and not sent, and the sent ones whose ask is still up. The one with the field is `pins.open`.
    var pins = LivePins()
    /// The press under way while inking, which places a pin or opens one.
    var press: Press?
    /// When the person turned to the pin the field is on: the press that placed or clicked it, or Return.
    var turnedAt = Date()
    /// This hold placed a pin or opened one, or the person pressed on the field, so its keys are the field's.
    var holdUsesNote = false
    /// The note is sent because the person stopped talking (`liveInkSendWhenQuiet`).
    var sendingOnRelease = false
    /// The target the note before was sent to, and when, which the next note starts from.
    var lastTarget: LiveNotePopover.Sent?
    /// The asks since the screen was last cleared, and each mark's part in them.
    var asks = LiveAsks()
    /// An answer's steps still to show, each a mark and its label, and the window they go on. One is
    /// on the screen, and a click on it shows the next, while `stepClicks` listens.
    private var steps: [[Mark]] = []
    private var stepsAsk: LiveAsks.Ask.ID?
    private var stepsWindow: CGWindowID?
    /// The steps answer a picture of an area, so each goes on the window under it.
    private var stepsOnTheirWindows = false
    /// What each step's mark points at, and where the mark was then, so a click on the thing counts
    /// as well as one on the mark, wherever its window has moved it since.
    private var stepTargets: [Mark.ID: (target: CGRect, at: CGPoint)] = [:]
    private var stepClicks: Any?
    var tourRunning: Bool { focusRun != nil || stepClicks != nil }
    /// Marks that draw themselves on at the next `showMarks`.
    var drawingOn = Set<Mark.ID>()
    /// The answer's shapes whose window was dark behind them when it was captured, which are drawn
    /// as light on dark (`LightMarkLayer`).
    private var overDark = Set<Mark.ID>()
    /// The answer's mark a click where the pointer is would make the person's, shown while inking.
    var preview: Mark.ID?

    /// One screen on one Space: the overlay there and the marks on it, in global top-left points at
    /// 1 px per pt, the newest last. A mark that crosses onto another screen of the same Space is on
    /// that screen's surface too, under the same id.
    @MainActor
    final class Surface {
        let overlay: LiveInkOverlay
        var marks: [Mark] = []

        init(_ overlay: LiveInkOverlay) { self.overlay = overlay }
    }

    var isOn: Bool { chord != nil }

    /// Every mark, on every Space and window, once each, where it was last shown.
    var marks: [Mark] { screenMarks + windows.marks.map(\.mark) }

    /// The marks on screen now, the person's by number: a mark on a window is left
    /// out while its window is away, minimised or set aside.
    var shownMarks: [Mark] {
        var seen = Set<Mark.ID>()
        return inDrawnOrder(windows.marks.filter(\.shown).map(\.mark) + surfacesInSight.flatMap(\.marks).filter { seen.insert($0.id).inserted })
    }

    /// The surfaces on the Space the person sees. A surface on another Space keeps its marks out of sight.
    var surfacesInSight: [Surface] { surfaces.filter(\.overlay.isOnActiveSpace) }

    /// `marks` with the person's pins by number, and the rest after them in the order given. The windows'
    /// marks come window by window, in no order.
    private func inDrawnOrder(_ marks: [Mark]) -> [Mark] {
        let number = { (index: Int) in marks[index].livePin?.number ?? .max }
        return marks.indices.sorted { (number($0), $0) < (number($1), $1) }.map { marks[$0] }
    }

    /// Set-aside marks that were on no window (`setAside`), which come back from here.
    private var asideOnScreen: [Mark] = []
    private var screenMarks: [Mark] {
        var seen = Set<Mark.ID>()
        return surfaces.flatMap(\.marks).filter { seen.insert($0.id).inserted }
    }

    init(mayInk: @escaping () -> Bool) {
        self.mayInk = mayInk
        windows.onGone = { [weak self] ids in self?.forget(ids) }
        windows.drawnExtent = { [weak self] mark in self.flatMap { Self.drawnExtent(of: mark, sizes: $0.answerSizes) } }
        InkBackdrop.shared.isNearInk = { [weak self] in self?.pointerIsOnInk(reach: Self.backdropReach) ?? false }
        let observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, true, 0) { [weak self] _, _ in
            MainActor.assumeIsolated {
                self?.bringNoteBack()
                self?.holdEscape()
                self?.holdKeyTap()
            }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
    }

    func setOn(_ on: Bool) {
        guard on != isOn else { return }
        if on {
            checkResponder()
            LivePacket.warmUp()
            InkMarkLayer.warmUp(scale: NSScreen.main?.backingScaleFactor ?? 2)
            chord = makeChord()
            let workspace = NSWorkspace.shared.notificationCenter
            observers = [
                (NotificationCenter.default, NotificationCenter.default.addObserver(
                    forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.screensChanged() }
                }),
                (workspace, workspace.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.spaceChanged() }
                }),
            ] + [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification].map { name in
                // No release comes once the Mac sleeps or the person switches user, so inking ends here.
                (workspace, workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { if self?.isInking == true { self?.cutInkingShort(because: name.rawValue) } }
                })
            }
        } else {
            if isInking { stopInking(because: "live ink turned off") }
            endConversation()
            chord = nil
            for (center, observer) in observers { center.removeObserver(observer) }
            observers = []
            surfaces.forEach { $0.marks = [] }
            overMenus = []
            pinsAfterMenus = [:]
            asideOnScreen = []
            showMarks()
            surfaces.forEach { $0.overlay.close(after: LiveMarksLayer.removalFade) }
            surfaces = []
            windows.removeAll()
        }
        Log.write("[live-ink] \(on ? "on" : "off")")
    }

    /// Takes the pair chosen under Live Ink. The marks stay; a press under way ends.
    func takeChord() {
        guard isOn else { return }
        if isInking { cutInkingShort(because: "the chord changed") }
        chord = makeChord()
        Log.write("[live-ink] chord \(Settings.shared.data.liveInkChordChoice.glyphs)")
    }

    private func makeChord() -> ModifierChord {
        ModifierChord(Settings.shared.data.liveInkChordChoice.flags, tag: "live-ink", name: "the chord") { [weak self] change in
            self?.chordChanged(change)
        }
    }

    /// Reads `points`, in global top-left points, as a press, its drags and its release on the active Space,
    /// as the debug command does, whether the stack or the annotator is up or not.
    @discardableResult
    func take(_ points: [CGPoint]) -> Outcome {
        guard let first = points.first else { return .nothing }
        _ = activeSurfaces()
        pressed(at: first)
        points.dropFirst().forEach(dragged(to:))
        let outcome = released()
        closeEmpty(fade: LiveMarksLayer.removalFade)
        return outcome
    }

    /// Takes every mark off the screen, and says how many there were.
    @discardableResult
    func clear() -> Int {
        let count = marks.count
        endConversation()
        for surface in surfaces { surface.marks = [] }
        overMenus = []
        pinsAfterMenus = [:]
        asideOnScreen = []
        windows.removeAll()
        showMarks()
        closeEmpty(fade: LiveMarksLayer.removalFade)
        Log.write("[live-ink] cleared \(count)")
        return count
    }

    /// The marks and the pointer field drawn again in the current settings.
    func applyTweaks() {
        windows.restyle()
        showMarks()
        holdField()
    }

    var stateJSON: [String: Any] {
        [
            "on": isOn,
            "inking": isInking,
            "chord": chord?.isHeld ?? false,
            "listening": listening != nil,
            "surfaces": surfaces.map { surface -> [String: Any] in
                [
                    "frame": StateReport.topLeft(surface.overlay.frame, primaryHeight: StateReport.primaryHeight),
                    "activeSpace": surface.overlay.isOnActiveSpace,
                    "marks": surface.marks.count,
                ]
            },
            "marks": marks.map { mark -> [String: Any] in
                let extent = mark.shapeExtent ?? LiveAnswerLayout.noteBox(mark, sizes: answerSizes)
                let frame = extent.map { [$0.minX, $0.minY, $0.width, $0.height].map { Int($0.rounded()) } } ?? []
                return ["id": mark.id.uuidString, "type": mark.kind.rawValue, "frame": frame, "agent": mark.agent,
                        "shown": shownMarks.contains { $0.id == mark.id }, "window": windows.window(of: mark.id).map { Int($0) } ?? NSNull()]
            },
            "windows": windows.stateJSON,
            "new": newInk.count,
            "pins": pinsJSON,
            "steps": stepClicks == nil ? 0 : steps.count + 1,
            "focus": focusRun.map { run -> Any in
                ["stop": run.index + 1, "stops": run.stops.count, "zoom": run.stops.indices.contains(run.index) && run.stops[run.index].first?.focus?.zoom == true]
            } ?? NSNull(),
            "note": note?.globalFrame.map { [$0.minX, $0.minY, $0.width, $0.height].map { Int($0.rounded()) } } ?? NSNull(),
            "noteKeys": note?.hasKeys ?? false,
            "keyTap": keyTap != nil,
            "noteSessions": note?.sessionCount ?? NSNull(),
            "noteTargetSession": note?.target.session?.id ?? NSNull(),
            "noteShown": note?.isShown ?? false,
            "reply": asks.newest.flatMap(shownReply(of:)).map { [$0.note.minX, $0.note.minY, $0.note.width, $0.note.height].map { Int($0.rounded()) } } ?? NSNull(),
            "actions": newestPanel.map { panel -> Any in
                panel.buttons.map { ["title": $0.title, "frame": [$0.frame.minX, $0.frame.minY, $0.frame.width, $0.frame.height].map { Int($0.rounded()) }] }
            } ?? NSNull(),
            "replyField": newestPanel?.fieldFrame.map { [$0.minX, $0.minY, $0.width, $0.height].map { Int($0.rounded()) } } ?? NSNull(),
            "replyCancel": newestPanel?.cancelFrame.map { [$0.minX, $0.minY, $0.width, $0.height].map { Int($0.rounded()) } } ?? NSNull(),
            "dismiss": dismissButton.map { button -> Any in StateReport.topLeft(button.frame, primaryHeight: StateReport.primaryHeight) } ?? NSNull(),
            "noteTarget": note.map { panel -> Any in panel.target.responder.map { "responder \($0.rawValue)" } ?? "session" } ?? NSNull(),
            "responders": responders.stateJSON,
            "pair": Settings.shared.data.liveInkChordChoice.glyphs,
            "escape": (escapeRepeats == nil ? LiveEscape.next(escapeSnapshot)?.rawValue : nil) ?? NSNull(),
            "escapeHeld": escapeKey != nil,
            "escapeAfterRelease": escapeAfterRelease != nil,
            "ask": asks.newest.map(\.stateJSON) ?? NSNull(),
            "asks": asks.asks.map(\.stateJSON),
            "queued": asks.queued.count,
        ]
    }

    /// The buttons of the newest answer that has them.
    private var newestPanel: LiveAnswerActions? {
        asks.asks.reversed().lazy.compactMap { self.actionsPanels[$0.id] }.first
    }

    // MARK: Marks

    /// Pins placed over a menu. A window's marks are drawn just above it, under the menu, and a
    /// surface rests under menus too, so these stay on the screen's surfaces, kept above the menu, until
    /// it has closed (`pinOverMenus`).
    var overMenus: Set<Mark.ID> = []
    /// The window under each pin placed over a menu, which it goes onto, where it is, once the menu has
    /// closed. One placed where there is no window stays on its surface.
    var pinsAfterMenus: [Mark.ID: CGWindowID] = [:]

    /// Puts the pins placed over a menu on the windows under them, and lets the surfaces that kept
    /// them above the menu down.
    func pinOverMenus() {
        surfaces.forEach { $0.overlay.keepAboveMenus(false) }
        guard !overMenus.isEmpty else { return }
        let held = pinsAfterMenus
        let drawnOver = overMenus.count
        overMenus = []
        pinsAfterMenus = [:]
        let pins = screenMarks.compactMap { mark in held[mark.id].flatMap(windows.target(id:)).map { (mark: mark, target: $0) } }
        let pinned = Set(pins.map(\.mark.id))
        for surface in surfaces {
            surface.marks.removeAll { pinned.contains($0.id) }
            surface.overlay.marks.handOff(pinned)
        }
        windows.pin(pins)
        showMarks()
        closeEmpty(fade: 0)
        Log.write("[live-ink] pinned \(pins.count) of \(drawnOver) marks placed over a menu")
    }

    /// Takes marks off every surface and window, and they lose their part in the asks.
    func remove(_ ids: Set<Mark.ID>) {
        takeOff(ids)
        run(asks.reduce(.removed(ids)))
        pinsLeft(ids)
    }

    /// Takes marks off every surface and window, without a word to the asks.
    func takeOff(_ ids: Set<Mark.ID>) {
        for surface in surfaces { surface.marks.removeAll { ids.contains($0.id) } }
        asideOnScreen.removeAll { ids.contains($0.id) }
        windows.remove(ids)
    }

    /// Marks that went with their window.
    private func forget(_ ids: Set<Mark.ID>) {
        run(asks.reduce(.windowGone(ids)))
        pinsLeft(ids)
        showMarks()
    }

    /// Adds `mark` to `surface`, and to each other one of `among` whose screen it draws on: its stroke,
    /// its arrowhead, its edge and its shadows, which reach less than `Mark.shadowSize` past the edge.
    func add(_ mark: Mark, on surface: Surface, among: [Surface], markStyle: MarkStyle) {
        let drawn = Self.shapeExtent(of: mark, markStyle: markStyle) ?? .null
        for other in among where other === surface || other.overlay.globalFrame.intersects(drawn) {
            other.marks.append(mark)
        }
    }

    // MARK: Asking

    /// The person's own marks on screen now, by number, but for the area being drawn: a failure's note is
    /// in their colour, but Vignette's.
    var ink: [Mark] { asks.ink(among: shownMarks).filter { $0.id != press?.id } }

    /// The person's marks no ask has been about yet, by number.
    var newInk: [Mark] { asks.newInk(among: ink) }

    var answerSizes: LiveAnswerLayout.Sizes { LiveAnswerLayout.Sizes(ui: Settings.shared.data.ui) }

    /// Fades the note ask `id` was asked in, where it is, even partway through handing over. With
    /// `how`, the ask finished before the conversation came up, and the note leaves as the
    /// conversation would have.
    private func letGoOfNote(of id: LiveAsks.Ask.ID, as how: LiveMarksLayer.Finish? = nil) {
        let leave = how.map(LiveMarksLayer.popoverLeave)
        handing.removeValue(forKey: id)?.fadeAway(after: leave?.after ?? 0, over: leave?.fade)
        handingTo[id] = nil
    }

    /// The note ask `id` was sent in hands over to `reply`, the conversation, which comes up in its
    /// place once the note looks as it does, and the note goes behind it.
    private func handOver(to reply: Mark, for id: LiveAsks.Ask.ID) {
        guard let note = handing[id] else { return }
        handingTo[id] = reply.id
        note.handOver { [weak self] in
            guard let self, handingTo[id] == reply.id else { return }
            handing[id] = nil
            handingTo[id] = nil
            // The ask may have drawn it already, or redrawn it saying why it failed.
            guard let shown = asks.ask(id)?.say, shown.id == reply.id, !marks.contains(where: { $0.id == reply.id }) else { return }
            put([shown], window: nil, for: id)
        }
    }

    /// The marks on the screen, and the conversations about to take their notes' places.
    var shownIDs: Set<Mark.ID> { Set(marks.map(\.id)).union(handingTo.values) }

    var noteAgent: AgentClient {
        note?.target.responder
            ?? DestinationChoice.noteTarget(in: nil, conversing: responders.conversing, responders: responders.offers).target.agent
    }

    /// Asks the responder about the pins just sent, with `words` as the conversation quotes them, or about
    /// the ink asked about last when there are none, as a follow-up. The pins still unsent stay out of it. The picture is taken now, and the ask waits for the
    /// asks to the responder before it (`LiveAsks.Effect.send`). With `session`, sends the picture and
    /// the words to that working session instead, as a card that calls it `title` (`share`), at once.
    /// `note` is the note asked in, where it hangs and where its words are: the conversation takes its
    /// place, and a card draws the words there. `following` is the reply the person answered with `picked`: it stays, with
    /// their words as its question, and it and the answer's marks carry the thinking light until the
    /// next answer replaces them. A follow-up is about the ink asked about, and the field and the unsent
    /// pins stay. With `pointer`, the ask has no ink: it is about the window under it.
    /// Answers whether an ask started, and why not.
    @discardableResult
    func ask(_ words: String, to agent: AgentClient, sendingTo session: (destination: AgentDestination, title: String)? = nil,
             from note: (panel: LiveNotePopover, place: PopoverPlace, tag: CGRect?)? = nil,
             following reply: Mark? = nil, picked: LiveAnswerActions.Pick? = nil, at pointer: CGPoint? = nil) -> Result<Void, LiveResponder.Failure> {
        let trimmed = words.trimmingCharacters(in: .whitespacesAndNewlines)
        // Unsent, being placed, or on its way out: ⌘Return takes the pins without words off only after this.
        let isUnaskedPin = { [pins] (mark: Mark) in mark.livePin != nil && !pins.isSent(mark.id) }
        if reply == nil { closeNote() }
        let shown = shownMarks.filter { !isUnaskedPin($0) }
        let fresh = reply == nil && pointer == nil ? asks.newInk(among: shown) : []
        let following = reply.map { LiveAsks.Following(reply: $0, pick: picked ?? .reply, words: words) }
        let id: LiveAsks.Ask.ID
        let about: [Mark]
        let point: CGPoint
        switch asks.begin(among: shown, following: following, toSession: session != nil, sentOnRelease: sendingOnRelease,
                          at: pointer) {
        case .refused(let refusal, let effects):
            run(effects)
            return .failure(LiveResponder.Failure(reason: refusal.rawValue, detail: refusal.detail))
        case .began(let began, let asked, let centre, let effects):
            id = began
            about = asked
            point = centre
            answerers[id] = (agent, session?.title)
            run(effects)
        }
        let person = asks.drawnInk(ink.filter { !isUnaskedPin($0) }, for: id)
        if let note { handing[id] = note.panel }
        if let reply {
            put([reply], window: windows.window(of: reply.id), for: id)
        } else if let note, !trimmed.isEmpty {
            let conversation = LiveAnswerLayout.conversation(trimmed, agent: agent, answerer: session?.title, at: note.place,
                                                             sizes: answerSizes)
            _ = asks.reduce(.conversed(conversation, for: id))
            handOver(to: conversation, for: id)
        }
        let spot = note?.tag
        showMarks()
        let started = Date()
        let ui = Settings.shared.data.ui
        // The pins were planned and captured as the last one was placed, while a menu under one was still
        // open; planned now, the menu would be gone from the picture.
        let captured = reply == nil && pointer == nil ? prepared.flatMap { $0.ink == Set(person.map(\.id)) ? $0 : nil } : nil
        let plan = captured?.plan ?? picturePlan(for: about)
        Log.write("[live-ink] asking id=\(id) new=\(fresh.count) about=\(about.count) words=\(trimmed.split(whereSeparator: \.isWhitespace).count) queued=\(asks.queued.count) picture=\(plan.forLog)")
        let early = captured?.packet
        if reply == nil { prepared = nil }
        let inkWindows = inkWindows(of: person)
        Task { @MainActor [weak self] in
            do {
                let packet: LivePacket
                if let early {
                    packet = try await early.value
                } else {
                    packet = try await LivePacket.build(plan, at: point, ink: person, inkWindows: inkWindows, style: ui.textStyle,
                                                        markStyle: ui.markStyle)
                }
                if let session {
                    self?.share(packet, words: words, with: session.destination, titled: session.title, from: spot, for: id)
                } else {
                    self?.send(packet, words: words, about: about, new: Set(fresh.map(\.id)), started: started, to: agent, for: id)
                }
            } catch let failure as LivePacket.Failure {
                Log.write("[live-ink] error packet \(failure.detail)")
                self?.failed(LiveResponder.Failure(reason: failure.reason, detail: failure.detail), for: id)
            } catch {
                self?.failed(LiveResponder.Failure(reason: "Vignette couldn't see the screen.", detail: "\(error)"), for: id)
            }
        }
        return .success(())
    }

    /// Holds what ask `id` sends the responder, made from its packet and the ink on the screen now,
    /// and sends it once the asks before it have ended.
    private func send(_ packet: LivePacket, words: String, about: [Mark], new: Set<Mark.ID>, started: Date, to agent: AgentClient, for id: LiveAsks.Ask.ID) {
        guard asks.ask(id)?.phase == .looking else { return }
        let person = asks.drawnInk(ink.filter { packet.holds($0) }, for: id)
        // The pins carry their own words.
        let sentPins = person.filter { new.contains($0.id) && $0.livePin != nil }
        let note = sentPins.isEmpty ? words : ""
        let spot = asks.ask(id)?.spot
        let asked = Self.askedBox(about, spot: spot)
        let near = packet.lines(near: asked)
        Log.write("[live-ink] packet ms=\(Int(Date().timeIntervalSince(started) * 1000)) app=\(packet.app ?? "none") lines=\(packet.lines.count) near=\(near.count) bytes=\(packet.picture.count)\(packet.detail == nil ? "" : " detail")"
                  + packet.areaForLog)
        held[id] = LiveResponder.Ask(
            sentences: LiveAnswer.sentences(forPins: sentPins.count),
            content: { [weak self] conversation in
                guard let self else { return [] }
                let content = responders.content(of: packet, note: note, pins: person, new: new, near: near, pointer: spot, to: agent,
                                                 conversation: conversation)
                _ = asks.reduce(.pictureSent(fresh: content.fresh, for: id))
                return content.parts
            },
            onSay: { [weak self] say in self?.showSay(say, near: asked, packet: packet, for: id) },
            onAnswer: { [weak self] result in
                switch result {
                case .success(let answer):
                    self?.answered(answer, packet: packet, sent: self?.responders.linesSent(to: agent) ?? [], near: asked, for: id)
                case .failure(let failure): self?.failed(failure, for: id)
                }
            })
        let effects = asks.reduce(.arrived(.packetCame, for: id))
        if asks.ask(id)?.phase == .waiting { Log.write("[live-ink] waiting id=\(id) behind=\(asks.queued.firstIndex(of: id) ?? 0)") }
        run(effects)
    }

    /// Hands the responder ask `id`, whose turn has come.
    private func sendHeld(_ id: LiveAsks.Ask.ID) {
        guard let ask = held.removeValue(forKey: id), let agent = answerers[id]?.agent else { return }
        Log.write("[live-ink] sending id=\(id) agent=\(agent.rawValue)")
        if let failure = responders.ask(ask, to: agent) { failed(failure, for: id) }
    }

    /// Asks the responders if they can answer, which decides the note's offer.
    func checkResponder(_ clients: [AgentClient] = AgentClient.responders) {
        responders.check(clients) { [weak self] in
            guard let self else { return }
            note?.offer(responders.offers, conversing: responders.conversing)
        }
    }

    /// Sends the note to a working session through Send, with the words and where the ink is in the
    /// message, as a card: the window without the ink, with the person's ink on it and their words as
    /// a note, which is what the session is sent. Once the request is stored the ink and the note leave
    /// the window, and `LiveNoteCards` waits on the session's turn.
    private func share(_ packet: LivePacket, words: String, with session: AgentDestination, titled title: String, from spot: CGRect?, for id: LiveAsks.Ask.ID) {
        var shared: Set<Mark.ID>?
        for case .share(let about) in asks.reduce(.arrived(.packetCame, for: id)) { shared = about }
        guard let about = shared else { return }
        guard let sendNote else { return letGoOfNote(of: id) }
        let (card, message, person) = noteCard(packet, words: words, about: about, at: spot, for: id)
        sendNote(card, session, title, message) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let (request, reached)):
                Log.write("[live-ink] sent to a session request=\(request) marks=\(card.marks.count) pins=\(card.pins.count)")
                // A row that starts a session is remembered as the session it started, so Return on the next note does not start another.
                self.lastTarget?.replace(session, with: reached)
                let effects = self.asks.reduce(.arrived(.sentToSession(ink: person), for: id))
                if effects == [.withdraw] {
                    Log.write("[live-ink] note withdrawn request=\(request)")
                    DispatchQueue.main.async { self.unsendNote?(request) }
                    return
                }
                guard !effects.isEmpty else { return }
                // The note leaves as the conversation would have, before the ask's end lets it go.
                let leaving = effects.lazy.compactMap { if case .finish(_, let how) = $0 { how } else { nil } }.first
                self.letGoOfNote(of: id, as: leaving)
                self.run(effects)
            case .failure(let refusal):
                self.failed(LiveResponder.Failure(reason: "Not sent. " + refusal.reason, detail: "send refused"), for: id)
            }
        }
    }

    /// Shows marks the ask has set leaving (`LiveAsks.finishing`) going, and removes them once they have.
    private func finish(_ ids: Set<Mark.ID>, _ how: LiveMarksLayer.Finish) {
        Log.write("[live-ink] \(how) marks=\(ids.count)")
        showMarks()
        DispatchQueue.main.asyncAfter(deadline: .now() + LiveMarksLayer.finishDuration(how)) { [weak self] in
            guard let self else { return }
            let effects = self.asks.reduce(.finished(ids))
            guard !effects.isEmpty else { return }
            self.run(effects)
            self.showMarks()
            self.closeEmpty(fade: 0)
        }
    }

    /// Closes ask `id`'s answer, by its × or by Esc: its marks leave, with the ink only it was about.
    func closeAnswer(_ id: LiveAsks.Ask.ID) {
        hideDismissButton()
        run(asks.reduce(.dismissed(id)))
    }

    /// How long the menus open under a new pin wait for their picture before they are closed.
    static let revealLimit: TimeInterval = 0.8

    /// Starts capturing the window under the pins as one is placed, with the chord still held, so the ask
    /// need not wait for a capture and shows the menus open now. The glance at the window comes long before
    /// the packet.
    func prefetch(at point: CGPoint) {
        prepared?.packet.cancel()
        let person = ink
        let plan = picturePlan(for: newInk)
        let inkWindows = inkWindows(of: person)
        let ui = Settings.shared.data.ui
        let (glances, glanced) = AsyncStream<LivePacket.Glance>.makeStream()
        let packet = Task { @MainActor in
            defer { glanced.finish() }
            return try await LivePacket.build(plan, at: point, ink: person, inkWindows: inkWindows, style: ui.textStyle,
                                              markStyle: ui.markStyle, glanced: { glanced.yield($0) })
        }
        let glance = Task { @MainActor () -> LivePacket.Glance? in
            for await glance in glances { return glance }
            return nil
        }
        prepared = (Set(person.map(\.id)), plan, packet, glance)
    }

    /// Tells `panel` about the window its pin, `mark`, is on, from the glance the pin's capture took.
    func learnWindow(under mark: Mark, for panel: LiveNotePopover) {
        if prepared?.ink != Set(ink.map(\.id)) { prefetch(at: mark.livePin?.tip ?? LiveWindows.point(of: mark)) }
        guard let glance = prepared?.glance else { return }
        Task { @MainActor [weak self, weak panel] in
            guard let glance = await glance.value, let self, let panel, self.note === panel, self.notePlace?.anchor == mark.id else { return }
            self.learn(glance.page, for: panel, on: mark.id)
        }
    }

    // MARK: Answering

    /// Vignette says why ask `id`, with no conversation, failed: in a reply hung from the ink it asked
    /// about, named for who the ask went to. The reply is the ask's, with its own ×.
    private func say(_ reason: String, for id: LiveAsks.Ask.ID) {
        guard let ask = asks.ask(id), let answerer = answerers[id] else { return }
        // Its own pins are unsent again.
        let asked = ask.about.union(ask.fresh)
        let near = Self.askedBox(shownMarks.filter { asked.contains($0.id) }, spot: ask.spot)
        guard !near.isNull else { showMarks(); return }
        let screen = StateReport.screenFrames.first { $0.intersects(near) } ?? near
        let scene = LiveAnswerLayout.Scene(room: screen.insetBy(dx: 8, dy: 8), ink: ink, text: [], notes: answerBoxes(except: id),
                                           screen: Self.visibleScreen(around: near))
        var reply = LiveAnswerLayout.reply("", quote: nil, from: near, scene: scene, sizes: answerSizes, agent: answerer.agent)
        reply.answerer = answerer.name
        reply = noticed(reply, reason)
        _ = asks.reduce(.conversed(reply, for: id))
        drawingOn.insert(reply.id)
        put([reply], window: nil, for: id)
    }

    /// The reply so far, in the conversation where the person asked, or with no question, as a popover
    /// hung from the ink. It keeps where it hangs, so it grows rather than jumping as words arrive.
    private func showSay(_ say: String, near asked: CGRect, packet: LivePacket, for id: LiveAsks.Ask.ID) {
        guard let agent = answerers[id]?.agent else { return }
        let effects = asks.reduce(.arrived(.replyCame, for: id))
        guard effects.contains(.showReply) else { return }
        run(effects)
        let note: Mark
        if let shown = asks.ask(id)?.say {
            note = LiveAnswerLayout.grown(shown, to: say, sizes: answerSizes)
        } else {
            let reply = LiveAnswerLayout.reply(say, quote: nil, from: asked, scene: scene(for: packet, answering: id), sizes: answerSizes,
                                               agent: agent)
            note = LiveAnswerLayout.grown(reply, to: say, sizes: answerSizes)
            drawingOn.insert(note.id)
        }
        _ = asks.reduce(.streamed(note, for: id))
        // Until the note hands over, the conversation takes its words there.
        if handingTo[id] != note.id { put([note], window: packet.windowID, for: id) }
    }

    /// `sent` is the ids of the text lines the answer was given, the only ones it may name. Answers
    /// the indexes of the marks it did not draw, or nil when nothing was drawn.
    @discardableResult
    private func answered(_ answer: LiveAnswer, packet: LivePacket, sent: Set<String>, near asked: CGRect,
                          for id: LiveAsks.Ask.ID) -> [Int]? {
        guard let agent = answerers[id]?.agent else { return nil }
        let effects = asks.reduce(.arrived(.answerCame, for: id))
        guard effects.contains(.drawAnswer) else { return nil }
        run(effects)
        let targets = answer.marks.map { packet.target(of: $0, sent: sent) }
        let layout = LiveAnswerLayout.placed(for: answer, targets: targets, asked: asked,
                                             scene: scene(for: packet, answering: id), sizes: answerSizes, agent: agent,
                                             streamed: asks.ask(id)?.say, below: LiveAnswerActions.room(for: answer.actions),
                                             focusable: packet.windowID != nil)
        let placed = layout.marks
        // The focus marks, each with its label, come in one at a time once the window is captured.
        let focus = Self.steps(in: Array(placed.dropFirst())).filter { $0.first?.focus != nil }
        let held = Set(focus.joined().map(\.id))
        let shown = placed.filter { !held.contains($0.id) }
        // A reply that streamed in is on the screen already, so only the rest draw themselves on.
        drawingOn.formUnion(shown.map(\.id).filter { $0 != asks.ask(id)?.say?.id })
        for mark in placed where mark.agent && mark.kind != .text {
            let behind = mark.shapeExtent.flatMap { packet.luminance?.mean(in: $0.insetBy(dx: -8, dy: -8)) }
            if let behind, behind <= LivePacket.Luminance.dark { overDark.insert(mark.id) }
        }
        run(asks.reduce(.answered(reply: placed.first, actions: answer.actions, findings: layout.findings, shown: Set(shown.map(\.id)), for: id)))
        // The agent may have changed the window under the person's ink.
        InkBackdrop.shared.refresh()
        let labels = zip(answer.marks, targets).filter { $0.0.label != nil && $0.1 != nil }.count
        let notDrawn = layout.findings.indices.filter { layout.findings[$0].isEmpty }
        Log.write("[live-ink] drew answer marks=\(placed.count - 1) dropped=\(notDrawn.count) "
                  + "labels=\(layout.findings.filter { $0.count > 1 }.count)/\(labels)\(answer.steps ? " steps" : "")"
                  + (focus.isEmpty ? "" : " focus=\(focus.count)"))
        let groups = Self.steps(in: Array(placed.dropFirst()))
        guard answer.steps, groups.count > 1 else {
            put(shown, window: packet.windowID, eachOnItsWindow: packet.isArea, for: id)
            pullFocus(focus, window: packet.windowID, say: answer.say, replies: layout.tour, for: id)
            return notDrawn
        }
        // One answer's steps or focus at a time: an earlier answer's tour ends as this one's begins.
        letGoOfTour(because: "replaced")
        steps = Array(groups.dropFirst())
        stepsWindow = packet.windowID
        stepsOnTheirWindows = packet.isArea
        stepsAsk = id
        // `placed(for:)` places one pointing mark for each target found, in order.
        let pointers = groups.compactMap(\.first)
        stepTargets = Dictionary(uniqueKeysWithValues: zip(pointers, targets.compactMap { $0 }).compactMap { mark, target in
            mark.shapeExtent.map { (mark.id, (target, $0.origin)) }
        })
        put([placed[0]] + groups[0], window: packet.windowID, eachOnItsWindow: packet.isArea, for: id)
        watchStepClicks()
        return notDrawn
    }

    /// Hears clicks anywhere while steps wait, since the click on a step goes to the app under it.
    private func watchStepClicks() {
        guard stepClicks == nil else { return }
        stepClicks = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] event in
            let point = event.cgEvent?.location ?? .zero
            MainActor.assumeIsolated { self?.clicked(at: point) }
        }
    }

    private func stopSteps() {
        steps = []
        stepsWindow = nil
        stepsOnTheirWindows = false
        stepsAsk = nil
        stepTargets = [:]
        if let stepClicks { NSEvent.removeMonitor(stepClicks) }
        stepClicks = nil
    }

    /// The step on the screen is the answer's pointing mark that shows; a click in it lets the app
    /// answer the click first, then takes the step off and draws the next.
    private func clicked(at point: CGPoint) {
        guard stepClicks != nil, !isInking, let id = stepsAsk else { return }
        let shown = shownMarks.filter { asks.answer(of: $0.id) == id && $0.agent && $0.kind != .text }
        guard let current = shown.last else { return }
        let pointedAt = stepTargets[current.id].flatMap { step in
            current.shapeExtent.map { step.target.offsetBy(dx: $0.minX - step.at.x, dy: $0.minY - step.at.y).insetBy(dx: -6, dy: -6) }
        }
        guard Self.stepTarget(of: current).contains(point) || pointedAt?.contains(point) == true else { return }
        let done = shownMarks.filter { asks.answer(of: $0.id) == id && $0.kind == .text && $0.id != asks.ask(id)?.say?.id }.map(\.id) + [current.id]
        // The last step goes too once it is clicked, and the reply stays.
        let next = steps.isEmpty ? [] : steps.removeFirst()
        let window = stepsWindow, each = stepsOnTheirWindows
        if next.isEmpty { stopSteps() }
        Log.write("[live-ink] step done; \(next.isEmpty ? 0 : steps.count + 1) to go")
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.stepPause) { [weak self] in
            guard let self, self.asks.answer(of: current.id) == id else { return }
            self.remove(Set(done))
            self.showMarks()
            guard !next.isEmpty else { return }
            _ = self.asks.reduce(.answerShown(Set(next.map(\.id)), for: id))
            self.drawingOn.formUnion(next.map(\.id))
            self.put(next, window: window, eachOnItsWindow: each, for: id)
        }
    }

    /// How long the app gets to answer a step's click before the next step draws.
    private static let stepPause: TimeInterval = 0.35

    /// Vignette says why in the conversation's row, or in a reply hung from the ink.
    private func failed(_ failure: LiveResponder.Failure, for id: LiveAsks.Ask.ID) {
        let effects = asks.reduce(.arrived(.failed(reason: failure.reason, shown: shownIDs), for: id))
        guard !effects.isEmpty else { return }
        if handingTo[id] == nil { letGoOfNote(of: id) }
        Log.write("[live-ink] error ask id=\(id) \(failure.detail)")
        run(effects)
    }

    /// Runs what the asks answered, but for what the event's own caller draws or sends: the reply,
    /// the answer, a session's note, a withdrawal. An ask that ended is let go, the answer a button was
    /// picked under is put back, an answer is taken off or set aside, a note says why, and the next ask
    /// goes to the responder.
    func run(_ effects: [LiveAsks.Effect]) {
        for effect in effects {
            switch effect {
            case .ended(let id): release(id)
            case .send(let id): sendHeld(id)
            case .interrupt: responders.cancel()
            case .removeAnswer(let id, let gone): removeAnswer(gone, of: id)
            case .setAside(let id, let ids): setAside(ids, of: id)
            case .restore(let reply, let reason, let aside, let followUp):
                if !aside.isEmpty { bringBack(aside) }
                restoreAnswer(reply, after: followUp, saying: reason)
            case .say(let id, let reason): say(reason, for: id)
            case .notice(let reply, let reason): notice(reason, in: reply)
            case .remove(let ids): remove(ids)
            case .reopenNote: takeBackPins(openingField: true)
            case .returnPins: takeBackPins(openingField: false)
            case .finish(let ids, let how): finish(ids, how)
            case .showReply, .drawAnswer, .share, .withdraw: break
            }
        }
    }

    /// Ask `id` is over (`LiveAsks.Effect.ended`): what it would have sent and who it went to are
    /// forgotten, its note fades where it is, and its ×, its buttons and its steps or focus are let go.
    private func release(_ id: LiveAsks.Ask.ID) {
        held[id] = nil
        answerers[id] = nil
        letGoOfNote(of: id)
        if dismissing == id { hideDismissButton() }
        letGoOfTour(of: id, because: "dismissed")
        hideActions(of: id)
    }

    /// The answer a button was picked under is back as it was (`LiveAsks.Effect.restore`): the ask that
    /// followed it is let go and its answerer answers the answer's buttons and Reply again, its words
    /// and buttons come back, typed words wait in Reply again, and its row says why, unless the person
    /// stopped the ask.
    private func restoreAnswer(_ replyID: Mark.ID, after followUp: LiveAsks.Ask.ID?, saying reason: String?) {
        let answerer = followUp.flatMap { answerers[$0] }
        if let followUp { release(followUp) }
        guard let ask = asks.ask(withReply: replyID), var reply = ask.say else { return }
        if let answerer { answerers[ask.id] = answerer }
        if let reason { reply = noticed(reply, reason) }
        _ = asks.reduce(.replyRedrawn(reply))
        Log.write("[live-ink] follow-up \(reason == nil ? "stopped" : "failed"); its answer stays draft=\(ask.draft.count)")
        hideActions(of: ask.id)
        put([reply], window: windows.window(of: reply.id), for: ask.id)
        showMarks()
    }

    /// The ask failed with its conversation up (`LiveAsks.Effect.notice`): the reply's row says why,
    /// in place of any words that had come.
    private func notice(_ reason: String, in replyID: Mark.ID) {
        guard let ask = asks.ask(withReply: replyID), var reply = ask.say else { return }
        reply.notice = reason
        reply = LiveAnswerLayout.grown(reply, to: "", sizes: answerSizes)
        _ = asks.reduce(.replyRedrawn(reply))
        Log.write("[live-ink] ask failed; its conversation says why")
        if handingTo[ask.id] != replyID { put([reply], window: windows.window(of: replyID), for: ask.id) }
    }

    /// Adds ask `id`'s answer's marks, or Vignette's own note, replacing marks of the same id. They go
    /// on the window the ask was about, or the window the ink asked about is on, each at its offset
    /// from that window's top-left. With no window they go on the active Space's surfaces.
    /// With `eachOnItsWindow`, for an answer about a picture of an area of the screen, each pointing
    /// mark goes on the window under it, a reply or a label on the window of the mark it hangs from or
    /// names, and any other text on the leader's window.
    func put(_ placed: [Mark], window windowID: CGWindowID?, eachOnItsWindow: Bool = false, for id: LiveAsks.Ask.ID) {
        let leaderTarget = asks.ask(id)?.leader.flatMap(windows.window(of:)).flatMap(windows.target(id:))
        let shared = windowID.flatMap(windows.target(id:)) ?? leaderTarget
        let active = activeSurfaces()
        let markStyle = Settings.shared.data.ui.markStyle
        // A reply goes on the window of the mark it hangs from, so it is placed after it.
        let ids = Set(placed.map(\.id))
        let hangs = { (mark: Mark) in mark.popover?.anchor.map(ids.contains) ?? false }
        // The mark a label names comes just before it.
        var labelled: Mark.ID?
        var chosen: [Mark.ID: LiveWindows.Target] = [:]
        var onWindows: [(mark: Mark, target: LiveWindows.Target)] = []
        func window(for mark: Mark) -> LiveWindows.Target? {
            guard eachOnItsWindow else { return shared }
            if let hung = mark.popover?.anchor, ids.contains(hung) { return chosen[hung] }
            if mark.isLabel, let labelled { return chosen[labelled] }
            if mark.kind == .text { return leaderTarget }
            return windows.target(under: LiveWindows.point(of: mark))
        }
        // The same marks go back on, so they keep their part in the asks.
        takeOff(ids)
        for mark in placed.filter({ !hangs($0) }) + placed.filter(hangs) {
            if let target = window(for: mark) {
                chosen[mark.id] = target
                if mark.kind != .text { labelled = mark.id }
                onWindows.append((mark, target))
            } else {
                addToScreen(mark, among: active, markStyle: markStyle)
            }
        }
        windows.pin(onWindows)
        showMarks()
        closeEmpty(fade: LiveMarksLayer.removalFade)
    }

    /// Adds a mark on no window to the surface under its centre, and to the others it draws on.
    private func addToScreen(_ mark: Mark, among active: [Surface], markStyle: MarkStyle) {
        if let home = home(of: mark, among: active) { add(mark, on: home, among: active, markStyle: markStyle) }
    }

    /// The surface among `surfaces` a mark belongs to: the one under its centre, else the first.
    func home(of mark: Mark, among surfaces: [Surface]) -> Surface? {
        let extent = mark.shapeExtent ?? LiveAnswerLayout.noteBox(mark, sizes: answerSizes) ?? .zero
        return surfaces.first { $0.overlay.globalFrame.contains(CGPoint(x: extent.midX, y: extent.midY)) } ?? surfaces.first
    }

    /// Takes marks of ask `id`'s answer, or its failure's note, off the screen
    /// (`LiveAsks.Effect.removeAnswer`), once its steps, its focus and its buttons are let go. The asks
    /// have already taken the answer role from `gone`, so letting go of the focus removes nothing and
    /// the focus stop leaves with `gone`.
    private func removeAnswer(_ gone: Set<Mark.ID>, of id: LiveAsks.Ask.ID) {
        letGoOfTour(of: id, because: "replaced")
        hideActions(of: id)
        if !gone.isEmpty { remove(gone) }
    }

    /// Lets go of the steps and the focus, whichever answer's they are.
    func letGoOfTour(because reason: String) {
        stopSteps()
        letGoOfFocus(because: reason)
    }

    /// Lets go of the steps or the focus when they are ask `id`'s.
    private func letGoOfTour(of id: LiveAsks.Ask.ID, because reason: String) {
        if stepsAsk == id { stopSteps() }
        if focusRun?.ask == id { letGoOfFocus(because: reason) }
    }

    /// Hides the answer a picked button's ask `id` follows, while that ask's reply streams
    /// (`LiveAsks.Effect.setAside`), once its steps, its focus and its buttons are let go. A mark on a
    /// window stays on it, hidden, and one on no window is kept here.
    private func setAside(_ ids: Set<Mark.ID>, of id: LiveAsks.Ask.ID) {
        letGoOfTour(of: id, because: "replaced")
        hideActions(of: id)
        guard !ids.isEmpty else { return }
        asideOnScreen += screenMarks.filter { ids.contains($0.id) }
        for surface in surfaces { surface.marks.removeAll { ids.contains($0.id) } }
        windows.setAside(ids)
        showMarks()
    }

    /// Shows set-aside marks again (`LiveAsks.Effect.restore`).
    private func bringBack(_ ids: Set<Mark.ID>) {
        windows.bringBack(ids)
        let back = asideOnScreen.filter { ids.contains($0.id) }
        asideOnScreen.removeAll { ids.contains($0.id) }
        if !back.isEmpty {
            let active = activeSurfaces()
            let markStyle = Settings.shared.data.ui.markStyle
            for mark in back { addToScreen(mark, among: active, markStyle: markStyle) }
        }
        showMarks()
    }

    /// Ends the responder's conversation and forgets what was asked, as clearing the screen does.
    private func endConversation() {
        pins = LivePins()
        press = nil
        closeNote()
        stopListening()
        letGoOfTour(because: "cleared")
        run(asks.reduce(.cleared))
        responders.stop()
        prepared?.packet.cancel()
        prepared = nil
    }

    var listing: LiveInkHoldListing?
    /// Counts the inkings, so what one that ended still waits for is dropped once another starts: the
    /// chord let go again then opens the note.
    var inkings = 0
    /// The menus closing before the field opens.
    var menusWaiting: MenusWait?

    // MARK: Surfaces

    /// The active Space's surface on every screen, made for the screens that have none there yet.
    func activeSurfaces() -> [Surface] {
        NSScreen.screens.compactMap { screen in
            guard let display = Self.display(of: screen) else { return nil }
            if let surface = surfaces.first(where: { $0.overlay.display == display && $0.overlay.isOnActiveSpace }) { return surface }
            let overlay = LiveInkOverlay(screen: screen, display: display)
            let surface = Surface(overlay)
            overlay.onInput = { [weak self] input in self?.pointerActed(input) }
            surfaces.append(surface)
            return surface
        }
    }

    /// Shows `surface`'s marks alone, as a drag that changes only one of them does.
    func draw(_ surface: Surface) {
        let ui = Settings.shared.data.ui
        surface.overlay.show(surface.marks, markStyle: ui.markStyle, textStyle: ui.textStyle, drawingOn: drawingOn, pulsing: asks.pulsing,
                             finishing: asks.finishing, overDark: overDark)
    }

    func showMarks() {
        let ui = Settings.shared.data.ui
        overDark.formIntersection(asks.answerMarks)
        surfaces.forEach(draw)
        windows.show(markStyle: ui.markStyle, textStyle: ui.textStyle, drawingOn: drawingOn, pulsing: asks.pulsing, finishing: asks.finishing,
                     overDark: overDark)
        drawingOn = []
        keepNoteWithItsInk()
        // Watched while the reply is out of sight too, as when its window is minimized, so its × and
        // buttons come back when it fades back in.
        if hasReply {
            watchPointer()
            pointerMoved()
        } else {
            stopWatchingPointer()
        }
    }
}
