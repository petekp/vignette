import Foundation

/// Every call blocks on a subprocess or the disk, so none runs on the main thread.
protocol AgentConnection: Sendable {
    var client: AgentClient { get }
    /// Whether this route's last list may stand in while a fresh one is asked for. Claude Code's may
    /// not: herdr's focus is read in the same job as its list, so a kept list would let the pick
    /// settle on the session used last before the focus arrives.
    var keepsList: Bool { get }
    /// The sessions this route can address right now. Empty when the route cannot enumerate.
    func destinations() -> [AgentDestination]
    /// The same, with each session in `ids` it finds by id though it lists only recent ones.
    func destinations(including ids: [String]) -> [AgentDestination]
    func submit(_ line: String, to destination: AgentDestination) -> SubmissionOutcome
    /// The same, answering `completion` off the main thread. The default runs `submit` on a pool
    /// thread; a route that waits on something it can poll answers when that comes. `watching` says
    /// what the caller reads once the line is in.
    func submit(_ line: String, to destination: AgentDestination, watching: LineWatch,
                completion: @escaping @Sendable (SubmissionOutcome) -> Void)
    /// Where the session is in its turns, or nil when the route cannot tell.
    func turn(of destination: AgentDestination) -> SessionTurn?
    /// Whether `turn(of:)` can tell a turn's start and end; a note card to a route that cannot is not watched.
    var reportsTurns: Bool { get }
    /// Where a line this route left in a queue (`SubmissionOutcome.queued`'s `line`) stands now. Nil
    /// from a route with no queue to look at.
    func look(at line: QueuedLine, carrying text: String?) -> QueuedLine.State?
    /// Takes a line this route left in a queue back out, before the session starts it.
    func withdraw(_ line: QueuedLine) -> QueuedLine.Withdrawal
}

/// What the sender of a line reads of it once it is in.
enum LineWatch {
    /// The session's queue that holds it (`look(at:carrying:)`).
    case queue
    /// The session's turn (`turn(of:)`), and not the queue. A route that must start reading before the line goes does so.
    case turn
    case queueAndTurn
}

/// Where a session is in its turns, as far as a request sent to it is concerned.
enum SessionTurn: Equatable {
    /// A sent request's turn has not started.
    case waiting
    case busy
    /// Busy, and stopped until the person answers it in the session's own app: a permission
    /// prompt or a question it asked there.
    case awaitingPerson
    case idle
    /// Idle, after a turn that ended before its work was done.
    case cutShort(CutShort)

    var isBusy: Bool { self == .busy || self == .awaitingPerson }
}

/// Why a session's turn ended before its work was done.
enum CutShort: Hashable, Sendable {
    /// An error ended it, such as one from the model's API.
    case failed
    /// The person stopped it in the session's own app.
    case interrupted
}

extension AgentConnection {
    var keepsList: Bool { false }
    func destinations(including ids: [String]) -> [AgentDestination] { destinations() }
    func turn(of destination: AgentDestination) -> SessionTurn? { nil }
    var reportsTurns: Bool { false }
    func look(at line: QueuedLine, carrying text: String?) -> QueuedLine.State? { nil }
    func withdraw(_ line: QueuedLine) -> QueuedLine.Withdrawal { .failed(detail: "\(client.label) has no queue") }

    func submit(_ line: String, to destination: AgentDestination, watching: LineWatch,
                completion: @escaping @Sendable (SubmissionOutcome) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async { completion(submit(line, to: destination)) }
    }
}
