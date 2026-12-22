import CoreGraphics
import Foundation

/// A question an agent asks about its card, with the answers it offers: reply protocol 9's
/// `decision` (ADR 0040). The editor shows it in the rail beside the picture, and the person stages
/// an option and sends it with their words and drawing (ADR 0039). A live ink answer, a reply drawn
/// on the person's picture and a pushed image all carry this one shape, read by `parse`, so the
/// helper and the app refuse and cut the same things.
struct Decision: Equatable {
    static let maxID = 64
    static let maxPrompt = 300
    static let maxQuestions = 3
    static let minOptions = 2
    /// Six fit the rail on a 14-inch screen at the protocol's other limits.
    static let maxOptions = 6
    /// With linked questions, the rail shows them all at once.
    static let maxOptionsEach = 4
    static let maxTitle = 48
    static let maxDetail = 140
    /// The marks an answer may carry when it has a decision, one per option. `LiveAnswer.maxMarks`
    /// is the limit without one.
    static let maxAnswerMarks = 6

    /// Comes back in the line the session reads, so it is the agent's own name for the question.
    let id: String
    var questions: [Question]

    struct Question: Equatable {
        let id: String
        var prompt: String
        var kind: Kind
        var options: [Option]

        /// The option the session recommends, in a question with one answer.
        var recommended: Option? { kind == .single ? options.first(where: \.recommended) : nil }
    }

    enum Kind: String, CaseIterable {
        /// One option, or the person's own words.
        case single
        /// Any number of options.
        case multi
    }

    struct Option: Equatable {
        let id: String
        var title: String
        var detail: String?
        /// The marks it is about, as indexes into the marks that came with the decision.
        var marks: [Int] = []
        var recommended = false
        var risk: Risk = .normal

        var isDestructive: Bool { risk == .destructive }
    }

    enum Risk: String, CaseIterable {
        case normal
        /// Can't be undone: shown red, sent only by a click, and sent once from its card (ADR 0041).
        case destructive
    }

    struct Problem: Error, CustomStringConvertible {
        let description: String
        init(_ description: String) { self.description = description }
    }

    var isSingleQuestion: Bool { questions.count == 1 }

    /// Unlinks each option from a mark at or past `count`: one the card could not draw.
    mutating func dropMarks(outside count: Int) {
        for q in questions.indices {
            for o in questions[q].options.indices { questions[q].options[o].marks.removeAll { $0 >= count } }
        }
    }
    var options: [Option] { questions.flatMap(\.options) }

    // MARK: Reading

    /// The keys each object may have. An unknown key is refused, so a misspelt `recommend` is not
    /// silently ignored.
    private static let decisionKeys: Set<String> = ["id", "prompt", "kind", "options", "questions"]
    private static let questionKeys: Set<String> = ["id", "prompt", "kind", "options"]
    private static let optionKeys: Set<String> = ["id", "title", "detail", "marks", "recommended", "risk", "image"]

    /// Reads a decision from its JSON. Structure is refused with a message that says what to fix;
    /// a text over its limit is cut at a word, and `cut` names it, as `question.prompt` or
    /// `pill.title`. `marks` is how many marks came with the decision, which an option's indexes
    /// must fall within.
    static func parse(_ json: Any, marks: Int) throws -> (decision: Decision, cut: [String]) {
        guard let object = json as? [String: Any] else { throw Problem("the decision is not a JSON object") }
        try refuseUnknown(object, allowed: decisionKeys, in: "the decision")
        let id = try identifier(object["id"], of: "the decision")
        var cut: [String] = []
        var questions: [Question]
        if let list = object["questions"] {
            guard object["prompt"] == nil, object["options"] == nil, object["kind"] == nil else {
                throw Problem("the decision has questions, so its prompt, kind and options go in each question")
            }
            guard let items = list as? [Any], (1...maxQuestions).contains(items.count) else {
                throw Problem("questions is a list of 1 to \(maxQuestions) questions")
            }
            questions = try items.enumerated().map { index, item in
                guard let question = item as? [String: Any] else { throw Problem("question \(index + 1) is not an object") }
                try refuseUnknown(question, allowed: questionKeys, in: "question \(index + 1)")
                let questionID = try identifier(question["id"], of: "question \(index + 1)")
                return try readQuestion(question, id: questionID, optionLimit: items.count > 1 ? maxOptionsEach : maxOptions,
                                        marks: marks, cut: &cut)
            }
        } else {
            questions = [try readQuestion(object, id: id, optionLimit: maxOptions, marks: marks, cut: &cut)]
        }
        let questionIDs = questions.map(\.id)
        guard Set(questionIDs).count == questionIDs.count else { throw Problem("two questions have the same id") }
        return (Decision(id: id, questions: questions), cut)
    }

