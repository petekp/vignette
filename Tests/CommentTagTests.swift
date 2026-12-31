import XCTest

final class CommentTagTests: XCTestCase {
    func testATagIsTheAgentsNameAfterAnAtAtTheStartOfAWord() {
        XCTAssertEqual(CommentTarget.tagged("@Claude is this right?", session: .claude), .claude)
        XCTAssertEqual(CommentTarget.tagged("Thanks (@CLAUDE).", session: .claude), .claude)
        XCTAssertEqual(CommentTarget.tagged("ask @claude", session: .claude), .claude)
        XCTAssertNil(CommentTarget.tagged("mail pete@claude.ai", session: .claude))
        XCTAssertNil(CommentTarget.tagged("see @claude.ai", session: .claude))
        XCTAssertNil(CommentTarget.tagged("@Claudette", session: .claude))
        XCTAssertNil(CommentTarget.tagged("@Codex look", session: .claude))
        XCTAssertEqual(CommentTarget.tagged("@Codex look", session: nil), .codex)
        XCTAssertNil(CommentTarget.tagged("no one", session: nil))
    }

    func testABareAtTagsTheAgentAtTheStartOrTheEndOfAComment() {
        XCTAssertEqual(CommentTarget.tagged("@ make this wider", session: .claude), .claude)
        XCTAssertEqual(CommentTarget.tagged("make this wider @\n", session: .codex), .codex)
        XCTAssertEqual(CommentTarget.tagged("@", session: .claude), .claude)
        XCTAssertNil(CommentTarget.tagged("wraps @ 390px", session: .claude))
        XCTAssertNil(CommentTarget.tagged("blurry at @2x", session: .claude))
        XCTAssertNil(CommentTarget.tagged("@2x is blurry", session: .claude))
        XCTAssertNil(CommentTarget.tagged("@ make this wider", session: nil))
    }

    func testWordsThatOnlyTagSayNothingElse() {
        let session = TagSession(address: .claudeSession("a"), names: ["tw-fade"])
        for words in ["@", " @ ", "@tw-fade", "@Claude \n", "@claude @tw-fade"] {
            XCTAssertTrue(CommentTarget.isOnlyTag(words, session: session), words)
        }
        for words in ["", "  ", "@tw-fade?", "@inbox", "@ fix", "fix @"] {
            XCTAssertFalse(CommentTarget.isOnlyTag(words, session: session), words)
        }
        for words in ["@", "@Claude"] { XCTAssertFalse(CommentTarget.isOnlyTag(words, session: nil), words) }
    }

    func testEveryTagInACommentIsFoundWhereItStands() {
        func tagged(_ words: String, _ session: TagSession? = .claude) -> [String] {
            CommentTarget.tags(in: words, session: session).map { (words as NSString).substring(with: $0.range) + " at \($0.range.location)" }
        }
        XCTAssertEqual(tagged("👍🏽 ask @claude, then @"), ["@claude at 9", "@ at 23"])
        XCTAssertEqual(tagged("@ wraps @ 390px"), ["@ at 0"])
        XCTAssertEqual(tagged("@Claude or @Codex", nil), ["@Claude at 0", "@Codex at 11"])
    }

    func testAnAtThatTagsTheAgentCompletesToItsNameWhileOnlyItsStartIsTyped() {
        func rest(_ words: String, at caret: Int? = nil, _ session: TagSession? = .claude) -> String? {
            CommentTarget.completion(in: words, at: caret ?? (words as NSString).length, session: session)?.rest
        }
        XCTAssertEqual(rest("@"), "Claude")
        XCTAssertEqual(rest("@CL"), "aude")
        XCTAssertEqual(rest("fix this @", .codex), "Codex")
        XCTAssertEqual(rest("@ fix this", at: 1), "Claude")
        XCTAssertNil(rest("@claude"))
        XCTAssertNil(rest("@2"))
        XCTAssertNil(rest("pete@"))
        XCTAssertNil(rest("@ "))
        XCTAssertNil(rest("wraps @ 390px", at: 7))
        XCTAssertNil(rest("@", nil))
    }

    private func tagged(_ words: String, _ names: String...) -> [String] {
        CommentTarget.tags(in: words, session: TagSession(address: .claudeSession("a"), names: names)).map { (words as NSString).substring(with: $0.range) }
    }

    func testASessionsNameTagsItBesideItsAgentsNameAndNoOtherSessionsDoes() {
        XCTAssertEqual(tagged("ask @TW-fade, or @claude", "tw-fade"), ["@TW-fade", "@claude"])
        XCTAssertEqual(tagged("@fix comments again", "fix comments"), ["@fix comments"])
        XCTAssertEqual(tagged("look at @tw-fade now", "tw"), [], "a longer name is another word")
        XCTAssertEqual(tagged("@Claude polish it", "Claude polish"), ["@Claude polish"])
        XCTAssertEqual(tagged("@inbox look", "tw-fade"), [])
        XCTAssertEqual(tagged("wraps @ 390px", "390px"), [])
        XCTAssertEqual(tagged("wraps @390px", "390px"), ["@390px"])
        XCTAssertEqual(tagged("@old and @new", "new", "old"), ["@old", "@new"], "a renamed session keeps the name already typed")
    }

    func testAnAtCompletesToTheSessionsNameAndThenToItsAgents() {
        func completed(_ words: String, _ names: String...) -> CommentTarget.Completion? {
            CommentTarget.completion(in: words, at: (words as NSString).length, session: TagSession(address: .claudeSession("a"), names: names))
        }
        XCTAssertEqual(completed("fix @", "tw-fade")?.name, "tw-fade")
        XCTAssertEqual(completed("fix @cl", "tw-fade")?.name, "Claude")
        XCTAssertEqual(completed("fix @cl", "clock")?.rest, "ock")
        XCTAssertNil(completed("@tw-fade", "tw-fade"))
        XCTAssertNil(completed("@cl", "cl"))
        XCTAssertEqual(completed("@fix ", "fix comments")?.rest, "comments")
        XCTAssertEqual(completed("@fix", "fix comments")?.spaceAccepts, false)
        XCTAssertEqual(completed("@fi", "fix comments")?.spaceAccepts, true)
        XCTAssertEqual(completed("fix @", "tw-fade")?.spaceAccepts, false)
    }

    func testABarTitleIsANameOnOneLineCutWhenLong() {
        XCTAssertEqual(TagSession.name(from: " fix\n the  bar "), "fix the bar")
        XCTAssertNil(TagSession.name(from: " "))
        let long = TagSession.name(from: String(repeating: "a", count: 200))
        XCTAssertEqual(long?.count, TagSession.longestName)
        XCTAssertEqual(long?.last, "…")
    }
}

private extension TagSession {
    static let claude = TagSession(address: .claudeSession("a"))
    static let codex = TagSession(address: .codexThread(uuid: "b"))
}
