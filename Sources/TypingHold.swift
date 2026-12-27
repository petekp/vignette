import AppKit

/// Whether a field being typed in keeps the keys when another app comes forward. macOS does not say who
/// brought an app forward, so this reads it from what came just before: the keys the field got and the
/// person's own signs of leaving. A pure value; times are seconds since the Mac started.
struct TypingHold {
    struct Newcomer: Equatable {
        let pid: pid_t
        /// It has a Dock icon. Spotlight, launchers, password prompts and macOS's permission dialogs have
        /// none, and always get the keys.
        let isOrdinary: Bool
    }

    struct Field {
        /// It has the keys, or lost them so lately that the app that took them is not known yet.
        var hasKeys: Bool
        var holdsWords: Bool
    }

    enum Answer: Equatable {
        case keeps
        case lets(Reason)
    }

    enum Reason: Equatable {
        case notOrdinary
        case notTyping
        /// The person's own switch.
        case personsOwn
        /// It came forward again with no key typed since it was refused, as when the person asks for it in a
        /// way that leaves no sign.
        case cameAgain
        case limit
    }

    /// How long after a key the person still counts as typing in a field that holds no words.
    static let typingLasts: TimeInterval = 5
    /// How long a sign stands once the field got a key after it.
    static let signLasts: TimeInterval = 1
    /// An app may activate more than once as it comes forward: within this long it is the same coming.
    static let comingLasts: TimeInterval = 1
    /// How many times one app may activate in one coming before it gets its way.
    static let activations = 5
    /// How many times within `refusalsCount` seconds one app is refused before it gets its way.
    static let refusals = 3
    static let refusalsCount: TimeInterval = 10

    private struct Refusal {
        let pid: pid_t
        let at: TimeInterval
        /// How often the app activated. None yet when only a key on its way to it was heard.
        var activations: Int
    }

    private struct Sign {
        let at: TimeInterval
        var fieldGotKeyAfter: Bool
    }

    private var lastKey: TimeInterval?
    private var sign: Sign?
    private var heldModifiers: NSEvent.ModifierFlags = []
    private var fieldGotKeyInHold = false
    private var refused: [Refusal] = []
    private var typedSinceRefusal = false

    /// The modifiers of a shortcut that may lead away. Shift types.
    static let shortcutModifiers: NSEvent.ModifierFlags = [.command, .control, .option, .function]

    /// How many times an app was refused since the annotator opened.
    private(set) var refusalsMade = 0

    /// A key goes to another field than the last one did.
    mutating func fieldChanged() { lastKey = nil }

    /// The field got a key itself, rather than one held back for it. `flags` are the key's own: another app may
    /// have had the keys when a modifier was let go, as Spotlight has after ⌘Space.
    mutating func fieldGotKey(at now: TimeInterval, holding flags: NSEvent.ModifierFlags = []) {
        // An arrow key carries Globe's flag with Globe up.
        heldModifiers = flags.intersection(Self.shortcutModifiers).subtracting(.function).union(heldModifiers.intersection(flags).intersection(.function))
        lastKey = now
        typedSinceRefusal = true
        sign?.fieldGotKeyAfter = true
        if !heldModifiers.isEmpty { fieldGotKeyInHold = true }
    }

    /// Something the person did at `time` that may bring another app forward, such as a press of the mouse.
    /// One inside the field's own window counts as going on there.
    mutating func personSigned(at time: TimeInterval, inFieldsWindow: Bool = false) {
        let gotKeyAfter = lastKey.map { $0 > time } ?? false
        sign = Sign(at: time, fieldGotKeyAfter: inFieldsWindow || gotKeyAfter)
    }

    /// Letting go is the sign. A shortcut the field took, such as ⌘V, is one that lapses: ⌘Tab may have
    /// followed it in the same hold.
    mutating func modifiersChanged(to flags: NSEvent.ModifierFlags, at now: TimeInterval) {
        let held = flags.intersection(Self.shortcutModifiers)
        guard held != heldModifiers else { return }
        if heldModifiers.isEmpty { fieldGotKeyInHold = false }
        heldModifiers = held
        sign = Sign(at: now, fieldGotKeyAfter: fieldGotKeyInHold)
    }

    /// `app` became the active app.
    mutating func cameForward(_ app: Newcomer, over field: Field, at now: TimeInterval) -> Answer {
        if let last = refused.indices.last, isRefusedStill(app, at: now) {
            refused[last].activations += 1
            return refused[last].activations > Self.activations ? .lets(.limit) : .keeps
        }
        return answer(to: app, over: field, at: now, activations: 1)
    }

    /// A key typed for the field is on its way to `app`.
    mutating func keyBound(for app: Newcomer, over field: Field, at now: TimeInterval) -> Answer {
        isRefusedStill(app, at: now) ? .keeps : answer(to: app, over: field, at: now, activations: 0)
    }

    /// When an ordinary app that comes forward stops being refused, if nothing else happens first. Nil when it
    /// would get the keys now.
    func keepsUntil(_ field: Field, at now: TimeInterval) -> TimeInterval? {
        guard field.hasKeys, !hasSign(at: now), let lastKey else { return nil }
        if field.holdsWords { return .infinity }
        let end = lastKey + Self.typingLasts
        return end >= now ? end : nil
    }

    private func isSameComing(_ app: Newcomer, at now: TimeInterval) -> Bool {
        refused.last.map { $0.pid == app.pid && now - $0.at <= Self.comingLasts } ?? false
    }

    private func isRefusedStill(_ app: Newcomer, at now: TimeInterval) -> Bool {
        isSameComing(app, at: now) && !hasSign(at: now)
    }

    private func hasSign(at now: TimeInterval) -> Bool {
        guard heldModifiers.isEmpty else { return true }
        return sign.map { !$0.fieldGotKeyAfter || now - $0.at < Self.signLasts } ?? false
    }

    private mutating func answer(to app: Newcomer, over field: Field, at now: TimeInterval, activations: Int) -> Answer {
        guard app.isOrdinary else { return .lets(.notOrdinary) }
        guard !hasSign(at: now) else { return .lets(.personsOwn) }
        guard keepsUntil(field, at: now) != nil else { return .lets(.notTyping) }
        let askedAgain = refused.last?.pid == app.pid && !typedSinceRefusal && !isSameComing(app, at: now)
        if askedAgain { return .lets(.cameAgain) }
        refused.removeAll { now - $0.at > Self.refusalsCount }
        if refused.count(where: { $0.pid == app.pid }) >= Self.refusals { return .lets(.limit) }
        refused.append(Refusal(pid: app.pid, at: now, activations: activations))
        typedSinceRefusal = false
        refusalsMade += 1
        return .keeps
    }
}
