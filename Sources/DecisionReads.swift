import AppKit

/// What the decision rail reads of an open card's sends and changes nothing of.
@MainActor
struct DecisionReads {
    /// The sends that picked an option and reached their client (`ScreenshotRequests.picks(of:)`).
    var sent: (ScreenshotKey) -> [DecisionRail.Sent] = { _ in [] }
    /// What came of the card's sends since its answer at this time.
    var progress: (ScreenshotKey, _ since: Date) -> DecisionProgress? = { _, _ in nil }
    /// Whether the drawing holds anything of the person's that did not go with the card's newest send.
    var isNew: (ScreenshotKey, Drawing, @escaping (Bool) -> Void) -> Void = { _, _, answer in answer(false) }
    /// Opens the picture the agent sent back.
    var show: (URL) -> Void = { _ in }
}

/// The person's own part of a drawing: their marks, where each pin they wrote on is, and their comments. An
/// agent's answer on a pin, or its session's name, changes nothing here.
struct DecisionDrawing: Equatable {
    private struct Asked: Equatable {
        let id: UUID
        let place: Pin.Place
        let comments: [UUID: String]
    }

    private let marks: [Mark]
    private let pins: [Asked]

    init(_ drawing: Drawing) {
        marks = drawing.marks.filter { !$0.agent }
        pins = drawing.handedOver.pins.compactMap { pin in
            let comments = pin.comments.filter { !$0.agent }
            guard !comments.isEmpty else { return nil }
            return Asked(id: pin.id, place: pin.place, comments: Dictionary(comments.map { ($0.id, $0.text) }, uniquingKeysWith: { $1 }))
        }
    }
}

/// Which answers' turns run now, read as a delivered comment's turn is (`CommentTurnWatch`). Kept only in
/// memory: after a restart nothing says that a turn runs.
@MainActor
final class DecisionTurns {
    typealias Schedule = (TimeInterval, @escaping @MainActor () -> Void) -> Void

    private let connections: [AgentClient: any AgentConnection]
    private let now: () -> TimeInterval
    private let schedule: Schedule
    private var watches: [String: CommentTurnWatch] = [:]
    /// The request whose turn started or ended.
    var onChange: ((String) -> Void)?

    init(connections: [AgentClient: any AgentConnection], now: @escaping () -> TimeInterval = CACurrentMediaTime,
         schedule: @escaping Schedule = { delay, work in
             DispatchQueue.main.asyncAfter(deadline: .now() + delay) { MainActor.assumeIsolated(work) }
         }) {
        self.connections = connections
        self.now = now
        self.schedule = schedule
    }

    func isWorking(_ request: String) -> Bool { watches[request]?.working ?? false }

    /// `request`'s line reached `destination`.
    func watch(_ request: String, in destination: AgentDestination) {
        guard let connection = connections[destination.address.client], connection.reportsTurns, watches[request] == nil else { return }
        watches[request] = CommentTurnWatch(since: now())
        look(request, in: destination, through: connection, after: 0.5)
    }

    private func look(_ request: String, in destination: AgentDestination, through connection: any AgentConnection, after delay: TimeInterval) {
        schedule(delay) { [weak self] in
            DispatchQueue.global(qos: .utility).async {
                let turn = connection.turn(of: destination)
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        guard let self, self.looked(request, turn) else { return }
                        self.look(request, in: destination, through: connection, after: 1)
                    }
                }
            }
        }
    }

    /// Whether to look again.
    private func looked(_ request: String, _ turn: SessionTurn?) -> Bool {
        guard var watch = watches[request] else { return false }
        let effect = watch.look(turn, at: now())
        watches[request] = effect == .ended ? nil : watch
        if effect == .started || effect == .ended && watch.working {
            Log.write("[decision] \(effect == .started ? "working" : "turn ended") request=\(request)")
            onChange?(request)
        }
        return effect != .ended
    }
}

extension ScreenshotRequests {
    /// The options each send of `file` picked on its card's question, oldest first, counting only
    /// the sends that reached their client: not one taken back, failed, or cleared before its client
    /// answered.
    func picks(of file: ScreenshotKey) -> [DecisionRail.Sent] {
        sends(of: file).compactMap { record in
            guard record.reachedClient == true, let picked = record.picked else { return nil }
            return DecisionRail.Sent(options: picked.options, at: record.created, words: record.typed ?? record.message)
        }
    }

    /// The newest picture sent back to a send of `file` made at `since` or later, else the send whose turn runs.
    func progress(of file: ScreenshotKey, since: Date, isWorking: (String) -> Bool) -> DecisionProgress? {
        let sends = sends(of: file).filter { $0.reachedClient == true && $0.created >= since }
        let clients = Dictionary(sends.map { ($0.id, $0.address.client.label) }, uniquingKeysWith: { $1 })
        let back = replies.values.filter { $0.stage == .published && !$0.deleted && clients[$0.requestID] != nil }
        if let newest = back.max(by: { ($0.accepted ?? .distantPast) < ($1.accepted ?? .distantPast) }),
           let agent = clients[newest.requestID], let picture = newest.publishedURL {
            return .sentBack(agent: agent, picture: picture)
        }
        return sends.last { isWorking($0.id) }.map { .working(agent: $0.address.client.label) }
    }
}
