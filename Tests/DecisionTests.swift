import XCTest

final class DecisionTests: XCTestCase {
    private let flip: [String: Any] = [
        "id": "flip-style",
        "prompt": "Which flip style should the card use?",
        "options": [
            ["id": "pill", "title": "Pill with an arrow", "detail": "A small pill beside the card", "marks": [0], "recommended": true],
            ["id": "corner", "title": "Folded corner", "marks": [1, 1]],
            ["id": "none", "title": "Delete all 14 cards", "risk": "destructive"],
        ],
    ]

    func testADecisionIsReadAsOneQuestionWithItsOptions() throws {
        let (decision, cut) = try Decision.parse(flip, marks: 2)
        XCTAssertEqual(cut, [])
        XCTAssertEqual(decision.id, "flip-style")
        XCTAssertTrue(decision.isSingleQuestion)
        let question = try XCTUnwrap(decision.questions.first)
        XCTAssertEqual(question.id, "flip-style", "a decision of one question names it with its own id")
        XCTAssertEqual(question.kind, .single)
        XCTAssertEqual(question.options.map(\.id), ["pill", "corner", "none"])
        XCTAssertEqual(question.options[1].marks, [1], "a mark named twice links once")
        XCTAssertEqual(question.recommended?.id, "pill")
        XCTAssertTrue(question.options[2].isDestructive)
        XCTAssertEqual(try Decision.parse(decision.json, marks: 2).decision, decision, "the stored JSON reads back the same")
    }

    func testTextOverItsLimitIsCutAndNamed() throws {
        var long = flip
        long["prompt"] = String(repeating: "Which one reads best here? ", count: 20)
        long["options"] = [["id": "a", "title": String(repeating: "word ", count: 20)], ["id": "b", "title": "B", "detail": String(repeating: "more ", count: 40)]]
        let (decision, cut) = try Decision.parse(long, marks: 0)
        XCTAssertEqual(cut, ["flip-style.prompt", "a.title", "b.detail"])
        XCTAssertLessThanOrEqual(decision.questions[0].prompt.count, Decision.maxPrompt)
        XCTAssertLessThanOrEqual(decision.options[0].title.count, Decision.maxTitle)
        XCTAssertLessThanOrEqual(decision.options[1].detail?.count ?? 0, Decision.maxDetail)
    }

    func testStructureIsRefusedWithWhatToFix() {
        func with(_ change: (inout [String: Any]) -> Void) -> [String: Any] {
            var copy = flip
            change(&copy)
            return copy
        }
        let refused: [([String: Any], Int, String)] = [
            (with { $0["id"] = "Flip Style" }, 2, "a-z, 0-9 and -"),
            (with { $0["id"] = nil }, 2, "needs an id"),
            (with { $0["prompt"] = "  " }, 2, "needs a prompt"),
            (with { $0["kind"] = "many" }, 2, "single or multi"),
            (with { $0["options"] = [["id": "a", "title": "A"]] }, 2, "2 to 6 options"),
            (with { $0["options"] = (1...7).map { ["id": "o\($0)", "title": "O"] } }, 2, "2 to 6 options"),
            (with { $0["options"] = [["id": "a", "title": "A"], ["id": "a", "title": "B"]] }, 2, "same id"),
            (with { $0["options"] = [["id": "a", "title": "A", "recommended": true], ["id": "b", "title": "B", "recommended": true]] }, 2, "more than one"),
            (with { $0["options"] = [["id": "a", "title": "A", "recommend": true], ["id": "b", "title": "B"]] }, 2, "\"recommend\""),
            (with { $0["options"] = [["id": "a", "title": "A", "image": "x.png"], ["id": "b", "title": "B"]] }, 2, "not supported yet"),
            (with { $0["options"] = [["id": "a", "title": "A", "risk": "scary"], ["id": "b", "title": "B"]] }, 2, "normal or destructive"),
            (flip, 1, "names mark 1"),
            (flip, 0, "no marks came"),
            (with { $0["questions"] = [] }, 2, "the decision has questions"),
            (["id": "two", "questions": [["id": "a", "prompt": "A?", "options": (1...5).map { ["id": "o\($0)", "title": "O"] }],
                                          ["id": "b", "prompt": "B?", "options": [["id": "x", "title": "X"], ["id": "y", "title": "Y"]]]]],
             0, "2 to 4 options"),
        ]
        for (json, marks, named) in refused {
            XCTAssertThrowsError(try Decision.parse(json, marks: marks)) { error in
                XCTAssertTrue("\(error)".contains(named), "\(named): \(error)")
            }
        }
        XCTAssertNoThrow(try Decision.parse(with { $0["kind"] = "multi"; $0["options"] = [["id": "a", "title": "A", "recommended": true],
                                                                                           ["id": "b", "title": "B", "recommended": true]] }, marks: 0),
                         "a question with many answers may recommend several")
    }

