import AppKit

/// The comment field: where the person types the comment on their live ink pin, a popover hung beside
/// the pin's teardrop. There is one, which moves from pin to pin (`hang`) with the target it has, and
/// `LivePins` holds the words of the pins it is not on. Return goes on to the next pin or asks, and Esc
/// closes it. A click anywhere else takes the keys and leaves it where it hangs, inactive
/// (`showsKeys`); a click on it gives them back.
///
/// It hangs from a view of the overlay its pin is drawn on (`LiveMarksLayer.hang`), as a reply does, so
/// it moves with its pin's window, the windows in front of that window cover it, and it fades as its
/// pin fades (`follow`). While the stack or the annotator holds the screen it hides, and it comes back
/// as it was once they are gone (`standAside`).
///
/// Under the words, the target (`DestinationChoice.noteTarget`): a responder answers on the screen,
/// and working sessions follow the responders in its list.
/// Clicking it or Down Arrow opens the list.
///
/// A popover's window is a non-activating panel, so its field takes the keys while the app the person
/// was in stays frontmost. AppKit still counts Vignette as active while the field has them, and a press
/// with Control held, as the chord's is, makes Vignette frontmost, so closing hands them back through
/// `FocusReturn` at once (`letGoOfKeys`) rather than when AppKit's fade ends.
@MainActor
final class LiveNotePopover: NSObject, NSTextFieldDelegate {
    /// The words asked with, trimmed, the target, and the title a card sent to it shows (`send`).
    var onAsk: ((String, Target, _ title: String) -> Void)?
    /// Return in the field, or ⌘Return with `command`.
    var onReturn: ((_ command: Bool) -> Void)?
    /// The note has the keys again, after a click elsewhere took them.
    var onKeysBack: (() -> Void)?
    /// The keys are about to leave its window, before any other app has them.
    var onKeysLeaving: (() -> Void)?
    /// The list of targets is about to open.
    var onTargetsOpening: (() -> Void)?
    /// Esc, when the hotkey did not take it first: live ink decides what it does (`LiveEscape`).
    var onEscape: (() -> Void)?
    /// The person typed in the note, which takes over from what they say.
    var onTyped: (() -> Void)?
    /// The sessions an `@` lists are up, in this rect of global top-left points.
    var onListShown: ((CGRect) -> Void)?
    /// Whether it may ask with words: false while there is nothing to ask about.
    var mayAsk: (() -> Bool)?
    private(set) var target: Target
    /// The agents that answer on the screen (`offer`). A note aimed at one that cannot answer says why
    /// in place of its prompt, and its row in the target menu says why.
    private(set) var responders: [Responder] = [.claude]
    private(set) var conversing: AgentClient?
    /// Why speech cannot listen, or nil when it can. The empty note says so in place of its prompt.
    var speechProblem: String? {
        didSet { if speechProblem != oldValue { showPlaceholder() } }
    }
    /// The title a card sent to the target shows, as the target is shown now (`SessionMenu.cardTitle`).
    var targetTitle = ""
    var choice: TargetChoice

    let hanging = HangingPopover(alpha: 0)
    private var popover: NSPopover { hanging.popover }
    let content = NoteContent.take()
    let search = FieldAtSearch(list: LiveNotePopover.sessionList)
    /// One for every comment: it outlasts the comment it fades out with, and is made ahead (`NoteContent.makeReady`).
    static let sessionList = SessionList()
    /// Counts the times the field was given its words (`put`), as when it moves to another pin.
    var messageNumber = 0
    /// The key `take` is handing to the field.
    var keyHandedOn: NSEvent?
    /// The note's window moving and growing, which the sessions an `@` lists follow.
    var listFollowing: [NSObjectProtocol] = []
    var spellingWhileSearching: SpellingAsTyped?
    var waitingReturn: WaitingReturn?
    /// The sessions took too long to list.
    var gaveUpOnSessions = false
    /// The words heard and the waveform, while live ink listens into the note.
    var voice: NoteVoice?
    private var place: PopoverPlace
    /// How strongly its ink shows: 0 while the ink is hidden with its window.
    private var inkOpacity: CGFloat = 1
    /// Hidden while the stack or the annotator holds the screen.
    private(set) var standsAside = false
    private var opacity: CGFloat { standsAside ? 0 : inkOpacity }
    /// Where the caret was when the note lost the keys, which it takes back with them.
    var caret: NSRange?
    var sessions: [AgentDestination] = []
    private(set) var closing = false
    var promptWaiting: Task<Void, Never>?
    /// Waiting to look as the conversation does before handing over to it, which `fadeAway` can stop.
    private var handingOver = false
    var revealed = false
    /// Sent: the words stay, the keys are let go, and only the handover or `fadeAway` closes it.
    private(set) var sent = false
    /// The target's menu is up. It takes the keys while it is, and `popUp` returns when it closes.
    var menuOpen = false
    private var watching: [NSObjectProtocol] = []

