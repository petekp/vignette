import CoreGraphics
import Foundation

/// Every live ink note's wait this launch, and the notes one turn end answers together: notes sent
/// to one session whose waits end in the same reading of its turn, on one window, share one look at
/// the window and at most one result card. `LiveNoteCards` runs the actions it answers.
struct NoteCardGroups: Equatable {
    /// What notes must share to share a look: the session they went to and the window they were on.
    struct SessionWindow: Hashable {
        /// `AgentDestination.id`.
        let session: String
        let window: CGWindowID?
    }

    struct Reading: Equatable {
        let request: String
        let turn: SessionTurn?
        let replied: Bool
    }

    enum Input: Equatable {
        case sent(String, SessionWindow, reportsTurns: Bool, canLookAgain: Bool)
        /// A note sent with its line held back by the grace period: nothing watches its session's turn
        /// yet, since a turn that ends before the line goes is not this note's.
        case held(String, SessionWindow, reportsTurns: Bool, canLookAgain: Bool)
        /// The held note's line went to its session: it is `sent` now.
        case released(String)
        /// The held note was cancelled before its line went: nothing will be waited for.
        case cancelled(String)
        case delivered(String, failed: Bool, queued: Bool = false)
        /// One reading of each watched note's session's turn, all from one tick.
        case turns([Reading])
        /// A group's look answered: `changed`, the members whose own region changed (empty when the
        /// window could not be compared); `replied`, the members the session has replied to by now;
        /// `uncompared`, the members whose region could not be compared, as when their window changed size;
        /// `inFront`, the window was the frontmost app's frontmost window, so the person sees it; `used`, the members
        /// whose window the person used since they went (`LiveNoteWindowUse`), so its change may be the person's own.
        case looked([String], changed: Set<String>, replied: Set<String>, uncompared: Set<String> = [], inFront: Bool = false,
                    used: Set<String> = [])
        /// The result card for these requests could not be written.
        case cardFailed([String])
        case answer(String)
    }

    enum Action: Equatable {
        case watchTurn
        /// One note's effect. `NoteCardGroups` answers a note's `.watchTurn` and `.lookAgain` as `.watchTurn` and `.look`,
        /// and its `.sayDone` as `.sayDoneQuietly` unless it is the newest of the notes ended together without a result card.
        /// Its `.sayCutShort` is quiet unless it is the newest of the session's notes whose turn ended with it.
        case note(String, NoteCardWait.Effect)
        /// Capture the window once and compare each request's region, in send order.
        case look([String])
        /// One result card for these requests, the one whose change made it first; each takes it
        /// for late answers.
        case makeResultCard(for: [String])
    }

    private struct Entry: Equatable {
        var wait: NoteCardWait
        let sessionWindow: SessionWindow
        let sequence: Int
    }

    private struct Held: Equatable {
        let sessionWindow: SessionWindow
        let reportsTurns: Bool
        let canLookAgain: Bool
    }

    private var entries: [String: Entry] = [:]
    private var held: [String: Held] = [:]
    private var nextSequence = 0

    subscript(request: String) -> NoteCardWait? { entries[request]?.wait }

    var isWatchingAny: Bool { entries.values.contains { $0.wait.isWatching } }

