import AppKit

/// A window of Vignette's whose field keeps the keys while it is typed in.
@MainActor
protocol TypingWindow: NSWindow {
    /// The field, as the log names it.
    var fieldName: String { get }
    /// Words in the field keep the keys there however long the person pauses.
    func holdsWords(in field: NSTextView) -> Bool
    func takeKeysBack()
    /// The field lost the keys and does not get them back.
    func typingEnded()
}

extension TypingWindow {
    func holdsWords(in field: NSTextView) -> Bool { !field.string.isEmpty }
    func takeKeysBack() { makeKey() }
    func typingEnded() {}
}

/// Keeps the keys in the field the person types in when another app comes forward by itself. `TypingHold`
/// decides which switches are the person's own; this hears what it decides from, and takes the keys back.
/// It watches while the annotator is open.
@MainActor
final class TypingKeeper {
    static let shared = TypingKeeper()

    /// How long taking the keys back may take.
    private static let backWithin: TimeInterval = 0.4
    /// How long after the field loses the keys the app that took them may still be named.
    private static let appWait: TimeInterval = 0.06
    /// Two reports of one press of the mouse are no further apart than this.
    private static let samePress: TimeInterval = 0.1

    private struct Keeping {
        let app: NSRunningApplication
        let window: any TypingWindow
        let started: TimeInterval
    }