    func testAnOptionsAreaIsReadKeptAndLitWithoutBecomingAMark() throws {
        let asked: [String: Any] = ["id": "light", "prompt": "Which light?", "options": [
            ["id": "outside", "title": "Lit from outside", "area": ["x": 0, "y": 0, "w": 1, "h": 0.33]],
            ["id": "within", "title": "Lit from within", "area": ["x": 0.5, "y": 0.75, "w": 0.75, "h": 0.5], "marks": [0]],
            ["id": "keep", "title": "Keep it"],
        ]]
        let decision = try Decision.parse(asked, marks: 1).decision
        let options = decision.options
        XCTAssertEqual(options[0].area, CGRect(x: 0, y: 0, width: 1, height: 0.33))
        XCTAssertEqual(options[1].area, CGRect(x: 0.5, y: 0.75, width: 0.5, height: 0.25), "an area past the picture's edge is cut at it")
        XCTAssertNil(options[2].area)
        XCTAssertEqual(try Decision.parse(decision.json, marks: 1).decision, decision)
        XCTAssertEqual(try JSONDecoder().decode(Decision.self, from: JSONEncoder().encode(decision)), decision)

        let card = DecisionCard(decision: decision, areas: [CGRect(x: 0.25, y: 0.25, width: 0.25, height: 0.25)], asked: Date())
        XCTAssertEqual(card.lit(options[0]), CGRect(x: 0, y: 0, width: 1, height: 0.33))
        XCTAssertEqual(card.lit(options[1]), CGRect(x: 0.25, y: 0.25, width: 0.75, height: 0.75), "an area and a mark light the box around both")
        XCTAssertNil(card.lit(options[2]), "an option with no place lights nothing")

        for area: Any in [["x": 0, "y": 0, "w": 1], ["x": 0, "y": 0, "w": 1, "h": "1"], ["x": 0, "y": 0, "w": 1.5, "h": 1],
                          ["x": 0, "y": 0, "w": 0, "h": 1], [0, 0, 1, 1], ["x": 0, "y": 0, "w": 1, "h": 1, "label": "A"]] {
            var json = asked
            json["options"] = [["id": "a", "title": "A", "area": area], ["id": "b", "title": "B"]]
            XCTAssertThrowsError(try Decision.parse(json, marks: 0), "\(area)") { error in
                XCTAssertTrue("\(error)".contains("option 1 of question \"light\"'s area"), "\(error)")
            }
        }
    }

    func testACardAskedBeforeAreasStillOpens() throws {
        let stored = #"{"decision":{"id":"q","questions":[{"id":"q","prompt":"Which?","kind":"single","options":[{"id":"a","title":"A","marks":[0]},{"id":"b","title":"B"}]}]},"areas":[[[0.1,0.2],[0.3,0.4]]],"asked":"2026-12-20T10:00:00Z"}"#
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let card = try decoder.decode(DecisionCard.self, from: Data(stored.utf8))
        XCTAssertEqual(card.decision.options.map(\.area), [nil, nil])
        XCTAssertEqual(card.lit(card.decision.options[0]), CGRect(x: 0.1, y: 0.2, width: 0.3, height: 0.4), "its marks' places still light")
        XCTAssertNil(card.lit(card.decision.options[1]))
    }