    private static func readQuestion(_ object: [String: Any], id: String, optionLimit: Int, marks: Int,
                                     cut: inout [String]) throws -> Question {
        let name = questionName(id)
        guard let rawPrompt = object["prompt"] as? String, let prompt = AgentTitle.oneLine(rawPrompt) else {
            throw Problem("\(name) needs a prompt: the question, in words")
        }
        let clippedPrompt = AgentTitle.clipped(prompt, to: maxPrompt)
        if clippedPrompt.cut { cut.append("\(id).prompt") }
        let kind: Kind
        switch object["kind"] {
        case nil: kind = .single
        case let value as String:
            guard let read = Kind(rawValue: value) else { throw Problem("\(name)'s kind is single or multi, not \"\(value)\"") }
            kind = read
        default: throw Problem("\(name)'s kind is single or multi")
        }
        guard let items = object["options"] as? [Any], (minOptions...optionLimit).contains(items.count) else {
            throw Problem("\(name) needs \(minOptions) to \(optionLimit) options")
        }
        let options = try items.enumerated().map { index, item in
            try readOption(item, number: index + 1, of: name, marks: marks, cut: &cut)
        }
        let ids = options.map(\.id)
        guard Set(ids).count == ids.count else { throw Problem("two options of \(name) have the same id") }
        if kind == .single, options.filter(\.recommended).count > 1 {
            throw Problem("\(name) recommends more than one option; a question with one answer recommends one at most")
        }
        return Question(id: id, prompt: clippedPrompt.text ?? prompt, kind: kind, options: options)
    }

    private static func readOption(_ item: Any, number: Int, of question: String, marks: Int,
                                   cut: inout [String]) throws -> Option {
        let name = "option \(number) of \(question)"
        guard let object = item as? [String: Any] else { throw Problem("\(name) is not an object") }
        try refuseUnknown(object, allowed: optionKeys, in: name)
        guard object["image"] == nil else {
            throw Problem("\(name) has an image; an option's own picture is not supported yet, so draw marks and link them with marks")
        }
        let id = try identifier(object["id"], of: name)
        guard let rawTitle = object["title"] as? String, let title = AgentTitle.oneLine(rawTitle) else {
            throw Problem("\(name) needs a title")
        }
        let clippedTitle = AgentTitle.clipped(title, to: maxTitle)
        if clippedTitle.cut { cut.append("\(id).title") }
        var detail: String?
        if let value = object["detail"] {
            guard let text = value as? String else { throw Problem("\(name)'s detail is text") }
            let clipped = AgentTitle.clipped(AgentTitle.oneLine(text), to: maxDetail)
            if clipped.cut { cut.append("\(id).detail") }
            detail = clipped.text
        }
        var indexes: [Int] = []
        if let value = object["marks"] {
            guard let list = value as? [Any] else { throw Problem("\(name)'s marks is a list of mark numbers, counted from 0") }
            for entry in list {
                guard let number = DrawingJSON.number(entry), number == number.rounded(), number >= 0 else {
                    throw Problem("\(name)'s marks holds \(entry), which is not a mark number counted from 0")
                }
                let index = Int(number)
                guard index < marks else {
                    throw Problem("\(name) names mark \(index), and \(marks == 0 ? "no marks came" : "only marks 0 to \(marks - 1) came") with it")
                }
                if !indexes.contains(index) { indexes.append(index) }
            }
        }
        var recommended = false
        if let value = object["recommended"] {
            guard let flag = value as? Bool else { throw Problem("\(name)'s recommended is true or false") }
            recommended = flag
        }
        var risk = Risk.normal
        if let value = object["risk"] {
            guard let text = value as? String, let read = Risk(rawValue: text) else {
                throw Problem("\(name)'s risk is normal or destructive")
            }
            risk = read
        }
        return Option(id: id, title: clippedTitle.text ?? title, detail: detail, marks: indexes, recommended: recommended, risk: risk)
    }

