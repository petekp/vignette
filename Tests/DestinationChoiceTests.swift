import XCTest

final class DestinationChoiceTests: XCTestCase {
    private static let project = "/Users/p/Code/vignette"
    private static func claude(_ id: String, name: String = "x", detail: String = project) -> AgentDestination {
        AgentDestination(id: id, name: name, detail: detail, address: .claudeSession(id))
    }

    private static func codex(_ id: String) -> AgentDestination {
        AgentDestination(id: id, name: "x", detail: project, address: .codexThread(uuid: id))
    }

    private func send(_ list: [AgentDestination], kept: AgentDestination?, complete: Bool = true, fresh: Bool = true,
                      herdr: HerdrFocus? = nil, cameFrom: (client: AgentClient, shown: String?)? = nil,
                      last: DestinationChoice.LastSession? = nil, unsentPick: AgentAddress? = nil) -> DestinationChoice.Answer {
        DestinationChoice.choose(.init(destinations: list, complete: complete, fresh: fresh, herdr: herdr),
                                 for: .send(cameFrom: cameFrom, kept: kept, last: last, unsentPick: unsentPick))
    }

    func testSendStartsOnTheImagesUnsentPickBeforeEverythingAndAsUsualOnceThatSessionIsGone() {
        let a = Self.claude("a"), b = Self.claude("b"), c = Self.claude("c"), thread = Self.codex("t")
        for showedIt in [true, false] {
            let answer = send([a, b, c], kept: c, herdr: Self.focusOnB, last: .init(address: a.address, showedIt: showedIt), unsentPick: b.address)
            XCTAssertEqual(answer.pick?.id, "b")
            XCTAssertEqual(answer.pick?.focus, .picked)
        }
        let last = DestinationChoice.LastSession(address: a.address, showedIt: false)
        let early = send([b], kept: c, complete: false, fresh: false, last: last, unsentPick: b.address)
        XCTAssertTrue(early.decided)
        XCTAssertEqual(early.pick?.id, "b")
        for fresh in [true, false] {
            let waiting = send([a, b], kept: b, complete: !fresh, fresh: fresh, last: last, unsentPick: thread.address)
            XCTAssertFalse(waiting.decided)
            XCTAssertNil(waiting.pick)
        }
        let otherThread = Self.codex("other")
        XCTAssertEqual(send([a, b, otherThread], kept: b, last: last, unsentPick: thread.address).pick?.id, "a")
        XCTAssertEqual(send([b], kept: b, unsentPick: a.address).pick?.id, "b", "a Claude Code session no fresh list has is gone")
        XCTAssertEqual(send([a, b], kept: a, last: .init(address: thread.address, showedIt: false), unsentPick: b.address).pick?.id, "b")
    }

    @MainActor
    func testAnUnsentPickInCodexAsksForASessionWhenCodexListsNothingAndTakesItsThreadOnceListed() {
        let a = Self.claude("a"), b = Self.claude("b"), thread = Self.codex("t")
        let last = DestinationChoice.LastSession(address: a.address, showedIt: true)
        func answer(_ list: [AgentDestination], fresh: Bool = true) -> DestinationChoice.Answer {
            send(list, kept: b, fresh: fresh, herdr: Self.focusOnB, last: last, unsentPick: thread.address)
        }
        func opened(with words: String) -> AnnotatorToolbar.Model {
            let model = AnnotatorToolbar.Model()
            model.begin(replyTo: nil, carryingTarget: false, unsentPick: thread.address)
            model.restore(message: words)
            return model
        }
        let model = opened(with: "fix this")
        model.answered(answer([a, b]))
        XCTAssertEqual(model.offer, .choose)
        XCTAssertNil(model.target)
        XCTAssertEqual(model.listing.sessions.map(\.id), ["a", "b"])
        XCTAssertEqual(model.handPick, thread.address)
        XCTAssertEqual(model.message, "fix this")
        model.answered(answer([a, b, thread]))
        XCTAssertEqual(model.target?.id, "t")

        let picked = opened(with: "fix this")
        picked.answered(answer([a, b]))
        picked.pick(b)
        picked.answered(answer([a, b, thread]))
        XCTAssertEqual(picked.target?.id, "b")
        XCTAssertEqual(picked.message, "fix this")

        let kept = opened(with: "fix this")
        kept.answered(answer([a, b, thread], fresh: false))
        XCTAssertEqual(kept.target?.id, "t")
        kept.answered(answer([a, b]))
        XCTAssertEqual(kept.offer, .choose, "the thread was on a list kept from before")

        let typing = opened(with: "fix this")
        typing.answered(answer([a, b, thread], fresh: false))
        typing.message = "fix this and"
        typing.answered(answer([a, b]))
        XCTAssertEqual(typing.target?.id, "t", "its message field stays while the message is written")
        typing.answered(answer([a, b, Self.codex("other")]))
        XCTAssertEqual(typing.target?.id, "a", "it has ended")

        let empty = opened(with: "fix this")
        empty.answered(answer([]))
        XCTAssertEqual(empty.offer, .copy, "there is no session to choose")

        let emptied = opened(with: "fix this")
        emptied.answered(answer([a, b, thread], fresh: false))
        emptied.message = "fix this and"
        emptied.answered(answer([]))
        XCTAssertEqual(emptied.target?.id, "t", "its message field stays while the message is written")
    }