    /// The body at the height it is placed for, three lines of words, so it can grow without covering
    /// what it was placed clear of.
    static var placementSize: CGSize { NoteLayout.size(lines: 3) }

    /// A note for `place`, in global top-left points, which shows once hung (`hang`) and revealed (`reveal`).
    init(at place: PopoverPlace, target: Target = .responder(.claude), facts: DestinationChoice.NoteFacts = .init()) {
        self.place = place
        self.target = target
        choice = TargetChoice(starting: target, facts: facts)
        super.init()
        let controller = NSViewController()
        controller.view = content
        popover.contentViewController = controller
        popover.animates = false
        content.field.delegate = self
        search.host = self
        content.onCommandReturn = { [weak self] in self?.sendFromMessage(command: true) }
        content.session.onClick = { [weak self] in self?.showTargets() }
        show(target)
        popover.contentSize = content.layOut()
    }

    /// Hangs it from `rect` in `host`, which is `place` on the screen. The first time, it opens there
    /// with the keys when `takingKeys`, unless it stands aside; without them, the window that had the
    /// keys keeps them. After that, a new place slides it there on a spring, and the same place with its
    /// layer moved in the window puts it there at once, as does another window or another edge.
    func hang(from host: NSView, at rect: CGRect, place: PopoverPlace, takingKeys: Bool = true) {
        guard !closing else { return }
        self.place = place
        let key = NSApp.keyWindow
        guard hanging.hang(from: host, at: rect, place: place, animated: revealed) == .shown else { return }
        // A popover's window takes the keys as it shows, so they go back to the window that had them,
        // and its field gives up the caret, which it draws while its parent window is key.
        if !takingKeys, key !== content.window {
            content.window?.makeFirstResponder(nil)
            key?.makeKey()
        }
        // Shown again after AppKit closed it with its ink's window, it waits for a click or the chord.
        watchWindow(takingKeys: takingKeys && !opened && !standsAside)
        opened = true
    }

    private var opened = false

