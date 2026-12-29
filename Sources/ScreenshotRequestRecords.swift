import Foundation

extension ScreenshotRequests {
    /// One screenshot request: where it went, and how far it got. `address` is the whole identity
    /// of the destination, so Reply goes back to the same conversation and never to a guessed one.
    struct Record: Codable {
        let id: String
        let created: Date
        let destinationID: String
        let destinationName: String
        let address: AgentAddress
        let addressGuard: AddressGuard
        /// The screenshot the drawing was made on, for the log. Not a path: the original stays the
        /// person's and may be moved or deleted without touching this request.
        let source: String
        /// The source's path as the watch folder spells it. A record from before this field has only
        /// `source`, which a current folder completes.
        var sourceKey: String? = nil
        var status: Status
        /// Why the client did not take the request, for a listing after a restart. Empty when it
        /// did: an accepted submission says only what the address already says.
        var detail: String
        /// When the request's line was handed to the client. Nil while it has not been, and for a
        /// request cancelled in its grace period, which a clear also ends as `cleared`.
        var handedOver: Date? = nil
        /// How the session is started before the line goes in, when it was not running at Send.
        var start: SessionStart? = nil
        /// True when the person answered the agent's own image with words alone, so the line named
        /// that image and sent no picture (`ScreenshotRequests.Picture.unchanged`).
        var unchanged: Bool? = nil
        /// What the card called the session at Send (`SessionMenu.cardTitle`). Nil in a record from
        /// before this field.
        var cardTitle: String? = nil
        /// The person's message, as the line carried it. Nil for a send without one, and in a record
        /// from before this field. The log never holds it.
        var message: String? = nil
        /// The pins the send carried, in number order, each with the ids of the comments the line carried.
        /// Nil for a send without pins, and in a record from before this field.
        var pins: [SentPin]? = nil
        /// True when the client took the line, or may have (`uncertain`). Nil for a send that failed, one
        /// taken back out of the session's queue, one cleared before its client answered, and a record
        /// from before this field.
        var reachedClient: Bool? = nil
        /// What the person picked on a card that asks, which the line carried. Nil for a send without
        /// a pick, and in a record from before this field. The card reads its sends' picks from here, so
        /// a send taken back leaves none (ADR 0041).
        var picked: Decision.Picked? = nil
        /// The session the person picked by hand in the bar for these words, or picked on the card
        /// since. Nil when Vignette chose the session, once a send made since arrives, and in a record
        /// from before this field. The card opens on it until the words arrive
        /// (`ScreenshotRequests.unsentPick(of:)`).
        var handPick: AgentAddress? = nil
        /// The person's message as they typed it, with its line breaks. Nil when `message` is the same.
        var typed: String? = nil
        /// True once the message field no longer waits to hear whether these words went: it was emptied
        /// of them, or held others (`ScreenshotRequests.settleField`).
        var fieldSettled: Bool? = nil

        /// A pin a send carried: its `id`, and its comments' ids, oldest first.
        struct SentPin: Codable, Equatable {
            let id: UUID
            let comments: [UUID]

            static func carried(by pins: [Pin]) -> [SentPin]? {
                pins.isEmpty ? nil : pins.map { SentPin(id: $0.id, comments: $0.comments.map(\.id)) }
            }
        }

        enum Status: String, Codable {
            /// Stored and not yet handed to the client: in its grace, or about to be.
            case prepared
            /// The client took it. Not proof that a model has read the image.
            case submitted
            /// The call did not answer. It may have arrived, so it is never resubmitted.
            case uncertain
            case failed
            /// The person cleared it: no new reply is accepted, unpublished imports are cancelled.
            case cleared
        }

        /// Whether the client is known to have the line. False for `uncertain`, which nothing confirmed.
        var arrived: Bool { status == .submitted || status == .cleared && reachedClient == true }

        /// A send that arrived holds no pick for the card once it is cleared. One taken back out of the
        /// session's queue, or `uncertain`, never confirmed its words went, so its pick stays.
        mutating func clear(takenBack: Bool) {
            if status == .submitted, !takenBack { handPick = nil }
            if takenBack { reachedClient = nil }
            status = .cleared
        }

        var takesReplies: Bool { status != .cleared }

        /// This request as the send its screenshot records once it reaches the client.
        var sent: Agent.Sent {
            Agent.Sent(client: address.client, id: address.id, title: cardTitle ?? destinationName, at: Date())
        }
    }