    func testSendStartsOnTheImagesLastSessionBeforeTheKeptPick() {
        let a = Self.claude("a"), b = Self.claude("b")
        let showedIt = DestinationChoice.LastSession(address: a.address, showedIt: true)
        let sentThere = DestinationChoice.LastSession(address: a.address, showedIt: false)
        XCTAssertEqual(send([b, a], kept: b, herdr: Self.focusOnB, last: showedIt).pick?.focus, .showedIt)
        XCTAssertEqual(send([b, a], kept: b, herdr: Self.focusOnB, last: sentThere).pick?.focus, .last)
        XCTAssertEqual(send([b, a], kept: b, last: sentThere).pick?.id, "a")
        let notListedYet = send([b], kept: b, complete: false, fresh: false, last: sentThere)
        XCTAssertFalse(notListedYet.decided)
        XCTAssertNil(notListedYet.pick)
        XCTAssertEqual(send([b], kept: b, last: sentThere).pick?.id, "b", "a session no fresh list has is gone")
    }

    private static let focusOnB = HerdrFocus(pane: "p", tab: "t", agents: [.init(pane: "p", session: "b", tab: "t")])

    func testSendStartsOnTheKeptPickBeforeTheAgentsAppAndHerdrsFocus() {
        let a = Self.claude("a"), b = Self.claude("b"), shown = Self.codex("shown"), thread = Self.codex("t")
        let overHerdr = send([b, a], kept: a, herdr: Self.focusOnB)
        XCTAssertEqual(overHerdr.pick?.id, "a")
        XCTAssertEqual(overHerdr.pick?.focus, .kept)
        XCTAssertEqual(send([shown, thread, a], kept: thread, cameFrom: (.codex, "shown")).pick?.id, "t",
                       "the kept pick comes before the thread the Codex app shows")
        XCTAssertEqual(send([b, a], kept: nil, herdr: Self.focusOnB).pick?.id, "b", "with no kept pick, herdr's focus")
    }

    func testSendSettlesOnNothingElseUntilTheKeptPickIsListedOrEveryClientHasAnsweredAfresh() {
        let b = Self.claude("b"), thread = Self.codex("t"), other = Self.codex("u")
        let partial = send([b], kept: thread, complete: false, herdr: Self.focusOnB)
        XCTAssertFalse(partial.decided, "herdr's focus does not put another session on the bar first")
        let keptList = send([b, other], kept: thread, complete: true, fresh: false, herdr: Self.focusOnB)
        XCTAssertFalse(keptList.decided, "a kept Codex list may lack a thread the fresh one has")
        XCTAssertFalse(keptList.keptIsGone)
        XCTAssertTrue(send([thread], kept: thread, complete: false, fresh: false).decided,
                      "a kept list that has it settles at once")
        let gone = send([b, other], kept: thread, herdr: Self.focusOnB)
        XCTAssertTrue(gone.keptIsGone)
        XCTAssertEqual(gone.pick?.id, "b", "a gone kept pick gives way to the usual choice")
    }

    func testAnAgentThatListedNoSessionDoesNotEndTheKeptPick() {
        let b = Self.claude("b")
        let failed = send([b], kept: Self.codex("t"), herdr: Self.focusOnB)
        XCTAssertFalse(failed.keptIsGone, "a Codex listing that failed answers no threads at all")
        XCTAssertEqual(failed.pick?.id, "b", "and this image starts on the usual choice")
    }

