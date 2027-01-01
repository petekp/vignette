import AppKit

/// The unsent comments out of sight, which the menu bar icon counts, and the one the person chose to go back to.
@MainActor
final class WaitingComments {
    /// A comment chosen in the menu, whose field opens once the person can see it (`LiveInk.openComingComment`).
    struct Coming {
        let pin: Mark.ID
        /// Until when the stack or the annotator may still be closing. Nil until one of them was seen up.
        var screenFreeBy: CFTimeInterval?
        /// Nil until its window was asked forward.
        var asked: Asked?
    }

    struct Asked {
        /// The pin the field was on, and the app in front. Once either is another, the person went elsewhere.
        let open: Mark.ID?
        let front: pid_t?
        let at: CFTimeInterval
        /// Since when its window is on the screen.
        var shownSince: CFTimeInterval?
    }

    /// The pins that were away when last looked at (`LiveInk.followPinsInSight`).
    var pins: Set<Mark.ID> = [] { didSet { if pins.count != oldValue.count { onCount?() } } }
    var onCount: (() -> Void)?
    var coming: Coming?
    /// Says why a chosen comment did not open.
    var notice: LiveInkOverlay?

    var frontApp: () -> pid_t? = { NSWorkspace.shared.frontmostApplication?.processIdentifier }
    /// The app in front while a comment is coming. Asking macOS takes 2 to 4 ms, too long for every turn of the run loop.
    private(set) var front: pid_t?
    private var activations: Any?

    func come(_ pin: Mark.ID) {
        coming = Coming(pin: pin)
        front = frontApp()
        guard activations == nil else { return }
        activations = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.front = self?.frontApp() } }
    }

    func end() {
        coming = nil
        activations.map(NSWorkspace.shared.notificationCenter.removeObserver)
        activations = nil
    }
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

    static func heading(_ count: Int) -> String { "\(count) unsent comment\(count == 1 ? "" : "s") out of sight" }
}

extension LiveInk {
    /// How long a chosen comment's window has to come forward.
    private static let comingLimit: CFTimeInterval = 3
    /// How long its app has to take the keys once the window can be seen, before the field takes them anyway.
    private static let activationLimit: CFTimeInterval = 0.6
    /// How long the stack or the annotator has to close, as the press on the menu bar makes it.
    private static let screenLimit: CFTimeInterval = 1
    /// How long macOS has to go to the Space of a comment on no window.
    private static let spaceLimit: CFTimeInterval = 0.7

    /// The comments out of sight, by number.
    var waitingComments: [WaitingComment] {
        let away = pinsAway, entries = pins.unsent.filter { away.contains($0.id) }
        guard !entries.isEmpty else { return [] }
        let list = windows.windowList(), on = entries.map { windows.tracked(under: $0.id) }, titles = windows.titles(of: on.compactMap { $0 })
        return zip(entries, on).map { entry, window in
            WaitingComment(id: entry.id, words: entry.words, place: window.flatMap { titles[$0.id] ?? $0.app },
                           hidden: windows.whyHidden(entry.id, in: list))
        }
    }

    /// Brings the comment into sight, from the Dock or another Space too, and then opens it.
    func goTo(_ id: Mark.ID) {
        guard let entry = pins.entry(id) else { return }
        waiting.come(id)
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
        let now = CACurrentMediaTime()
        guard let asked = coming.asked else {
            guard !mayInk() else { return askForward(coming.pin) }
            guard let by = coming.screenFreeBy else {
                waiting.coming?.screenFreeBy = now + Self.screenLimit
                return lookAgain(after: Self.screenLimit)
            }
            return now < by ? () : leaveComing("the stack or the annotator is up", saying: Self.screenTaken)
        }
        guard pins.open == asked.open else { return leaveComing("the person went to another comment") }
        let window = windows.tracked(under: coming.pin)
        let isElsewhere = ![asked.front, window?.pid, ProcessInfo.processInfo.processIdentifier].contains(waiting.front)
        guard !isElsewhere else { return leaveComing("another app came forward", saying: Self.anotherCameForward) }
        guard now - asked.at < Self.comingLimit else { return leaveComing("it did not come into sight", saying: whyNotOpened(coming.pin)) }
        guard mayInk() else { return }
        guard window.map({ hasCome($0, since: asked.shownSince, at: now) }) ?? isOnThisSpace(coming.pin, since: asked.at, at: now) else { return }
        bringPastEdge(coming.pin)
        guard windows.edgePast(coming.pin) == nil, !windows.coveredByWindows.contains(coming.pin) else { return }
        // The words of a field by the pointer are on no pin that would keep them.
        let wouldLoseWords = noteHangsAtPointer && note?.isEmpty == false
        guard !wouldLoseWords else { return leaveComing("the field by the pointer has words", saying: Self.stillWriting) }
        waiting.end()
        FocusReturn.shared.sessionStarting()
        openField(on: coming.pin)
    }

