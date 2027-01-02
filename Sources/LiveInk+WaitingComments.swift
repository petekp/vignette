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
        /// Its window did not come, and its app is asked whether it closed it.
        var isAskingForWindow = false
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
    /// Says why a chosen comment did not open, or what its picture leaves out.
    var notice: LiveInkOverlay?

    var frontApp: () -> pid_t? = { NSWorkspace.shared.frontmostApplication?.processIdentifier }
    /// The app in front while a comment is coming. Asking macOS takes 2 to 4 ms, too long for every turn of the run loop.
    private(set) var front: pid_t?
    /// Where macOS says that an app came forward.
    var activations = NSWorkspace.shared.notificationCenter
    private var watch: Any?

    func come(_ pin: Mark.ID) {
        coming = Coming(pin: pin)
        front = frontApp()
        guard watch == nil else { return }
        watch = activations.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] notice in
            // Asked as the notice comes, macOS may still answer with the app that was in front before.
            let app = notice.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication, pid = app?.processIdentifier
            MainActor.assumeIsolated { self?.front = pid ?? self?.frontApp() }
        }
    }

    func end() {
        coming = nil
        watch.map(activations.removeObserver)
        watch = nil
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
    /// How long the stack or the annotator has to close.
    private static let screenLimit: CFTimeInterval = 1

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
                lookAgain(after: Self.screenLimit)
                return leaveScreenshots(for: coming.pin)
            }
            return now < by ? () : leaveComing("the stack or the annotator is up", saying: Self.screenTaken)
        }
        guard pins.open == asked.open else { return leaveComing("the person went to another comment") }
        let window = windows.tracked(under: coming.pin)
        let isElsewhere = ![asked.front, window?.pid, ProcessInfo.processInfo.processIdentifier].contains(waiting.front)
        guard !isElsewhere else { return leaveComing("the person went to another app") }
        guard now - asked.at < Self.comingLimit else { return windowDidNotCome(window, for: coming) }
        guard mayInk() else { return }
        guard window.map({ hasCome($0, since: asked.shownSince, at: now) }) ?? comesToThisSpace(coming.pin) else { return }
        let edge = windows.placeAtEdge(of: coming.pin), isOffEveryScreen = edge == nil && windows.edgePast(coming.pin) != nil
        guard !isOffEveryScreen else { return }
        if let cover = windows.cover(of: coming.pin, at: edge, in: windows.windowList()) {
            return cover.stays ? leaveComing("it is \(cover.words)", saying: Self.notice(hidden: cover.words)) : ()
        }
        showAtEdge(coming.pin)
        openChosen(coming.pin)
    }

    private func openChosen(_ id: Mark.ID) {
        FocusReturn.shared.sessionStarting()
        guard openField(on: id) else { return leaveComing("it is not on the screen", saying: whyNotOpened(id)) }
        // The field hangs where the marker will be, which may still be on its way there.
        if windows.atEdge != nil { drawBox(id) }
        waiting.end()
    }

    /// A window that its app closed and keeps never comes, so the chosen comment stays on the screen without it, as when a
    /// window is gone.
    private func windowDidNotCome(_ window: LiveWindows.Tracked?, for coming: WaitingComments.Coming) {
        func leave() { leaveComing("it did not come into sight", saying: whyNotOpened(coming.pin)) }
        guard let window, waiting.front == window.pid else { return leave() }
        guard !coming.isAskingForWindow else { return }
        waiting.coming?.isAskingForWindow = true
        windows.isClosedAndKept(window) { [weak self] isKept in
            guard let self, let now = waiting.coming, now.pin == coming.pin, now.isAskingForWindow else { return }
            let isStillWanted = now.asked?.open == pins.open && waiting.front == window.pid && mayInk() && !isInking && !isListening
            guard isKept, isStillWanted, !window.onScreen else { return leave() }
            Log.write("[live-ink] window=\(window.id) is closed and kept: the chosen comment stays on the screen")
            windows.letGo(of: coming.pin)
            openChosen(coming.pin)
        }
    }

    /// Closes the stack or the annotator as a press outside does. It gives the keys back to the app the person was in, which would
    /// then come over the comment's window, so that window's app is the one they go to.
    private func leaveScreenshots(for id: Mark.ID) {
        if let app = windows.tracked(under: id).flatMap({ NSRunningApplication(processIdentifier: $0.pid) }) { FocusReturn.shared.personWent(to: app) }
        OutsideClick.leave()
    }

    private func askForward(_ id: Mark.ID) {
        waiting.coming?.asked = WaitingComments.Asked(open: pins.open, front: waiting.front, at: CACurrentMediaTime())
        lookAgain(after: Self.comingLimit)
        if let window = windows.tracked(under: id) { windows.bringForward(window) }
    }

    /// The run loop may have nothing else to wake it by then.
    private func lookAgain(after wait: CFTimeInterval) {
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in self?.openComingComment() }
    }

    /// Whether `window` is back on the screen, and its app has the keys or had the time to take them. An app in front takes them
    /// from a field that has them a moment later.
    private func hasCome(_ window: LiveWindows.Tracked, since: CFTimeInterval?, at now: CFTimeInterval) -> Bool {
        guard window.onScreen, !window.isAway else { return false }
        if since == nil { lookAgain(after: Self.activationLimit) }
        waiting.coming?.asked?.shownSince = since ?? now
        let hasKeys = window.host?.isKeyWindow ?? (waiting.front == window.pid && note?.hasKeys != true)
        return hasKeys || now - (since ?? now) >= Self.activationLimit
    }

    /// Whether a comment on no window is on the Space the person sees, where it is brought from another one: there is no window
    /// that macOS could go to.
    private func comesToThisSpace(_ id: Mark.ID) -> Bool {
        guard waitingPins.contains(id) else { return true }
        guard let there = screenMarks.first(where: { $0.id == id }) else { return false }
        let among = activeSurfaces(), mark = LiveWindows.translated(there, by: offsetIntoSight(of: there))
        guard let home = home(of: mark, among: among) else { return false }
        for surface in surfaces { surface.marks.removeAll { $0.id == id } }
        add(mark, on: home, among: among, markStyle: Settings.shared.data.ui.markStyle)
        // A closed window cannot be pictured again.
        if prepared?.of.isLastPicture != true { dropPrepared() }
        drawingOn.insert(id)
        showMarks()
        if notePlace?.anchor == id {
            keepWords()
            closeNote()
        }
        closeEmpty(fade: 0)
        Log.write("[live-ink] the chosen comment came to this Space")
        return true
    }

    // MARK: When it does not open

    static let screenTaken = "Your screenshots are open. You can close them and choose the comment again."
    static func notice(hidden words: String) -> String { "The comment is \(words). You'll see it once that window is out of the way." }

    private func whyNotOpened(_ id: Mark.ID) -> String {
        guard mayInk() else { return Self.screenTaken }
        if windows.edgePast(id) != nil { return "The comment's window is off the screen. You'll see it once you move the window." }
        if let cover = windows.cover(of: id, in: windows.windowList()) { return Self.notice(hidden: cover.words) }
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
    func say(_ reason: String) {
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