    /// Watches its window, each time AppKit shows it, for the keys coming and going, and takes them when
    /// `takingKeys`.
    private func watchWindow(takingKeys: Bool) {
        guard let window = content.window else { return }
        if takingKeys {
            takesKeys(window)
            window.makeFirstResponder(content.field)
            restoreCaret()
        }
        stopWatching()
        watching.append(NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.resigned() }
        })
        // Run as the window becomes key, so the press that made it key is still the current event.
        watching.append(NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: window, queue: nil) { [weak self] _ in
            MainActor.assumeIsolated { self?.becameKey() }
        })
    }

    /// Fades to how strongly its ink shows, `opacity`, over `duration`, as the ink fades with its window.
    /// Hidden, it lets go of the keys.
    func follow(_ opacity: CGFloat, duration: CFTimeInterval) {
        guard !closing, opacity != inkOpacity else { return }
        inkOpacity = opacity
        showOpacity(over: duration)
    }

    /// Hides it while the stack or the annotator holds the screen, letting go of the keys, or shows it
    /// again, without them, once they are gone.
    func standAside(_ aside: Bool) {
        guard !closing, aside != standsAside else { return }
        standsAside = aside
        showOpacity(over: (aside ? HangingPopover.fadeOut : HangingPopover.fadeIn) * Settings.shared.motionScale)
    }

    private func showOpacity(over duration: CFTimeInterval) {
        if opacity == 0 { letGoOfKeys() }
        fade(over: duration)
    }

    /// Fades the window to what it should show, over `duration`.
    private func fade(over duration: CFTimeInterval) {
        if hanging.fade(to: revealed ? opacity : 0, duration: duration) { watchWindow(takingKeys: false) }
    }

    var sessionCount: Int { sessions.count }

    var hasKeys: Bool { content.window?.isKeyWindow == true }

    /// Shows where it hangs, with its ink.
    var isShown: Bool { !closing && revealed && opacity > 0 && popover.isShown }

    /// No words typed or heard.
    var isEmpty: Bool { content.field.stringValue.isEmpty }

    /// Takes the keys back, with the caret where it was, as a click on it does.
    func takeKeys() {
        guard !closing, !sent, !standsAside, popover.isShown, let window = content.window else { return }
        takesKeys(window)
        if window.firstResponder !== content.field.currentEditor() {
            window.makeFirstResponder(content.field)
            restoreCaret()
        }
    }

    private func restoreCaret() {
        let end = NSRange(location: (content.field.stringValue as NSString).length, length: 0)
        content.field.currentEditor()?.selectedRange = caret ?? end
    }

    /// What live ink offers: the agents that answer on the screen, and the one the conversation is with.
    func offer(_ responders: [Responder], conversing: AgentClient?) {
        guard responders != self.responders || conversing != self.conversing else { return }
        self.responders = responders
        self.conversing = conversing
        show(target)
        search.sessionsChanged()
        resolve()
    }

    /// Fades out without a word to the callbacks, giving the keys back when it has them.
    func dismiss() {
        guard !closing else { return }
        fadeAway()
        letGoOfKeys()
    }

    // MARK: Placing

    /// The body, in global top-left points, or nil while it is not up.
    var globalFrame: CGRect? {
        guard popover.isShown, let window = content.window else { return nil }
        return StateReport.flipped(window.convertToScreen(content.convert(content.bounds, to: nil)))
    }

    /// Shows the note where it hangs, fading in.
    func reveal() {
        guard !revealed, !closing, content.window != nil else { return }
        revealed = true
        fade(over: HangingPopover.fadeIn * Settings.shared.motionScale)
        Log.write("[live-ink] note shown edge=\(place.edge)")
    }

    /// Grows or shrinks to fit the words, on a spring once it shows.
    func refit() {
        content.fit(popover, over: revealed ? NoteContent.resize * Settings.shared.motionScale : 0)
    }

    func show(_ target: Target) {
        self.target = target
        wordTarget()
        showPlaceholder()
    }

    // MARK: Keys

    func controlTextDidChange(_ notification: Notification) {
        voice?.yield()
        refit()
        onTyped?()
        searchFromTypedAt()
    }

    /// Asks with `words`, which it shows from then on, or with the field's own.
    func send(_ words: String? = nil) {
        guard !sent, !closing else { return }
        search.end()
        let shown = words ?? content.field.stringValue
        let words = shown.trimmingCharacters(in: .whitespacesAndNewlines)
        guard words.isEmpty || mayAsk?() != false else { return NSSound.beep() }
        if shown != content.field.stringValue {
            // Without its editor, the field lays the words out once, not once for the editor too.
            content.field.abortEditing()
            put(shown)
        }
        let (target, title) = (target, targetTitle)
        logStart()
        if words.isEmpty { dismiss() } else { showSent() }
        onAsk?(words, target, title)
    }

    /// Sent: the words stay, the target settles into the name the conversation's row shows, the key
    /// that asks fades, and the thinking light runs round the rim while the ask is handed on. The keys
    /// go back to the app the person was in. Only `handOver` or `fadeAway` closes it.
    private func showSent() {
        sent = true
        voice?.yield()
        content.field.isEditable = false
        content.field.isSelectable = false
        letGoOfKeys()
        content.settle(duration: Self.settleDuration * Settings.shared.motionScale)
        placeLight()
        content.light.think(true)
        settledAt = CACurrentMediaTime() + Self.settleDuration * Settings.shared.motionScale
    }

    /// When the target has settled, so the note looks as the conversation that takes its place does.
    private var settledAt: CFTimeInterval = 0

    /// Where it hangs now, with its body where AppKit put it, in global top-left points.
    var shownPlace: PopoverPlace? {
        guard let body = globalFrame else { return nil }
        var shown = place
        shown.at = hanging.hungFrom ?? place.at
        shown.body = body
        return shown
    }

    /// Hands over to the conversation that takes its place: `ready` runs once the note looks as the
    /// conversation will, and shows it there; the note goes a few display refreshes later, once the
    /// conversation is on the screen, with no fade, since the two look the same.
    func handOver(when ready: @escaping () -> Void) {
        guard !closing else { return ready() }
        search.end()
        closing = true
        handingOver = true
        dropVoice()
        stopWatching()
        hanging.stop()
        let wait = max(settledAt - CACurrentMediaTime(), 0)
        // Held until it is gone, whoever lets go of it meanwhile.
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [self] in
            guard handingOver else { return }
            handingOver = false
            ready()
            // In the commit that shows the conversation, since the two glasses over each other darken
            // the note for the frame they share. The window goes once the display has shown that.
            content.window?.alphaValue = 0
            removal.start(on: content.window?.screen) { [self] in
                popover.close()
            }
        }
    }

    /// Fades out where it is, with nothing to take its place, after `delay` and over `duration`, or
    /// over its own short fade. A handover still waiting for the note to settle is called off. `gone`
    /// runs once it is off the screen.
    func fadeAway(after delay: CFTimeInterval = 0, over duration: CFTimeInterval? = nil, then gone: (() -> Void)? = nil) {
        guard !closing || handingOver else {
            gone?()
            return
        }
        search.end()
        closing = true
        handingOver = false
        dropVoice()
        stopWatching()
        hanging.stop()
        let popover = popover
        let duration = duration ?? HangingPopover.fadeOut * Settings.shared.motionScale
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [content] in
            guard let window = content.window, duration > 0, window.alphaValue > 0 else {
                popover.close()
                gone?()
                return
            }
            NSAnimationContext.runAnimationGroup { context in
                context.duration = duration
                context.timingFunction = CAMediaTimingFunction(name: .easeIn)
                window.animator().alphaValue = 0
            } completionHandler: {
                MainActor.assumeIsolated {
                    popover.close()
                    gone?()
                }
            }
        }
    }

    /// Lays the thinking light round the body, starting under the arrow.
    private func placeLight() {
        guard let body = globalFrame else { return }
        let dark = content.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        content.light.place(content.bounds, start: RimLight.start(of: body, hungFrom: hanging.hungFrom ?? place.at, edge: place.edge), dark: dark)
    }

    /// Gives the keys back to where the person was, now rather than when the window goes, when it has
    /// them; a popover's window reads as key while its parent is, so only the app's key window counts.
    /// Standing aside, it gives them to nobody: the stack or the editor is taking them.
    private func letGoOfKeys() {
        guard let window = content.window, NSApp.keyWindow === window else { return }
        onKeysLeaving?()
        if !standsAside { FocusReturn.shared.restore(reason: "live ink note") }
        window.resignKey()
    }

    private func stopWatching() {
        watching.forEach(NotificationCenter.default.removeObserver)
        watching = []
    }

    /// A click elsewhere took the keys: the note stays, inactive, with its words, target and caret. A
    /// turn later the keys go back to the person's app (`FocusReturn`), unless a Vignette window has them.
    private func resigned() {
        guard !menuOpen else { return }
        onKeysLeaving?()
        guard !closing, !sent else { return }
        search.leavePickingNamed()
        caret = content.field.currentEditor()?.selectedRange
        content.showsKeys(false, duration: Self.focusFade * Settings.shared.motionScale)
        DispatchQueue.main.async { if NSApp.keyWindow == nil { FocusReturn.shared.restore(reason: "live ink note") } }
        Log.write("[live-ink] note let go of the keys")
        if SystemPrompts.areUp { takeKeysAfterPrompts() }
    }

    /// Makes its window key, as the note asking for the keys.
    func takesKeys(_ window: NSWindow) {
        askedForKeys = true
        window.makeKey()
        askedForKeys = false
    }

    private var askedForKeys = false

    /// The note asked for the keys, or the person pressed on it. macOS also makes it key on its own when
    /// another window of Vignette's that had the keys closes, as the annotator's does, while the person
    /// is back in their app: it gives those keys back at once.
    private func becameKey() {
        guard !closing, !sent, !menuOpen else { return }
        let pressed = NSApp.currentEvent.map { [.leftMouseDown, .rightMouseDown].contains($0.type) && $0.window === content.window } == true
        guard askedForKeys || pressed else {
            Log.write("[live-ink] note gave back keys macOS handed it")
            letGoOfKeys()
            return
        }
        content.showsKeys(true, duration: Self.focusFade * Settings.shared.motionScale)
        Log.write("[live-ink] note has the keys")
        onKeysBack?()
    }

    /// How long the target takes to settle into a name once sent, at full motion.
    private static let settleDuration: TimeInterval = 0.18
    private let removal = WindowRemoval()
}
