import XCTest

@MainActor
final class CommentChangeTests: XCTestCase {
    private let claude = AgentAddress.claudeSession("6d1f0a52-0000-4000-8000-000000000001")
    private let other = AgentAddress.claudeSession("6d1f0a52-0000-4000-8000-000000000002")

    private func pin(_ number: Int, _ comments: [Pin.Comment], resolved: Pin.Resolution? = nil, id: UUID = UUID()) -> Pin {
        Pin(id: id, number: number, place: .point(CGPoint(x: 10, y: 20)), comments: comments, resolved: resolved)
    }

    private func answer(_ text: String, from session: AgentAddress, at: Date = Date()) -> Pin.Comment {
        Pin.Comment(text: text, agent: true, agentName: "claude", session: session, at: at)
    }

    func testThePersonsPostsEditsDeletesResolvesAndReopensAreChangesAndAnAgentsAreNot() {
        let asked = Pin.Comment(text: "Move the date")
        let answered = answer("Moved it", from: claude)
        let before = pin(1, [asked, answered])
        var after = before
        after.comments[0].text = "Move the date up"
        after.comments.append(Pin.Comment(text: "Thanks"))
        let posted = after.comments[2].id
        XCTAssertEqual(CommentChange.between([before], [after]), [
            .edited(pin: before.id, comment: asked.id, text: "Move the date up"),
            .posted(pin: before.id, comment: posted, text: "Thanks", reopens: false),
        ])

        var agentOnly = before
        agentOnly.comments.append(answer("Also fixed the title", from: claude))
        agentOnly.resolved = Pin.Resolution(agent: true, agentName: "claude")
        XCTAssertEqual(CommentChange.between([before], [agentOnly]), [])

        var resolved = before
        resolved.resolved = .byPerson()
        XCTAssertEqual(CommentChange.between([before], [resolved]), [.resolved(pin: before.id)])
        XCTAssertEqual(CommentChange.between([resolved], [before]), [.reopened(pin: before.id)])

        var reopenedByPost = before
        reopenedByPost.comments.append(Pin.Comment(text: "Not quite"))
        XCTAssertEqual(CommentChange.between([resolved], [reopenedByPost]),
                       [.posted(pin: before.id, comment: reopenedByPost.comments[2].id, text: "Not quite", reopens: true)])

        XCTAssertEqual(CommentChange.between([before], []), [
            .deleted(pin: before.id, comment: asked.id, text: "Move the date"),
            .deleted(pin: before.id, comment: answered.id, text: "Moved it"),
        ])
    }

    func testAnEditToAnAgentsCommentIsAChangeOfThePersons() {
        let answered = answer("Moved it", from: claude)
        let before = pin(1, [answered])
        var after = before
        after.comments[0] = Pin.Comment(id: answered.id, text: "Moved it, but not far enough")
        XCTAssertEqual(CommentChange.between([before], [after]),
                       [.edited(pin: before.id, comment: answered.id, text: "Moved it, but not far enough")])
    }

    func testThePinsOwnSessionComesFirstThenTheScreenshotsLastSessionWhicheverIsRunning() {
        let mine = AgentDestination(id: claude.id, name: "vignette", address: claude)
        let theirs = AgentDestination(id: other.id, name: "docs", address: other)
        let answered = pin(1, [Pin.Comment(text: "Why?"), answer("Because", from: other)])
        let fresh = pin(2, [Pin.Comment(text: "And this")])
        XCTAssertEqual(CommentTarget.first(of: CommentTarget.candidates(for: answered, last: claude), running: [mine, theirs]), theirs)
        XCTAssertEqual(CommentTarget.first(of: CommentTarget.candidates(for: answered, last: claude), running: [mine]), mine)
        XCTAssertEqual(CommentTarget.first(of: CommentTarget.candidates(for: fresh, last: claude), running: [mine, theirs]), mine)
        XCTAssertNil(CommentTarget.first(of: CommentTarget.candidates(for: fresh, last: claude), running: [theirs]))
        XCTAssertNil(CommentTarget.first(of: CommentTarget.candidates(for: fresh, last: nil), running: [mine, theirs]))
    }

    func testTheLastSessionIsTheShowingSessionThenTheNewestExchangeThenTheOrigin() {
        let old = CommentTarget.Exchange(session: claude, at: Date(timeIntervalSince1970: 100))
        let new = CommentTarget.Exchange(session: other, at: Date(timeIntervalSince1970: 200))
        let undated = CommentTarget.Exchange(session: claude, at: nil)
        XCTAssertEqual(CommentTarget.last(showedIt: claude, exchanges: [new], origin: nil), claude)
        XCTAssertEqual(CommentTarget.last(showedIt: nil, exchanges: [old, new, undated], origin: claude), other)
        XCTAssertEqual(CommentTarget.last(showedIt: nil, exchanges: [], origin: other), other)
        XCTAssertNil(CommentTarget.last(showedIt: nil, exchanges: [], origin: nil))
    }

    func testOnlyANewCommentGoesToASessionThatNeverSawThePin() {
        let asked = Pin.Comment(text: "Move the date")
        let answered = answer("Moved it", from: claude)
        let pinned = pin(1, [asked, answered])
        let edit = CommentChange.edited(pin: pinned.id, comment: asked.id, text: "x")
        XCTAssertTrue(CommentTarget.knows(claude, .posted(pin: pinned.id, comment: UUID(), text: "x", reopens: false), pin: nil, delivered: []))
        XCTAssertFalse(CommentTarget.knows(claude, edit, pin: pinned, delivered: []))
        XCTAssertTrue(CommentTarget.knows(claude, edit, pin: pinned, delivered: [asked.id]))
        XCTAssertTrue(CommentTarget.knows(claude, .deleted(pin: pinned.id, comment: answered.id, text: "x"), pin: pinned, delivered: []))
        XCTAssertTrue(CommentTarget.knows(claude, .resolved(pin: pinned.id), pin: pinned, delivered: []))
        XCTAssertFalse(CommentTarget.knows(other, .resolved(pin: pinned.id), pin: pinned, delivered: []))
    }
}
