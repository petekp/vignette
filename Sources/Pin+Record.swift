import AppKit

// MARK: - The file's encoding

/// A pin as a drawing file writes it: `x` and `y` are a point, or an area's top-left corner; `w`, `h`
/// and `corner`, the corner its teardrop's tip sits on, only for an area; and a comment's `agent`,
/// `agentName`, `session` and `sessionName` only for an agent's; and `resolved` only for a resolved pin.
/// A file from before `corner` has the tip at the top-left.
struct PinRecord: Encodable {
    /// Who resolved the pin, with `agent` and `agentName` only for an agent, and when.
    struct ResolutionRecord: Encodable {
        var agent: Bool?
        var agentName: String?
        var at: String?
    }

    struct CommentRecord: Encodable {
        var id: String?
        let text: String
        var agent: Bool?
        var agentName: String?
        /// The session's id. Its client is the one `agentName` names.
        var session: String?
        var sessionName: String?
        var at: String?
    }

    let id: String
    let number: Int
    let x: CGFloat
    let y: CGFloat
    var w: CGFloat?
    var h: CGFloat?
    var corner: String?
    let comments: [CommentRecord]
    var resolved: ResolutionRecord?

    init(_ pin: Pin) { self.init(pin, commentIDs: true) }

    /// `commentIDs` false leaves out the comments' ids.
    init(_ pin: Pin, commentIDs: Bool) {
        id = pin.id.uuidString
        number = pin.number
        x = pin.extent.minX
        y = pin.extent.minY
        if case .area(let frame, let tip) = pin.place {
            w = frame.width
            h = frame.height
            corner = tip.rawValue
        }
        comments = pin.comments.map {
            CommentRecord(id: commentIDs ? $0.id.uuidString : nil, text: $0.text, agent: $0.agent ? true : nil, agentName: $0.agentName, session: $0.session?.id,
                          sessionName: $0.sessionName, at: $0.at.map(Pin.Comment.written))
        }
        resolved = pin.resolved.map {
            ResolutionRecord(agent: $0.agent ? true : nil, agentName: $0.agentName, at: $0.at.map(Pin.Comment.written))
        }
    }
}

extension Pin {
    /// Where the pin is, as a rect in px: its area, or a point's empty rect.
    var extent: CGRect {
        switch place {
        case .point(let point): return CGRect(origin: point, size: .zero)
        case .area(let frame, _): return frame
        }
    }

    /// What VoiceOver calls the pin: "Pin 3, area, 2 comments".
    var spokenName: String {
        guard number > 0 else { return "New pin" }
        let kind: String
        switch place {
        case .point: kind = "point"
        case .area: kind = "area"
        }
        return "Pin \(number), \(kind), \(comments.count == 1 ? "1 comment" : "\(comments.count) comments")" + (isResolved ? ", resolved" : "")
    }
}