    private static func identifier(_ value: Any?, of name: String) throws -> String {
        guard let text = value as? String, !text.isEmpty else {
            throw Problem("\(name) needs an id: 1 to \(maxID) of a-z, 0-9 and -, which comes back in the line you get")
        }
        guard text.count <= maxID, text.unicodeScalars.allSatisfy({ allowed.contains($0) }) else {
            throw Problem("\(name)'s id \"\(text)\" must be 1 to \(maxID) of a-z, 0-9 and -")
        }
        return text
    }

    private static let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789-")

    private static func refuseUnknown(_ object: [String: Any], allowed: Set<String>, in name: String) throws {
        let unknown = object.keys.filter { !allowed.contains($0) }.sorted()
        guard unknown.isEmpty else {
            throw Problem("\(name) has \(unknown.map { "\"\($0)\"" }.joined(separator: ", ")), which a decision does not take; it takes \(allowed.sorted().joined(separator: ", "))")
        }
    }

    private static func questionName(_ id: String) -> String { "question \"\(id)\"" }

}

extension Decision {
    /// What the person picked, as a send carries it: in the line the session gets, and in the
    /// send's record, where the card reads what was sent.
    struct Picked: Codable, Equatable {
        /// The decision's id and the question's, as the session gave them.
        let decision: String
        let question: String
        let prompt: String
        /// The options picked, in the order the card lists them.
        let options: [String]
        let titles: [String]
        /// True when an option picked can't be undone (ADR 0041).
        var destructive = false
        /// The options an earlier send from this card picked, and when it went, when this one replaces it.
        var replaces: [String]? = nil
        var replacesSent: Date? = nil

        init(_ options: [Option], of question: Question, in decision: Decision) {
            let picked = question.options.filter { option in options.contains { $0.id == option.id } }
            self.decision = decision.id
            self.question = question.id
            prompt = question.prompt
            self.options = picked.map(\.id)
            titles = picked.map(\.title)
            destructive = picked.contains(where: \.isDestructive)
        }

        /// The person's answer in their words, first in the line: `Picked "Pill with an arrow" for
        /// "Which flip style should the card use?".`
        var lineWords: String {
            let names = titles.map { "\"\($0)\"" }
            let listed = names.count > 1 ? names.dropLast().joined(separator: ", ") + " and " + (names.last ?? "") : names.first ?? ""
            return "Picked \(listed) for \"\(prompt)\"."
        }

        /// The ids the session asked with, in Vignette's note: `Decision "flip-style": picked "pill".`
        /// A new answer says what it replaces and when that one went, measured at `now`.
        func noteWords(now: Date) -> String {
            let question = self.question == decision ? "" : ", question \"\(self.question)\""
            var words = "Decision \"\(decision)\"\(question): picked \(options.map { "\"\($0)\"" }.joined(separator: ", "))."
            if let replaces, !replaces.isEmpty {
                let ago = replacesSent.map { " sent " + Self.ago($0, now: now) } ?? ""
                words += " This replaces the answer \(replaces.map { "\"\($0)\"" }.joined(separator: ", "))\(ago)."
            }
            return words
        }

        /// "2 minutes ago", "3 hours ago", "4 days ago": how long ago an earlier answer went.
        static func ago(_ date: Date, now: Date) -> String {
            let minutes = max(0, Int(now.timeIntervalSince(date) / 60))
            func count(_ n: Int, _ unit: String) -> String { "\(n) \(unit)\(n == 1 ? "" : "s") ago" }
            if minutes < 60 { return minutes == 0 ? "moments ago" : count(minutes, "minute") }
            if minutes < 60 * 24 { return count(minutes / 60, "hour") }
            return count(minutes / (60 * 24), "day")
        }
    }
}

