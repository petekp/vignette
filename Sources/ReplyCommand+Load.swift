import Foundation

extension ReplyCommand {
    /// The ticket at `path`. Read field by field rather than decoded, so a missing field is named.
    static func loadTicket(_ path: String) throws -> ReplyProtocol.Ticket {
        let url = URL(fileURLWithPath: path)
        guard let data = try? Data(contentsOf: url),
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw Failure("cannot read the ticket at \(url.path)")
        }
        let version = object["protocolVersion"] as? Int
        guard version == ReplyProtocol.version else {
            throw Failure("this helper speaks protocol \(ReplyProtocol.version), the ticket says \(version.map(String.init) ?? "none")")
        }
        func text(_ key: String) throws -> String {
            guard let value = object[key] as? String, !value.isEmpty else { throw Failure("the ticket has no \(key)") }
            return value
        }
        let ticket = ReplyProtocol.Ticket(requestID: try text("requestId"), secret: try text("secret"),
                                          requestDirectory: try text("requestDirectory"), app: try text("app"))
        // Every path this writes is derived from the request's folder and the ids, as the app derives
        // the paths it reads. `scripts/reply` checked the folder the ticket is in, so that folder has
        // to be the one the ticket names.
        let directory = URL(fileURLWithPath: ticket.requestDirectory)
        guard ReplyProtocol.isID(ticket.requestID), directory.lastPathComponent == ticket.requestID,
              Commands.realPath(directory) == Commands.realPath(url.deletingLastPathComponent()) else {
            throw Failure("the ticket's requestDirectory is not its request's folder, where the ticket is")
        }
        return ticket
    }

    /// Refuses a ticket another app issued. `scripts/reply` reads the ticket's `app` to find this
    /// binary and parses the arguments on its own; were the two ever to read different tickets, the
    /// reply must not go out through a binary its request did not come from.
    static func checkIssuer(_ ticket: ReplyProtocol.Ticket, bundle: URL = Bundle.main.bundleURL) throws {
        guard Commands.realPath(URL(fileURLWithPath: ticket.app)) == Commands.realPath(bundle) else {
            throw Failure("this ticket is for the Vignette at \(ticket.app), not this one at \(bundle.path)")
        }
    }

    /// The marks at `path`, checked by the validator the app runs when the reply arrives, so a bad
    /// mark fails here, naming the mark and the field.
    static func loadMarks(_ path: String, allowingEmpty: Bool = false) throws -> [AgentMark] {
        do { return try AgentMark.parse(path, allowingEmpty: allowingEmpty) } catch { throw Failure("the marks at \(path): \(error)") }
    }

    /// The answers at `path`, each named by its pin's id, checked against the pins the request sent, and
    /// `resolving`, `--resolve`'s value, the pins they resolve.
    static func loadComments(_ path: String, resolving: String? = nil, ticket: ReplyProtocol.Ticket) throws -> [ReplyProtocol.Comment] {
        let pins = ReplyProtocol.sentPins(in: URL(fileURLWithPath: ticket.requestDirectory))
        do {
            return try ReplyProtocol.comments(answering: AgentMark.json(path, of: "comments"), on: pins,
                                              resolving: resolving.map(ReplyProtocol.resolveList) ?? [])
        } catch { throw Failure("the comments: \(error)") }
    }

    /// The decision at `path`, checked by the validator the app runs when the reply arrives, and the
    /// texts it cut. `marks` is how many marks go with it.
    static func loadDecision(_ path: String, marks: Int) throws -> (decision: Decision, cut: [String]) {
        do { return try Decision.parse(AgentMark.json(path, of: "decision") ?? NSNull(), marks: marks) }
        catch { throw Failure("the decision at \(path): \(error)") }
    }

    /// The answer at `path`, checked by the validator the app runs when the reply arrives, and the
    /// texts its decision cut.
    static func loadAnswer(_ path: String) throws -> (answer: LiveAnswer, cut: [String]) {
        let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              size <= AgentMark.maxBytes, let data = try? Data(contentsOf: url) else {
            throw Failure("cannot read an answer at \(url.path)")
        }
        guard let object = try? DrawingJSON.object(from: data) else { throw Failure("the answer at \(path) is not JSON") }
        do {
            let answer = try LiveAnswer(json: object, strict: true)
            let marks = (object as? [String: Any])?["marks"] as? [Any] ?? []
            let cut = try (object as? [String: Any])?["decision"].map { try Decision.parse($0, marks: marks.count).cut } ?? []
            return (answer, cut)
        } catch { throw Failure("the answer at \(path): \(error)") }
    }
}