    private(set) var isWatching = false
    private var hold = TypingHold()
    private weak var window: (any TypingWindow)?
    private weak var field: NSTextView?
    private var keeping: Keeping?
    /// The last app the keys were taken back from, also once the field has them again.
    private var lastRefused: Keeping?
    /// The field lost the keys, and the app that took them is not known yet.
    private var awaitsApp = false
    /// An app was let have the keys, so the field's end of typing waits for nothing.
    private var letGo = false
    /// The window that lost the keys in this turn of the main thread, to another window of Vignette's.
    private(set) weak var justLeft: (any TypingWindow)?
    private var loggedRefusals = 0
    private var lastPress: TimeInterval = 0
    private var tap: TypingKeyTap?
    /// Counts the waits, so one that a later turn overtook does nothing.
    private var turn = 0
    private var monitor: Any?
    private var spaceObserver: NSObjectProtocol?
    private var keyObservers: [NSObjectProtocol] = []

    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    private init() {
        keyObservers = [
            NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: nil, queue: .main) { [weak self] note in
                nonisolated(unsafe) let window = note.object
                MainActor.assumeIsolated { (window as? any TypingWindow).map { self?.lostKeys($0) } }
            },
            NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { [weak self] note in
                nonisolated(unsafe) let window = note.object
                MainActor.assumeIsolated { if window is any TypingWindow { self?.letGo = false } }
            },
        ]
    }

    // MARK: Watching

    /// The annotator opens.
    func start() {
        end()
        isWatching = true
        hold = TypingHold()
        loggedRefusals = 0
        lastPress = now
        letGo = false
        let types: NSEvent.EventTypeMask = [.keyDown, .flagsChanged, .leftMouseDown, .rightMouseDown, .otherMouseDown]
        monitor = NSEvent.addLocalMonitorForEvents(matching: types) { [weak self] event in
            self?.heard(event)
            return event
        }
        spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self.map { $0.hold.personSigned(at: $0.now) } }
        }
    }

    /// The annotator closes.
    func stop() {
        guard isWatching else { return }
        let isTakingBack = keeping != nil
        end()
        if !isTakingBack { FocusReturn.shared.annotatorCloses() }
    }

    private func end() {
        isWatching = false
        turn += 1
        let wasWaiting = awaitsApp || keeping != nil
        keeping = nil
        lastRefused = nil
        awaitsApp = false
        if wasWaiting, let window, !window.isKeyWindow { window.typingEnded() }
        tap?.stop()
        tap = nil
        window = nil
        field = nil
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if let spaceObserver { NSWorkspace.shared.notificationCenter.removeObserver(spaceObserver) }
        spaceObserver = nil
    }

    private func heard(_ event: NSEvent) {
        switch event.type {
        case .keyDown:
            guard let window = event.window as? any TypingWindow, window.isKeyWindow, let text = window.firstResponder as? NSTextView else { return }
            if text !== field || window !== self.window { hold.fieldChanged() }
            field = text
            self.window = window
            hold.fieldGotKey(at: now, holding: event.modifierFlags)
        case .flagsChanged:
            hold.modifiersChanged(to: event.modifierFlags, at: now)
        default:
            lastPress = event.timestamp
            hold.personSigned(at: now, inFieldsWindow: window != nil && event.window === window)
        }
        holdKeys()
        guard hold.keepsUntil(fieldNow, at: now) == nil else { return }
        // A sign lapses with nothing more heard.
        DispatchQueue.main.asyncAfter(deadline: .now() + TypingHold.signLasts) { [weak self] in
            guard let self, isWatching else { return }
            holdKeys()
        }
    }

    /// A press outside Vignette's windows, as `OutsideClick` hears it.
    func pressedOutside(_ press: NSEvent, onWindow number: Int) {
        guard isWatching else { return }
        lastPress = press.timestamp
        hold.personSigned(at: press.timestamp)
        if let refused = lastRefused, press.timestamp <= refused.started, Self.owner(of: number) == refused.app.processIdentifier {
            return letIn(refused.app)
        }
        holdKeys()
    }

    /// Asks the window list, which can hold the main thread for up to 18 ms, so only for a press that came before a refusal.
    private static func owner(of window: Int) -> pid_t? {
        let list = CGWindowListCopyWindowInfo(.optionIncludingWindow, CGWindowID(clamping: window)) as? [[CFString: Any]]
        return list?.first?[kCGWindowOwnerPID] as? pid_t
    }

    /// The person pressed a window of `app`, which was refused because it came forward before the press was heard.
    private func letIn(_ app: NSRunningApplication) {
        lastRefused = nil
        obey(.lets(.personsOwn), for: app)
        FocusReturn.shared.letIn(app)
    }

    /// The keys held outside Vignette, and the presses there that `OutsideClick` does not hear, as one of a third
    /// button. macOS 27.3 tells of a press up to half a second late.
    private func readSigns() {
        let types: [CGEventType] = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        let since = types.map { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) }.min() ?? .infinity
        let press = now - since
        if press > lastPress + Self.samePress {
            lastPress = press
            hold.personSigned(at: press)
        }
        hold.modifiersChanged(to: NSEvent.ModifierFlags(rawValue: UInt(CGEventSource.flagsState(.combinedSessionState).rawValue)), at: now)
    }

    private var fieldNow: TypingHold.Field {
        let isMenuOpen = RunLoop.main.currentMode == .eventTracking
        let hasKeys = window?.isKeyWindow == true || awaitsApp || keeping != nil
        let holdsWords = field.flatMap { window?.holdsWords(in: $0) } ?? false
        return .init(hasKeys: hasKeys && !isMenuOpen, holdsWords: holdsWords)
    }

    /// Tells the tap whether a key bound for another app waits, and starts it with the first key typed.
    private func holdKeys() {
        let end = hold.keepsUntil(fieldNow, at: now)
        if tap == nil, end != nil, ModifierTap.trusted(prompt: false) {
            tap = TypingKeyTap.start(boundFor: { [weak self] in self?.keysBound(for: $0) }, ended: { [weak self] reason in
                Log.write("[focus] macOS turned the tap on the keys off: \(reason)")
                self?.tap = nil
            })
        }
        tap?.hold(until: end)
    }

    // MARK: Another app

    /// `app`, which is not Vignette, became the active app. Whether the person went to it.
    func cameForward(_ app: NSRunningApplication) -> Bool {
        guard isWatching else { return true }
        readSigns()
        let answer = hold.cameForward(Self.newcomer(app), over: fieldNow, at: now)
        obey(answer, for: app)
        return [.lets(.personsOwn), .lets(.cameAgain)].contains(answer)
    }

    private func keysBound(for pid: pid_t) {
        guard let app = NSRunningApplication(processIdentifier: pid) else { tap?.giveBack(); return }
        readSigns()
        obey(hold.keyBound(for: Self.newcomer(app), over: fieldNow, at: now), for: app)
    }

    private static func newcomer(_ app: NSRunningApplication) -> TypingHold.Newcomer {
        .init(pid: app.processIdentifier, isOrdinary: app.activationPolicy == .regular && !SystemPrompts.isPromptApp(app))
    }

    private func obey(_ answer: TypingHold.Answer, for app: NSRunningApplication) {
        let name = app.localizedName ?? "?"
        switch answer {
        case .keeps:
            guard let window else { return }
            keep(window, from: app)
        case .lets(let reason):
            if reason == .limit { Log.write("[focus] \(name) gets the keys: it kept coming forward") }
            if reason == .cameAgain { Log.write("[focus] \(name) gets the keys: it came forward again with nothing typed between") }
            letGo = true
            tap?.giveBack()
            let wasWaiting = awaitsApp || keeping != nil
            keeping = nil
            awaitsApp = false
            turn += 1
            if wasWaiting, let window, !window.isKeyWindow { endTyping(in: window) }
        }
    }

    // MARK: Taking the keys back

    private func keep(_ window: any TypingWindow, from app: NSRunningApplication) {
        awaitsApp = false
        turn += 1
        let turn = turn
        let refused = Keeping(app: app, window: window, started: now)
        keeping = refused
        lastRefused = refused
        takeBack(window)
        Task { [weak self] in
            while let self, self.turn == turn, let keeping {
                try? await Task.sleep(for: .milliseconds(10))
                guard self.turn == turn else { return }
                check(keeping)
            }
        }
    }

    private func takeBack(_ window: any TypingWindow) {
        NSApp.activate(ignoringOtherApps: true)
        window.takeKeysBack()
    }

    private func check(_ keeping: Keeping) {
        let isInFront = NSApp.isActive && NSWorkspace.shared.frontmostApplication == .current
        if isInFront, keeping.window.isKeyWindow { return kept(keeping) }
        if isInFront { keeping.window.takeKeysBack() }
        guard now - keeping.started > Self.backWithin else { return }
        self.keeping = nil
        let count = tap?.giveBack() ?? 0
        Log.write("[focus] \(keeping.app.localizedName ?? "?") has the keys: macOS did not give them back to the \(keeping.window.fieldName); \(count) held letters went to the app in front")
        FocusReturn.shared.personWent(to: keeping.app)
        if !keeping.window.isKeyWindow { endTyping(in: keeping.window) }
    }

    private func kept(_ keeping: Keeping) {
        self.keeping = nil
        var typed = 0
        while keeping.window.isKeyWindow, let key = tap?.nextKey() {
            guard let event = key.forField else { continue }
            keeping.window.takeKey(event)
            if key.isDown { typed += 1 }
        }
        holdKeys()
        guard hold.refusalsMade != loggedRefusals else { return }
        loggedRefusals = hold.refusalsMade
        let took = Int(((now - keeping.started) * 1000).rounded())
        Log.write("[focus] the \(keeping.window.fieldName) kept the keys: \(keeping.app.localizedName ?? "?") came forward by itself; back in \(took) ms, \(typed) letters held")
    }

    // MARK: The field loses the keys

    private func lostKeys(_ window: any TypingWindow) {
        if NSApp.isActive {
            justLeft = window
            DispatchQueue.main.async { [weak self] in self?.justLeft = nil }
        }
        guard isWatching, window === self.window else { return window.typingEnded() }
        if keeping != nil || awaitsApp { return }
        let mayBeAnApp = !NSApp.isActive && !letGo && hold.keepsUntil(.init(hasKeys: true, holdsWords: fieldNow.holdsWords), at: now) != nil
        guard mayBeAnApp else {
            // Vignette is still the active app when Spotlight or a launcher takes them.
            if NSApp.isActive { hold.personSigned(at: now) }
            return endTyping(in: window)
        }
        awaitsApp = true
        turn += 1
        let turn = turn
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.appWait) { [weak self] in
            guard let self, self.turn == turn, awaitsApp else { return }
            awaitsApp = false
            tap?.giveBack()
            if window.isKeyWindow { return }
            hold.personSigned(at: now)
            endTyping(in: window)
        }
    }

    private func endTyping(in window: any TypingWindow) {
        tap?.stop()
        tap = nil
        window.typingEnded()
        let name = window.fieldName
        // The window that takes them is key a turn later.
        DispatchQueue.main.async { Log.write("[focus] the \(name) lost the keys to \(Self.keyHolder)") }
    }

    private static var keyHolder: String {
        if let window = NSApp.keyWindow {
            let name = (window as? any TypingWindow)?.fieldName ?? (window.title.isEmpty ? String(describing: type(of: window)) : window.title)
            return "Vignette's \(name)"
        }
        let front = NSWorkspace.shared.frontmostApplication
        return front == .current ? "no window of Vignette's" : front?.localizedName ?? "?"
    }
}

extension NSWindow {
    /// The key `takeKey` hands on now. NSApp's current event is another meanwhile.
    private(set) static var keyHandedOn: NSEvent?

    /// Takes `key`, made from a CGEvent, as NSApplication hands one on.
    func takeKey(_ key: NSEvent) {
        Self.keyHandedOn = key
        defer { Self.keyHandedOn = nil }
        let mayBeShortcut = key.type == .keyDown && key.modifierFlags.contains(.command)
        guard mayBeShortcut else { return sendEvent(key) }
        if performKeyEquivalent(with: key) || NSApp.mainMenu?.performKeyEquivalent(with: key) == true { return }
        // ⌘← and ⌘⌫ are no key equivalents but the field's key bindings, which AppKit looks up for no event made from a CGEvent.
        let rebuilt = NSEvent.keyEvent(
            with: key.type, location: .zero, modifierFlags: key.modifierFlags, timestamp: key.timestamp, windowNumber: windowNumber,
            context: nil, characters: key.characters ?? "", charactersIgnoringModifiers: key.charactersIgnoringModifiers ?? "",
            isARepeat: key.isARepeat, keyCode: key.keyCode)
        sendEvent(rebuilt ?? key)
    }
}