    private func askForward(_ id: Mark.ID) {
        waiting.coming?.asked = WaitingComments.Asked(open: pins.open, front: waiting.front, at: CACurrentMediaTime())
        lookAgain(after: Self.comingLimit)
        if let window = windows.tracked(under: id) { return windows.bringForward(window) }
        guard let overlay = surfaces.first(where: { $0.marks.contains { $0.id == id } })?.overlay, !overlay.isOnActiveSpace else { return }
        lookAgain(after: Self.spaceLimit)
        NSApp.activate(ignoringOtherApps: true)
        overlay.makeKeyAndOrderFront(nil)
    }

    /// The run loop may have nothing else to wake it by then.
    private func lookAgain(after wait: CFTimeInterval) {
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in self?.openComingComment() }
    }

    /// Whether `window` is back on the screen, and its app has the keys or had the time to take them.
    private func hasCome(_ window: LiveWindows.Tracked, since: CFTimeInterval?, at now: CFTimeInterval) -> Bool {
        guard window.onScreen, !window.isAway else { return false }
        waiting.coming?.asked?.shownSince = since ?? now
        return window.host?.isKeyWindow ?? (waiting.front == window.pid) || now - (since ?? now) >= Self.activationLimit
    }

    /// Whether a comment on no window is on the Space the person sees. Once macOS had the time to go to its Space and did
    /// not, the comment comes to this one.
    private func isOnThisSpace(_ id: Mark.ID, since: CFTimeInterval, at now: CFTimeInterval) -> Bool {
        guard waitingPins.contains(id) else { return true }
        guard now - since >= Self.spaceLimit, let mark = screenMarks.first(where: { $0.id == id }) else { return false }
        let among = activeSurfaces()
        guard let home = home(of: mark, among: among) else { return false }
        for surface in surfaces { surface.marks.removeAll { $0.id == id } }
        add(mark, on: home, among: among, markStyle: Settings.shared.data.ui.markStyle)
        dropPrepared()
        closeEmpty(fade: 0)
        showMarks()
        Log.write("[live-ink] the chosen comment came to this Space")
        return true
    }

    /// A chosen comment past its window's edge or the screen's goes the least way into the part of its window that shows.
    /// It is no step of Undo, which would put it out of sight again.
    private func bringPastEdge(_ id: Mark.ID) {
        guard windows.edgePast(id) != nil, let window = windows.tracked(under: id), let room = room(for: id), let pin = boxPin(id)?.pin,
              let screen = StateReport.screenFrames.max(by: { Self.shared($0, window.frame) < Self.shared($1, window.frame) }) else { return }
        let here = screen.offsetBy(dx: -window.frame.minX, dy: -window.frame.minY), shown = here.intersection(room)
        guard !shown.isEmpty else { return }
        let inside = LiveBoxDrag.fitted(pin.place, in: shown), marker = pin.put(at: inside).square(Settings.shared.data.ui.markStyle.pin)
        let place = LiveBoxDrag.fitted(inside.offsetBy(Self.offset(moving: marker, into: here)), in: shown)
        boxes.motions[id, default: LiveBoxMotion()].jumped(by: LiveBoxSides(from: place, to: pin.place))
        makeRoomForLight(of: id, in: room)
        putBox(id, at: place)
        windows.lookForCovered()
        boxes.pictureDue(for: id) { [weak self] in self?.takePictureOfMoved() }
        Log.write("[live-ink] the chosen comment came in from past an edge")
    }

    private static func shared(_ a: CGRect, _ b: CGRect) -> CGFloat {
        let both = a.intersection(b)
        return both.isNull ? 0 : both.width * both.height
    }

    // MARK: When it does not open

    static let screenTaken = "Your screenshots are open. You can close them and choose the comment again."
    static let anotherCameForward = "Another app came forward first. You can choose the comment again."
    static let stillWriting = "You're still writing another comment. You can finish it and choose this one again."

    private func whyNotOpened(_ id: Mark.ID) -> String {
        guard mayInk() else { return Self.screenTaken }
        if let hidden = windows.whyHidden(id, in: windows.windowList()) { return "The comment is still \(hidden). You can open it once you see it." }
        guard let app = windows.tracked(under: id)?.app else { return "Vignette couldn't bring the comment into sight. You can choose it again." }
        return "\(app)'s window didn't come forward. You can open it to see the comment."
    }

    /// With `reason`, says by the pointer why the comment stays closed. It needs none once the person went to another one.
    private func leaveComing(_ why: String, saying reason: String? = nil) {
        waiting.end()
        Log.write("[live-ink] the chosen comment did not open: \(why)")
        if let reason { say(reason) }
    }

    /// On an overlay of its own, over the stack and the annotator, so that no comment rises over them with it.
    private func say(_ reason: String) {
        let pointer = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(pointer, $0.frame, false) }) ?? NSScreen.main,
              let display = Self.display(of: screen) else { return }
        waiting.notice?.close(after: 0)
        let overlay = LiveInkOverlay(screen: screen, display: display)
        overlay.keepAboveMenus(true)
        overlay.showNotice(reason, at: CGPoint(x: pointer.x, y: StateReport.primaryHeight - pointer.y))
        waiting.notice = overlay
        DispatchQueue.main.asyncAfter(deadline: .now() + LiveNotice.duration) { [weak self] in
            overlay.close(after: 0)
            if self?.waiting.notice === overlay { self?.waiting.notice = nil }
        }
    }
}
