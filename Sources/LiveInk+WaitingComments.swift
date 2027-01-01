import AppKit

/// The unsent comments out of sight, which the menu bar icon counts, and the one the person chose to go back to.
@MainActor
final class WaitingComments {
    /// A comment chosen in the menu, whose field opens once the person can see it (`LiveInk.openComingComment`).
    struct Coming {
        let pin: Mark.ID
        /// Nil until its window was asked forward.
        var asked: Asked?
    }

    struct Asked {
        /// The pin the field was on, and the app in front. Once either is another, the person went elsewhere.
        let open: Mark.ID?
        let front: pid_t?
        let until: CFTimeInterval
        var shownSince: CFTimeInterval?
    }

    /// The pins that were away when last looked at (`LiveInk.followPinsInSight`).
    var pins: Set<Mark.ID> = [] { didSet { if pins.count != oldValue.count { onCount?() } } }
    var onCount: (() -> Void)?
    var coming: Coming?
}

/// One of them, as the menu lists it.
struct WaitingComment: Equatable {
    let id: Mark.ID
    let words: String
    /// What it is on: its window's title, or else its app. Nil on no window, which only another Space hides.
    let place: String?
    /// Why it is out of sight, such as "behind Notes", on a window that is on the screen.
    let hidden: String?

    /// The most of a window's title that is said after the comment's words.
    private static let placeLimit = 40

    private var hiddenAfterComma: String { hidden.map { ", \($0)" } ?? "" }

    var title: String { Shown.message(words).text ?? place.flatMap { Shown.message($0).text } ?? "On another Space" }

    var subtitle: String {
        guard Shown.message(words).text != nil else { return "No words yet" + hiddenAfterComma }
        guard let place else { return "On another Space" }
        let short = place.count > Self.placeLimit ? place.prefix(Self.placeLimit - 1).trimmingCharacters(in: .whitespaces) + "…" : place
        return "On \(short)\(hiddenAfterComma)"
    }

    static func heading(_ count: Int) -> String { count == 1 ? "1 comment not sent" : "\(count) comments not sent" }
}

extension LiveInk {
    /// How long a chosen comment's window has to come forward.
    private static let comingLimit: CFTimeInterval = 5
    /// How long its app has to take the keys once the window can be seen, before the field takes them anyway.
    private static let activationLimit: CFTimeInterval = 0.6

    /// The comments out of sight, by number.
    var waitingComments: [WaitingComment] {
        let away = pinsAway
        return pins.unsent.filter { away.contains($0.id) }.map { entry in
            WaitingComment(id: entry.id, words: entry.words, place: windows.tracked(under: entry.id).flatMap { $0.title ?? $0.app },
                           hidden: windows.whyHidden(entry.id))
        }
    }

    /// Brings the comment into sight, from the Dock or another Space too, and then opens it.
    func goTo(_ id: Mark.ID) {
        guard let entry = pins.entry(id) else { return }
        waiting.coming = WaitingComments.Coming(pin: id)
        Log.write("[live-ink] going to pin \(entry.number)")
        openComingComment()
    }

    /// Opens the chosen comment once it can be seen and its app has the keys, which would take them from a field opened
    /// before. The main run loop asks before each wait, as it does `openFieldOnPutBack`.
    func openComingComment() {
        guard let coming = waiting.coming else { return }
        guard pins.entry(coming.pin) != nil, !isInking else { return leaveComing("the person went elsewhere") }
        // Words still on their way may send every comment in sight, and this one is not meant to go.
        guard !isListening else { return }
        guard let asked = coming.asked else { return askForward(coming.pin) }
        let window = windows.tracked(under: coming.pin), now = CACurrentMediaTime()
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let isElsewhere = pins.open != asked.open || ![asked.front, window?.pid, ProcessInfo.processInfo.processIdentifier].contains(front)
        guard !isElsewhere else { return leaveComing("the person went elsewhere") }
        guard now < asked.until else { return leaveComing("it did not come into sight") }
        guard mayInk(), !waitingPins.contains(coming.pin) else { return }
        let since = asked.shownSince ?? now
        waiting.coming?.asked?.shownSince = since
        if let window {
            let hasKeys = window.host?.isKeyWindow ?? (front == window.pid)
            guard hasKeys || now - since >= Self.activationLimit else { return }
        }
        // The words of a field by the pointer are on no pin that would keep them.
        let wouldLoseWords = noteHangsAtPointer && note?.isEmpty == false
        guard !wouldLoseWords else { return leaveComing("the field by the pointer has words") }
        waiting.coming = nil
        FocusReturn.shared.sessionStarting()
        openField(on: coming.pin)
    }

    private func askForward(_ id: Mark.ID) {
        waiting.coming?.asked = WaitingComments.Asked(open: pins.open, front: NSWorkspace.shared.frontmostApplication?.processIdentifier,
                                                      until: CACurrentMediaTime() + Self.comingLimit)
        if let window = windows.tracked(under: id) { return windows.bringForward(window) }
        guard let overlay = surfaces.first(where: { $0.marks.contains { $0.id == id } })?.overlay, !overlay.isOnActiveSpace else { return }
        NSApp.activate(ignoringOtherApps: true)
        overlay.makeKeyAndOrderFront(nil)
    }

    private func leaveComing(_ why: String) {
        waiting.coming = nil
        Log.write("[live-ink] the chosen comment did not open: \(why)")
    }
}
