import CoreGraphics
import Foundation

/// A card's open question as the card keeps it: the decision, with what the rail shows beside it
/// and where its marks were drawn. Stored on the image file as an agent attribute
/// (`Agent.record(decision:on:)`), so a later push onto the file replaces it, and the drawing file
/// does not change (ADR 0040).
struct DecisionCard: Codable, Equatable {
    var decision: Decision
    /// The session's words, which the rail shows above the question. Nil when they are the question,
    /// as for an answer whose `actions` became the decision.
    var say: String?
    /// The person's own words the card answers, "Your note: …". Nil for a push.
    var note: String?
    /// Where each mark that came with the decision was drawn, in fractions of the picture, by its
    /// index; nil for a mark the card could not draw.
    var areas: [CGRect?] = []
    var asked: Date

    /// Whether the file at `url` holds a question nobody has answered or set aside yet: no Dismiss
    /// and no send since it was asked. Its card wears "Asks" on its tab.
    static func asks(at url: URL) -> Bool {
        guard let card = Agent.decision(of: url), Agent.dismissed(of: url) == nil else { return false }
        return (Agent.sent(of: url)?.at).map { $0 < card.asked } ?? true
    }

    /// The places of the picture an option is about, in fractions of it: its own area and the marks it names.
    func areas(of option: Decision.Option) -> [CGRect] {
        (option.area.map { [$0] } ?? []) + option.marks.compactMap { areas.indices.contains($0) ? areas[$0] : nil }
    }

    /// The part of the picture the editor lights while `option` is pointed at: the box around its
    /// places, or nil when it has none, which lights nothing.
    func lit(_ option: Decision.Option) -> CGRect? {
        let places = areas(of: option)
        return places.dropFirst().reduce(places.first) { $0?.union($1) }
    }

    /// The card an answer asks with, or nil when it asks nothing. `targets` are where its marks were
    /// drawn. Its words leave the picture for the rail (`LiveAnswer.cardMarks`), so they are kept here.
    static func asking(_ answer: LiveAnswer, id: String, targets: [CGRect?], note: String?, at: Date = Date()) -> DecisionCard? {
        guard let decision = answer.asking(id: id) else { return nil }
        return DecisionCard(decision: decision, say: answer.decision == nil ? nil : answer.say, note: note,
                            areas: targets, asked: at)
    }

    /// The id a decision made from an answer's actions takes: the request's, which the session can
    /// recognise in the line it gets back.
    static func actionsID(request: String) -> String { "answer-" + request.prefix(8) }

    /// The place of each agent mark, in fractions: a shape's box, an arrow's head, a text's box.
    static func areas(of marks: [AgentMark]) -> [CGRect?] {
        marks.map { mark in
            switch mark.type {
            case .arrow:
                guard let x = mark.x2, let y = mark.y2 else { return nil }
                return CGRect(x: x - 0.01, y: y - 0.01, width: 0.02, height: 0.02)
            default:
                return CGRect(x: mark.x, y: mark.y, width: mark.w ?? 0.02, height: mark.h ?? 0.02)
            }
        }
    }
}