    /// Every list the answer holds is in send order, whatever order the input lists requests in, except
    /// that `makeResultCard` puts the card's maker first.
    mutating func handle(_ input: Input, at now: Date) -> [Action] {
        var actions: [Action] = []
        switch input {
        case .sent(let request, let window, let reportsTurns, let canLookAgain):
            guard entries[request] == nil else { return [] }
            var wait = NoteCardWait(reportsTurns: reportsTurns, hasWindow: window.window != nil, canLookAgain: canLookAgain)
            for effect in wait.handle(.sent, at: now) {
                actions.append(effect == .watchTurn ? .watchTurn : .note(request, effect))
            }
            entries[request] = Entry(wait: wait, sessionWindow: window, sequence: nextSequence)
            nextSequence += 1

        case .held(let request, let window, let reportsTurns, let canLookAgain):
            guard entries[request] == nil else { return [] }
            held[request] = Held(sessionWindow: window, reportsTurns: reportsTurns, canLookAgain: canLookAgain)

        case .released(let request):
            guard let note = held.removeValue(forKey: request) else { return [] }
            return handle(.sent(request, note.sessionWindow, reportsTurns: note.reportsTurns, canLookAgain: note.canLookAgain), at: now)

        case .cancelled(let request):
            held[request] = nil
            entries[request] = nil

        case .delivered(let request, let failed, let queued):
            actions = step(request, .delivered(failed: failed, queued: queued), at: now)

        case .answer(let request):
            actions = step(request, .answer, at: now)

        case .turns(let readings):
            var looks: [SessionWindow: [String]] = [:]
            var windows: [SessionWindow] = []
            let known = readings.compactMap { reading in entries[reading.request].map { (reading, $0.sequence) } }
            for (reading, _) in known.sorted(by: { $0.1 < $1.1 }) {
                guard var entry = entries[reading.request], entry.wait.isWatching else { continue }
                let effects = entry.wait.handle(.turn(reading.turn, replied: reading.replied), at: now)
                entries[reading.request] = entry
                for effect in effects {
                    guard effect == .lookAgain else {
                        actions.append(.note(reading.request, effect))
                        continue
                    }
                    if looks[entry.sessionWindow] == nil { windows.append(entry.sessionWindow) }
                    looks[entry.sessionWindow, default: []].append(reading.request)
                }
            }
            actions = sayingCutShortOnce(actions)
            actions += windows.compactMap { looks[$0].map(Action.look) }

        case .looked(let requests, let changed, let replied, let uncompared, let inFront, let used):
            let looking = requests.compactMap { id in entries[id].flatMap { $0.wait.isLookingAgain ? (id, $0.sequence) : nil } }
            let live = looking.sorted { $0.1 < $1.1 }.map(\.0)
            // A reply is its note's own result, and a region that could not be compared says nothing
            // about the card, so neither makes the card nor is answered by it.
            let members = live.filter { !replied.contains($0) && !uncompared.contains($0) }
            let changedMembers = members.filter(changed.contains)
            // The person sees a window in front change, so a picture of it would tell them nothing.
            let maker = inFront ? nil : changedMembers.first { !used.contains($0) }
            var done: [Action] = []
            for id in live {
                let outcome: NoteCardWait.LookOutcome
                if replied.contains(id) { outcome = .replied }
                else if changedMembers.isEmpty || !members.contains(id) { outcome = .noCard }
                else if inFront { outcome = .windowInFront }
                else if maker != nil { outcome = .cardMade }
                else { outcome = changedMembers.contains(id) ? .personUsedWindow : .noCard }
                done += step(id, .lookedAgain(outcome), at: now)
            }
            if let maker { actions.append(.makeResultCard(for: [maker] + members.filter { $0 != maker })) }
            actions += Self.sayingDoneOnce(done, quietlyAll: maker != nil)

        case .cardFailed(let requests):
            let sequenced = requests.compactMap { id in entries[id].map { (id, $0.sequence) } }
            for (id, _) in sequenced.sorted(by: { $0.1 < $1.1 }) { actions += step(id, .cardFailed, at: now) }
            actions = Self.sayingDoneOnce(actions, quietlyAll: false)
        }
        // A wait can end by its time limits, with no input of its own, so every input lets the finished ones go.
        entries = entries.filter { !$0.value.wait.isFinished(at: now) }
        return actions
    }

    /// Only the newest note, the last in `actions`, says Done aloud: a loud Done brings a card that is
    /// off screen back as a lone thumbnail, and one per note is the flood the grouping removes.
    private static func sayingDoneOnce(_ actions: [Action], quietlyAll: Bool) -> [Action] {
        let newest = actions.lastIndex { if case .note(_, .sayDone) = $0 { return true } else { return false } }
        return actions.enumerated().map { index, action in
            guard case .note(let id, .sayDone) = action, quietlyAll || index != newest else { return action }
            return .note(id, .sayDoneQuietly)
        }
    }

    /// Only a session's newest note says aloud that the turn was cut short, as only one says Done.
    private func sayingCutShortOnce(_ actions: [Action]) -> [Action] {
        var newest: [String: Int] = [:]
        for (index, action) in actions.enumerated() {
            if case .note(let id, .sayCutShort) = action, let session = entries[id]?.sessionWindow.session { newest[session] = index }
        }
        return actions.enumerated().map { index, action in
            guard case .note(let id, .sayCutShort(let how, _)) = action else { return action }
            return .note(id, .sayCutShort(how, quietly: !newest.values.contains(index)))
        }
    }

    private mutating func step(_ request: String, _ event: NoteCardWait.Event, at now: Date) -> [Action] {
        guard var entry = entries[request] else { return [] }
        let effects = entry.wait.handle(event, at: now)
        entries[request] = entry
        return effects.map { .note(request, $0) }
    }
}