extension Decision {
    // MARK: From an answer's actions

    /// An answer's `actions` as a decision, for an answer that has no `decision` of its own: its
    /// words are the question, and each action an option with its title and marks. `id` is made
    /// from the reply, since actions have none. Nil with fewer than two actions, which ask nothing.
    init?(actions: [LiveAnswer.Action], say: String, id: String) {
        guard actions.count >= Self.minOptions else { return nil }
        var used = Set<String>()
        let options = actions.prefix(Self.maxOptions).enumerated().map { index, action -> Option in
            let slug = Self.slug(action.title), numbered = "option-\(index + 1)"
            var id = slug.isEmpty || used.contains(slug) ? numbered : slug
            var next = 2
            while !used.insert(id).inserted { id = "\(numbered)-\(next)"; next += 1 }
            return Option(id: id, title: AgentTitle.clipped(action.title, to: Self.maxTitle).text ?? action.title,
                          marks: action.marks ?? [])
        }
        self.init(id: id, questions: [Question(id: id, prompt: AgentTitle.clipped(AgentTitle.oneLine(say), to: Self.maxPrompt).text ?? say,
                                                kind: .single, options: options)])
    }

    /// "Fix both" as `fix-both`: lower case, letters and digits, a hyphen between words.
    static func slug(_ text: String) -> String {
        let words = text.lowercased().unicodeScalars.split { !allowed.contains($0) || $0 == "-" }
        return String(words.map { String(String.UnicodeScalarView($0)) }.joined(separator: "-").prefix(maxID))
    }

    // MARK: Writing

    /// The JSON `parse` reads back. Always with `questions`, so one shape is stored.
    var json: [String: Any] {
        ["id": id, "questions": questions.map { question -> [String: Any] in
            ["id": question.id, "prompt": question.prompt, "kind": question.kind.rawValue,
             "options": question.options.map { option -> [String: Any] in
                var object: [String: Any] = ["id": option.id, "title": option.title]
                if let detail = option.detail { object["detail"] = detail }
                if !option.marks.isEmpty { object["marks"] = option.marks }
                if option.recommended { object["recommended"] = true }
                if option.isDestructive { object["risk"] = option.risk.rawValue }
                return object
            }]
        }]
    }
}

/// A decision travels in a bundle and a reply's record as the JSON `parse` reads, and is read back
/// through it, so a record edited by hand cannot hold what the helper would refuse.
extension Decision: Codable {
    init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer().decode(JSONValue.self)
        do { self = try Self.parse(value.object, marks: Int.max).decision } catch {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "\(error)"))
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(JSONValue(json))
    }
}

/// Any JSON value, so a `Decision` can sit inside a `Codable` type and still be read by `parse`.
enum JSONValue: Codable, Equatable {
    case null, bool(Bool), number(Double), string(String), array([JSONValue]), object([String: JSONValue])

    init(_ any: Any) {
        switch any {
        case let value as NSNumber:
            self = CFGetTypeID(value) == CFBooleanGetTypeID() ? .bool(value.boolValue) : .number(value.doubleValue)
        case let value as String: self = .string(value)
        case let value as [Any]: self = .array(value.map(JSONValue.init))
        case let value as [String: Any]: self = .object(value.mapValues(JSONValue.init))
        default: self = .null
        }
    }

    /// As `JSONSerialization` gives it, which `Decision.parse` reads.
    var object: Any {
        switch self {
        case .null: return NSNull()
        case .bool(let value): return value
        case .number(let value): return value
        case .string(let value): return value
        case .array(let values): return values.map(\.object)
        case .object(let values): return values.mapValues(\.object)
        }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() { self = .null }
        else if let value = try? container.decode(Bool.self) { self = .bool(value) }
        else if let value = try? container.decode(Double.self) { self = .number(value) }
        else if let value = try? container.decode(String.self) { self = .string(value) }
        else if let value = try? container.decode([JSONValue].self) { self = .array(value) }
        else { self = .object(try container.decode([String: JSONValue].self)) }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case .bool(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .string(let value): try container.encode(value)
        case .array(let values): try container.encode(values)
        case .object(let values): try container.encode(values)
        }
    }
}