    func testOnlyASendToAHandPickOrToTheKeptPickKeepsIt() {
        typealias Kept = DestinationChoice.KeptPick
        let a = Self.claude("a"), b = Self.claude("b")
        let then = Date(timeIntervalSince1970: 0), now = Date(timeIntervalSince1970: 300)
        let kept = Kept(session: a, sentAt: then)
        XCTAssertEqual(Kept.after(sendTo: b, isSend: true, handPicked: true, kept: kept, at: now),
                       Kept(session: b, sentAt: now), "another hand pick replaces it")
        XCTAssertEqual(Kept.after(sendTo: a, isSend: true, handPicked: false, kept: kept, at: now),
                       Kept(session: a, sentAt: now), "a send to it starts the window again")
        XCTAssertEqual(Kept.after(sendTo: a, isSend: false, handPicked: false, kept: kept, at: now), kept,
                       "a Reply to it does not")
        XCTAssertEqual(Kept.after(sendTo: b, isSend: true, handPicked: false, kept: kept, at: now), kept,
                       "a send to a start Vignette chose leaves it")
        XCTAssertNil(Kept.after(sendTo: b, isSend: true, handPicked: false, kept: nil, at: now),
                     "a start Vignette chose is never kept")
        let late = Date(timeIntervalSince1970: 900)
        XCTAssertEqual(Kept.after(sendTo: a, isSend: true, handPicked: false, kept: kept, at: late),
                       Kept(session: a, sentAt: late), "the image opened on it, so a send to it renews it after its 10 minutes")
        XCTAssertNil(Kept.after(sendTo: b, isSend: true, handPicked: false, kept: kept, at: late),
                     "a send elsewhere after its 10 minutes ends it")
        XCTAssertNil(Kept.after(sendTo: a, isSend: false, handPicked: false, kept: kept, at: late), "so does a Reply")
    }

    func testTheCodexAppRuleYieldsToACaptureThatShowsAnotherApp() {
        typealias Owner = CaptureRect.Owner
        let app = AgentApp.codexBundleID, herdr = "dev.herdr.app"
        XCTAssertTrue(DestinationChoice.appRuleApplies(app: app, capture: nil), "no capture")
        XCTAssertTrue(DestinationChoice.appRuleApplies(app: app, capture: []), "a capture no window holds")
        XCTAssertTrue(DestinationChoice.appRuleApplies(app: app, capture: [Owner(app: app, share: 0.7), Owner(app: herdr, share: 0.3)]))
        XCTAssertTrue(DestinationChoice.appRuleApplies(app: app, capture: [Owner(app: herdr, share: 0.5), Owner(app: app, share: 0.5)]),
                      "a tie keeps the app")
        XCTAssertFalse(DestinationChoice.appRuleApplies(app: app, capture: [Owner(app: herdr, share: 1)]))
        XCTAssertFalse(DestinationChoice.appRuleApplies(app: app, capture: [Owner(app: herdr, share: 0.6), Owner(app: app, share: 0.4)]))
    }

    func testAKeptPickClearedToANewIdIsNotFoundAgainByItsProject() {
        let cleared = Self.claude("a"), sameProject = Self.claude("a2")
        let answer = send([sameProject], kept: cleared)
        XCTAssertTrue(answer.keptIsGone)
        XCTAssertNil(answer.pick?.focus)
    }

    func testTheResponderIsTheAgentUsedLastAmongThoseThatCanAnswer() {
        let session = Self.claude("a")
        let thread = AgentDestination(id: "t", name: "x", detail: Self.project, address: .codexThread(uuid: "t"))
        XCTAssertEqual(DestinationChoice.responder(among: [thread, session], answering: [.claude, .codex]), .codex)
        XCTAssertEqual(DestinationChoice.responder(among: [session, thread], answering: [.claude, .codex]), .claude)
        XCTAssertEqual(DestinationChoice.responder(among: [thread, session], answering: [.claude]), .claude,
                       "a Codex thread used last does not pick a Codex that cannot answer")
        XCTAssertEqual(DestinationChoice.responder(among: [session], answering: [.codex]), .codex)
        XCTAssertEqual(DestinationChoice.responder(among: [], answering: [.claude, .codex]), .claude, "no sessions: Claude")
        XCTAssertNil(DestinationChoice.responder(among: [thread], answering: []))
    }
}