    /// Whether a new file in the watch folder is an ordinary capture. A managed reply never is: it
    /// is presented once by its own import, and a late watcher event for it must not copy it to
    /// the clipboard or open the editor.
    func isCapture(_ url: URL) -> Bool {
        ReplyProtocol.replyID(fromFileName: url.lastPathComponent) == nil
    }

    func sourceKey(of record: Record) -> ScreenshotKey {
        record.sourceKey.map { ScreenshotKey(asGiven: $0) } ?? ScreenshotKey(folder: callbacks.watchFolder(), name: record.source)
    }

    /// One reply to one request, and where its import has reached.
    struct Reply: Codable {
        let id: String
        let requestID: String
        let digest: String
        /// True when the reply supplied its own PNG; false means it draws on the request's image.
        let hasImage: Bool
        let marks: [AgentMark]
        /// An answer to live ink, which comes without marks or an image (`ReplyProtocol.Bundle`).
        var answer: LiveAnswer? = nil
        /// What the agent says the reply shows, recorded on the published file (`Agent.record(title:on:)`).
        var title: AgentTitle? = nil
        /// The agent's answers on the person's pins, which the card's pins hold. Nil for none.
        var comments: [ReplyProtocol.Comment]? = nil
        /// The question a reply drawn with marks asks (`ReplyProtocol.Bundle.decision`). An answer's is in it.
        var decision: Decision? = nil
        /// When Vignette accepted the reply: the time its answers were written, so a rebuilt card says
        /// the same. Nil in a record from before replies carried answers.
        var accepted: Date? = nil
        var stage: Stage
        var destination: URL?
        /// Where the person renamed the published file to, inside the watch folder. Nil while it
        /// keeps its reserved name. Only a published reply has one, and a published file is never
        /// deleted, so this is never a place cleanup removes a file from.
        var renamedTo: URL?
        var needsOutputCleanup: Bool?
        /// The person deleted the published file. Publication still happened and is not undone.
        var deleted = false
        var errorCode: String?
        /// For an answer, once it is drawn: the indexes of its marks that were not.
        var notDrawn: [Int]?

        enum Stage: String, Codable {
            /// Vignette owns every byte.
            case accepted
            /// The watch-folder name is reserved and excluded from everything.
            case reserved
            /// The card exists and is ordinary. The one publication point.
            case published
            /// An answer live ink made a result card of itself, from a fresh capture of its window.
            /// That card is an ordinary file, so the reply has no file of its own.
            case shown
            /// The import stopped; the payload is kept and the name stays excluded.
            case failed
            /// The request was cleared before this reply was published.
            case cancelled
        }

        /// What a card of this reply draws on `canvas`: its marks, or, for an answer whose window could
        /// not be captured, what `LiveAnswer.cardMarks` draws of it.
        /// A mark that names only words is left out, since nothing finds words in the request's picture.
        func cardMarks(on canvas: LiveAnswer.Canvas?) -> [AgentMark] {
            guard let answer else { return marks }
            return answer.cardMarks(targets: answer.marks.map(\.box), on: canvas)
        }

        /// The question the reply's card asks, or nil. `note` is the person's words the request carried.
        /// An answer's marks without a box were not drawn on this card, so they have no place.
        func decisionCard(note: String?) -> DecisionCard? {
            if let answer {
                return DecisionCard.asking(answer, id: DecisionCard.actionsID(request: requestID),
                                           targets: answer.marks.map(\.box), note: note, at: accepted ?? Date())
            }
            return decision.map { DecisionCard(decision: $0, note: note, areas: DecisionCard.areas(of: marks), asked: accepted ?? Date()) }
        }

        var undrawnOnCard: [Int] {
            guard let answer else { return [] }
            return answer.marks.indices.filter { answer.marks[$0].box == nil }
        }

        /// The reserved watch-folder name. Derived, so a record and its file cannot drift apart.
        var fileName: String { ReplyProtocol.replyFileName(id) }

        var outputURL: URL? {
            guard let destination, destination.isFileURL, destination.path.hasPrefix("/"),
                  destination.lastPathComponent == fileName else { return nil }
            return destination.standardizedFileURL
        }

        /// The person has the reply: a card, or live ink's own result card. Clearing leaves it be.
        var isPresented: Bool { stage == .published || stage == .shown }

        var publishedURL: URL? { renamedTo?.standardizedFileURL ?? outputURL }
        var publishedName: String { renamedTo?.lastPathComponent ?? fileName }

        var publication: ReplyProtocol.Receipt.Publication {
            if deleted { return .removed }
            switch stage {
            case .accepted, .reserved: return .pending
            case .published, .shown: return .ready
            case .failed: return .failed
            case .cancelled: return .cancelled
            }
        }
    }
}
