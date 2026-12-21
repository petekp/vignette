import CoreGraphics
import Foundation

/// An answer travels in a reply's bundle and record as the JSON `init(json:)` reads, boxes in
/// fractions, and is read back through it, so there is one validator for the responder's answers and
/// a session's.
extension LiveAnswer: Codable {
    private enum Keys: String, CodingKey { case say, marks, steps, actions, decision }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: Keys.self)
        let marks = try container.decodeIfPresent([AnswerMark].self, forKey: .marks) ?? []
        try self.init(json: ["say": try container.decode(String.self, forKey: .say)])
        decision = try container.decodeIfPresent(Decision.self, forKey: .decision)
        self.marks = Array(marks.prefix(decision == nil ? Self.maxMarks : Decision.maxAnswerMarks))
        steps = try container.decodeIfPresent(Bool.self, forKey: .steps) ?? false
        actions = decision == nil ? Self.actions(try container.decodeIfPresent([Action].self, forKey: .actions) ?? []) : []
        decision?.dropMarks(outside: self.marks.count)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: Keys.self)
        try container.encode(say, forKey: .say)
        try container.encode(marks, forKey: .marks)
        if steps { try container.encode(steps, forKey: .steps) }
        if !actions.isEmpty { try container.encode(actions, forKey: .actions) }
        try container.encodeIfPresent(decision, forKey: .decision)
    }
}

/// An action is its words alone when it acts on every mark, as before actions named their marks.
extension LiveAnswer.Action: Codable {
    private enum Keys: String, CodingKey { case title, marks }

    init(from decoder: Decoder) throws {
        if let title = try? decoder.singleValueContainer().decode(String.self) {
            self.init(title)
            return
        }
        let container = try decoder.container(keyedBy: Keys.self)
        self.init(try container.decode(String.self, forKey: .title), marks: try container.decodeIfPresent([Int].self, forKey: .marks))
    }

    func encode(to encoder: Encoder) throws {
        guard let marks else {
            var container = encoder.singleValueContainer()
            try container.encode(title)
            return
        }
        var container = encoder.container(keyedBy: Keys.self)
        try container.encode(title, forKey: .title)
        try container.encode(marks, forKey: .marks)
    }
}

extension AnswerMark: Codable {
    private enum Keys: String, CodingKey { case kind, line, words, box, label, zoom }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: Keys.self)
        var object: [String: Any] = ["kind": try container.decode(String.self, forKey: .kind)]
        object["line"] = try container.decodeIfPresent(String.self, forKey: .line)
        object["words"] = try container.decodeIfPresent(String.self, forKey: .words)
        object["box"] = try container.decodeIfPresent([Double].self, forKey: .box)
        object["label"] = try container.decodeIfPresent(String.self, forKey: .label)
        object["zoom"] = try container.decodeIfPresent(Bool.self, forKey: .zoom)
        guard let mark = AnswerMark(json: object) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "a mark points at nothing"))
        }
        self = mark
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: Keys.self)
        try container.encode(kind.rawValue, forKey: .kind)
        try container.encodeIfPresent(line, forKey: .line)
        try container.encodeIfPresent(words, forKey: .words)
        try container.encodeIfPresent(box.map { [$0.minX, $0.minY, $0.width, $0.height] }, forKey: .box)
        try container.encodeIfPresent(label, forKey: .label)
        if zoom { try container.encode(zoom, forKey: .zoom) }
    }
}