    func testAnAnswerCarriesADecisionOrItsActionsBecomeOne() throws {
        let marks = (0..<6).map { ["kind": "circle", "box": [0.1, 0.1 * Double($0), 0.1, 0.05]] as [String: Any] }
        let answer = try LiveAnswer(json: ["say": "Two ways to fix it.", "marks": marks, "decision": flip], strict: true)
        XCTAssertEqual(answer.marks.count, Decision.maxAnswerMarks, "a decision may link one mark to each option")
        XCTAssertEqual(answer.asking(id: "unused")?.id, "flip-style")
        XCTAssertTrue(answer.asks)
        XCTAssertEqual(try JSONDecoder().decode(LiveAnswer.self, from: JSONEncoder().encode(answer)), answer)
        XCTAssertThrowsError(try LiveAnswer(json: ["say": "Here.", "marks": Array(marks.prefix(LiveAnswer.maxMarks + 1))], strict: true),
                             "without a decision the limit is unchanged")
        XCTAssertThrowsError(try LiveAnswer(json: ["say": "Here.", "decision": flip, "actions": [["title": "Fix"]]], strict: true)) { error in
            XCTAssertTrue("\(error)".contains("both actions and a decision"), "\(error)")
        }

        let actions = try LiveAnswer(json: ["say": "Fix one or both?", "marks": [], "actions": [["title": "Fix both"], ["title": "Fix both!"], ["title": "Only the total"]]])
        let asked = try XCTUnwrap(actions.asking(id: "answer-1234abcd"))
        XCTAssertEqual(asked.questions[0].prompt, "Fix one or both?")
        XCTAssertEqual(asked.options.map(\.id), ["fix-both", "option-2", "only-the-total"])
        XCTAssertNil(LiveAnswer(say: "Done.", actions: [LiveAnswer.Action("Undo")]).asking(id: "x"), "one action asks nothing")
        let clashing = LiveAnswer(say: "Which?", actions: [LiveAnswer.Action("Option 2"), LiveAnswer.Action("保持")])
        let read = try Decision.parse(try XCTUnwrap(clashing.asking(id: "x")).json, marks: 0).decision
        XCTAssertEqual(read.options.map(\.title), ["Option 2", "保持"])
    }

    func testACardThatAsksLeavesTheWordsOffThePicture() {
        let box = CGRect(x: 0.2, y: 0.2, width: 0.2, height: 0.1)
        let plain = LiveAnswer(say: "Look here.", marks: [AnswerMark(kind: .circle, box: box)])
        var asking = plain
        asking.decision = try? Decision.parse(["id": "q", "prompt": "Which?", "options": [["id": "a", "title": "A", "marks": [0]], ["id": "b", "title": "B"]]],
                                              marks: 1).decision
        let words = { (marks: [AgentMark]) in marks.filter { $0.text == "Look here." }.count }
        XCTAssertEqual(words(plain.cardMarks(targets: [box], on: nil)), 1)
        XCTAssertEqual(words(asking.cardMarks(targets: [box], on: nil)), 0, "the rail shows them beside the picture")
        XCTAssertFalse(asking.cardMarks(targets: [box], on: nil).isEmpty, "the marks stay on the picture")
    }

    func testAnsweringAPushRemovesOnlyTheFoldersOfPushesLongAbandoned() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("vignette-pushes-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let now = Date()
        func push(age: TimeInterval) throws -> (id: String, folder: URL) {
            let id = ReplyProtocol.newID()
            let folder = try XCTUnwrap(PushCommand.folder(of: id, root: root))
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(-age)], ofItemAtPath: folder.path)
            return (id, folder)
        }
        let abandoned = try push(age: PushCommand.abandonedAfter + 60)
        let waiting = try push(age: 5)
        let answered = try push(age: 1)
        PushCommand.answer(answered.id, .init(accepted: true), root: root, now: now)
        XCTAssertFalse(FileManager.default.fileExists(atPath: abandoned.folder.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: waiting.folder.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: answered.folder.appendingPathComponent("receipt.json").path))
    }

    func testACardsDecisionIsKeptOnItsFileUntilAnotherPushReplacesIt() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("vignette-decision-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("Card.png")
        try Data("png".utf8).write(to: file)
        XCTAssertNil(Agent.decision(of: file))
        let card = DecisionCard(decision: try Decision.parse(flip, marks: 2).decision, say: "Two ways.", note: "Your note",
                                areas: [CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.2), nil], asked: Date(timeIntervalSince1970: 1_800_000_000))
        Agent.record(decision: card, on: file)
        XCTAssertEqual(Agent.decision(of: file), card)
        XCTAssertEqual(card.areas(of: card.decision.options[0]), [CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.2)])
        XCTAssertEqual(card.areas(of: card.decision.options[1]), [], "a mark the card could not draw has no place")
        Agent.record(dismissed: Date(timeIntervalSince1970: 1_800_000_100), on: file)
        XCTAssertEqual(Agent.dismissed(of: file), Date(timeIntervalSince1970: 1_800_000_100))
        Agent.record(agent: "claude", origin: nil, on: file)
        XCTAssertNil(Agent.decision(of: file), "a new push onto the file asks its own question, or none")
        XCTAssertNil(Agent.dismissed(of: file))
    }
}
