import XCTest

final class LiveNoteChoiceTests: XCTestCase {
    private static let project = "/Users/p/Code/vignette"
    private static func claude(_ id: String, name: String = "x", detail: String = project) -> AgentDestination {
        AgentDestination(id: id, name: name, detail: detail, address: .claudeSession(id))
    }

    private func note(_ list: [AgentDestination], _ pick: DestinationChoice.LiveNotePick, facts: DestinationChoice.NoteFacts = .init(),
                      complete: Bool = true, fresh: Bool = true, herdr: HerdrFocus? = nil) -> DestinationChoice.Answer {
        DestinationChoice.choose(.init(destinations: list, complete: complete, fresh: fresh, herdr: herdr), for: .liveNote(pick, facts))
    }

    func testALiveNoteStartsOnTheSessionItWasSentToLast() {
        let a = Self.claude("a"), b = Self.claude("b"), c = Self.claude("c")
        let thread = AgentDestination(id: "t", name: "x", detail: Self.project, address: .codexThread(uuid: "t"))
        let renamed = Self.claude("a", name: "Renamed since")
        XCTAssertEqual(note([b, renamed], .remembered(a)).pick, renamed, "found by id, as the list has it now")
        XCTAssertEqual(note([b, a], .remembered(a)).pick?.id, "a", "the id comes before the project")
        XCTAssertEqual(note([b], .remembered(a)).pick?.id, "b", "after /clear, the one session in its project")
        XCTAssertNil(note([Self.claude("e", detail: "/Users/p/Code/other")], .remembered(a)).pick,
                     "the one session of its agent in another project is not it")
        XCTAssertEqual(note([Self.claude("e", detail: "/Users/p/Code/other"), b], .remembered(a)).pick?.id, "b",
                       "after /clear, a session in another project does not count against the one in its own")
        XCTAssertNil(note([b, c], .remembered(a)).pick, "two sessions in its project: neither is it")
        XCTAssertNil(note([thread], .remembered(a)).pick, "another agent in the same project is not it")
        XCTAssertNil(note([Self.claude("e", detail: "")], .remembered(Self.claude("d", detail: ""))).pick,
                     "no project: never matched by the agent's name")
        XCTAssertNil(note([a, b], .remembered(nil)).pick, "the responder stays, not the session used last")
        XCTAssertNil(note([], .remembered(a)).pick, "an empty list starts on the responder")

        XCTAssertEqual(note([a], .remembered(a), complete: false, fresh: false).pick?.id, "a",
                       "a kept partial list that has the session starts on it at once, without waiting for the rest")
        XCTAssertNil(note([thread], .remembered(a), complete: false, fresh: false).pick,
                     "a kept partial list without the session starts on the responder for now")
        XCTAssertEqual(note([thread, a], .remembered(a)).pick?.id, "a", "and a later answer brings the session back")
    }

    func testALiveNoteKeepsAHandPickWhileItIsListed() {
        let a = Self.claude("a"), b = Self.claude("b"), c = Self.claude("c")
        let stale = Self.claude("a", name: "Named before")
        let fresh = Self.claude("a", name: "Named since")
        XCTAssertEqual(note([fresh, b], .byHand(stale)).pick, fresh, "a listed hand pick is the list's record, not the stored copy")
        XCTAssertEqual(note([a], .byHand(a), complete: false, fresh: false).pick?.id, "a",
                       "a kept partial list keeps a listed hand pick at once")
        XCTAssertEqual(note([b], .byHand(a), complete: false, fresh: false).pick?.id, "a",
                       "a partial list without the hand pick keeps it, since the rest may list it")
        XCTAssertNil(note([b, c], .byHand(a)).pick, "a hand pick gone from the list drops to the responder")
        XCTAssertNil(note([], .byHand(a)).pick, "an empty list drops a hand pick too")
        XCTAssertNil(note([b], .byHand(a)).pick, "a hand pick is not found again after /clear")
        XCTAssertNil(note([a, b], .byHand(nil)).pick, "a hand-picked responder stays")
    }

    @MainActor
    func testALiveNoteKeepsItsWholeListAndItsTargetOverALaterPartialAnswer() {
        let a = Self.claude("a")
        let thread = AgentDestination(id: "t", name: "x", detail: Self.project, address: .codexThread(uuid: "t"))
        let note = LiveNotePopover(at: PopoverPlace(anchor: nil, at: .zero, edge: .below, body: .zero, foot: .zero), target: .session(a))
        note.setSessions(.init(destinations: [a, thread], complete: true, fresh: true))
        note.setSessions(.init(destinations: [thread], complete: false, fresh: false))
        XCTAssertEqual(note.sessionCount, 2, "the next listing's kept Codex list leaves Claude Code's sessions in the menu")
        XCTAssertEqual(note.target, .session(a), "and the session it was sent to last stays its target")
        note.setSessions(.init(destinations: [thread], complete: true, fresh: true))
        XCTAssertEqual(note.sessionCount, 1, "a complete answer replaces the list")
    }

    func testALiveNoteReadsHerdrsFocusOnlyWhenItsInkIsOnHerdrsWindow() {
        let a = Self.claude("a"), b = Self.claude("b")
        let herdr = HerdrFocus(pane: "p", tab: "t", agents: [.init(pane: "p", session: "b", tab: "t")])
        let onHerdr = DestinationChoice.NoteFacts(onHerdr: true)
        let send = DestinationChoice.choose(.init(destinations: [a, b], complete: true, fresh: true, herdr: herdr),
                                            for: .send(cameFrom: nil))
        XCTAssertEqual(send.pick?.id, "b", "Send starts on herdr's focus")
        XCTAssertNil(note([a, b], .remembered(nil), herdr: herdr).pick, "ink on another window keeps the responder")
        XCTAssertEqual(note([a, b], .remembered(nil), facts: onHerdr, herdr: herdr).pick?.id, "b", "ink on Herdr's window")
        XCTAssertEqual(note([a, b], .remembered(nil), facts: onHerdr, herdr: herdr).noteStart, .herdr)
        XCTAssertEqual(note([a, b], .remembered(nil), facts: onHerdr, complete: false, fresh: false, herdr: herdr).pick?.id, "b",
                       "while another client has still to answer")
        XCTAssertNil(note([a, b], .remembered(a), facts: onHerdr, fresh: false).pick, "not on the session before, while Herdr's focus is still to come")
        XCTAssertEqual(note([a, b], .remembered(a), facts: onHerdr).pick?.id, "a", "without Herdr's focus, the session it was sent to")
        XCTAssertEqual(note([a, b], .remembered(nil), facts: onHerdr, herdr: herdr).list.map(\.focus), [nil, nil],
                       "the note's list carries no focus")
    }

    func testANoteOnHerdrStartsOnTheFocusedSessionUntilThePersonPicksOverIt() {
        let a = Self.claude("a"), b = Self.claude("b"), c = Self.claude("c"), now = Date()
        func focus(_ session: String) -> HerdrFocus { HerdrFocus(pane: session, tab: session, agents: [.init(pane: session, session: session, tab: session)]) }
        func sent(to target: LiveNotePopover.Target, from session: String) -> String? {
            var choice = LiveNotePopover.TargetChoice(starting: .session(a), facts: .init(onHerdr: true))
            XCTAssertTrue(choice.take(.init(destinations: [a, b, c], complete: true, fresh: true, herdr: focus(session))))
            return choice.passedOver(by: target)
        }
        let kept = DestinationChoice.KeptPick(session: a, sentAt: now)
        XCTAssertEqual(note([a, b], .remembered(a), facts: .init(rememberedAt: now, onHerdr: true), herdr: focus("b")).pick?.id, "b",
                       "before the session the note before went to")
        XCTAssertEqual(note([a, b], .remembered(b), facts: .init(rememberedAt: now - 60, kept: kept, onHerdr: true), herdr: focus("b")).pick?.id, "b",
                       "before a pick in Send's menu")
        XCTAssertNil(sent(to: .session(b), from: "b"))
        let passedOver = sent(to: .session(a), from: "b")
        XCTAssertEqual(passedOver, "b")
        let after = DestinationChoice.NoteFacts(rememberedAt: now, onHerdr: true, passedOver: passedOver)
        XCTAssertEqual(note([a, b, c], .remembered(a), facts: after, herdr: focus("b")).pick?.id, "a", "a pick over the focused session holds")
        XCTAssertEqual(note([a, b, c], .remembered(a), facts: after, herdr: focus("c")).pick?.id, "c", "until another pane has the focus")
        XCTAssertEqual(note([b], .remembered(Self.claude("a", detail: "/x")), facts: after, herdr: focus("b")).pick?.id, "b", "or its session ends")
        let conversing = note([a, b], .remembered(nil), facts: .init(rememberedAt: now, onHerdr: true), herdr: focus("b"))
        XCTAssertNil(conversing.pick, "a conversation on the screen stays with its responder")
        XCTAssertEqual(conversing.noteStart, .noteBefore)
    }

    func testALiveNoteStartsOnTheNewerOfTheNoteBeforesTargetAndTheKeptPick() {
        let a = Self.claude("a"), b = Self.claude("b", detail: "/Users/p/Code/other")
        let now = Date()
        let kept = DestinationChoice.KeptPick(session: b, sentAt: now)
        XCTAssertEqual(note([a, b], .remembered(a), facts: .init(rememberedAt: now - 60, kept: kept)).pick?.id, "b",
                       "a send after the note before")
        XCTAssertEqual(note([a, b], .remembered(a), facts: .init(rememberedAt: now + 60, kept: kept)).pick?.id, "a",
                       "a note after the send")
        XCTAssertEqual(note([a, b], .remembered(nil), facts: .init(kept: kept)).noteStart, .kept, "with no note before")
        let toResponder = note([a, b], .remembered(nil), facts: .init(rememberedAt: now + 60, kept: kept))
        XCTAssertNil(toResponder.pick, "a newer note to a responder whose conversation is on the screen keeps the responder")
        XCTAssertEqual(toResponder.noteStart, .noteBefore)
        XCTAssertNil(note([a], .remembered(nil), facts: .init(kept: kept)).noteStart, "a kept pick that is not listed")
        XCTAssertNil(note([a], .remembered(a), facts: .init(rememberedAt: now - 60, kept: kept), complete: false).pick,
                     "a newer kept pick that may still be listed")
        XCTAssertEqual(note([b], .remembered(a), facts: .init(rememberedAt: now - 60, kept: kept), complete: false).pick?.id, "b")
        XCTAssertEqual(note([a, b], .remembered(Self.claude("c", detail: "/x")), facts: .init(rememberedAt: now + 60, kept: kept)).pick?.id,
                       "b", "the note before's session gone, the kept pick")
    }

    func testACachedListKeepsTheMenuButWaitsForTheNewerPickUnlessThePersonChooses() throws {
        let older = Self.claude("a")
        let newer = AgentDestination(id: "b", name: "B", address: .codexThread(uuid: "b"))
        let now = Date()
        let facts = DestinationChoice.NoteFacts(rememberedAt: now - 1, kept: .init(session: newer, sentAt: now))
        var choice = LiveNotePopover.TargetChoice(starting: .session(older), facts: facts)
        XCTAssertTrue(choice.take(.init(destinations: [older], complete: true, fresh: false)))
        let waiting = try XCTUnwrap(choice.resolve(conversing: nil, responders: [.claude]))
        XCTAssertEqual(waiting.sessions, [older])
        XCTAssertEqual(waiting.target, .responder(.claude))

        var manual = choice
        manual.handPick = .session(older)
        let fresh = DestinationChoice.Candidates(destinations: [older, newer], complete: true, fresh: true)
        XCTAssertTrue(choice.take(fresh))
        XCTAssertEqual(choice.resolve(conversing: nil, responders: [.claude])?.target, .session(newer))
        XCTAssertEqual(choice.reason, .kept)
        XCTAssertTrue(manual.take(fresh))
        XCTAssertEqual(manual.resolve(conversing: nil, responders: [.claude])?.target, .session(older))
    }

    func testALaterTurnOfAConversationCountsAsUsingItsResponder() {
        let a = Self.claude("a"), now = Date()
        let kept = DestinationChoice.KeptPick(session: a, sentAt: now)
        XCTAssertEqual(note([a], .remembered(nil), facts: .init(rememberedAt: now - 60, kept: kept)).pick?.id, "a",
                       "a send since the conversation's first note")
        let answered = note([a], .remembered(nil), facts: .init(rememberedAt: now + 60, kept: kept))
        XCTAssertNil(answered.pick, "a Reply or an answer button since that send")
        XCTAssertEqual(answered.noteStart, .noteBefore)
    }

    func testOnlyFreshSessionsCanReplaceAMissingPick() {
        let previous = Self.claude("previous")
        let replacement = Self.claude("other")
        let cached = DestinationChoice.Candidates(destinations: [replacement], complete: true, fresh: false)
        let fresh = DestinationChoice.Candidates(destinations: [replacement], complete: true, fresh: true)
        var choice = LiveNotePopover.TargetChoice(starting: .session(previous))
        XCTAssertTrue(choice.take(cached))
        XCTAssertEqual(choice.resolve(conversing: nil, responders: [.claude])?.target, .responder(.claude))
        var manual = choice
        manual.handPick = .session(previous)
        XCTAssertEqual(manual.resolve(conversing: nil, responders: [.claude])?.target, .session(previous))
        XCTAssertTrue(manual.take(fresh))
        XCTAssertEqual(manual.resolve(conversing: nil, responders: [.claude])?.target, .responder(.claude))
        XCTAssertTrue(choice.take(fresh))
        XCTAssertEqual(choice.resolve(conversing: nil, responders: [.claude])?.target, .session(replacement))
    }

    func testAnUnavailableResponderDoesNotMakeACachedSessionTheRecipient() {
        let older = Self.claude("a")
        let newer = AgentDestination(id: "b", name: "B", address: .codexThread(uuid: "b"))
        let facts = DestinationChoice.NoteFacts(kept: .init(session: newer, sentAt: Date()))
        let unavailable = LiveNotePopover.Responder(client: .claude, name: "Claude", problem: "Unavailable", canPick: false)
        func target(_ sessions: [AgentDestination], fresh: Bool) -> LiveNotePopover.Target {
            let list = DestinationChoice.Candidates(destinations: sessions, complete: true, fresh: fresh)
            return DestinationChoice.noteTarget(in: list, facts: facts, conversing: nil, responders: [unavailable]).target
        }
        XCTAssertEqual(target([older], fresh: false), .responder(.claude))
        XCTAssertEqual(target([older, newer], fresh: false), .session(newer))
        XCTAssertEqual(target([older, newer], fresh: true), .session(newer))
        XCTAssertEqual(target([older], fresh: true), .session(older))
    }

    func testALiveNoteStartsOnTheOneSessionInTheCheckoutServingThePage() {
        let root = Self.project, worktree = "/Users/p/Code/worktrees/vignette/live-ink"
        func session(_ id: String, in checkout: String?, worktree: String? = nil, client: AgentAddress? = nil) -> AgentDestination {
            AgentDestination(id: id, name: "x", detail: root, address: client ?? .claudeSession(id),
                             place: .repository(name: "vignette", root: root, worktree: worktree, subfolder: nil), checkoutFolder: checkout)
        }
        let main = session("m", in: root), tree = session("t", in: worktree, worktree: "live-ink")
        let page = DestinationChoice.NoteFacts(pageCheckout: worktree)
        XCTAssertEqual(note([main, tree], .remembered(nil), facts: page).pick?.id, "t")
        XCTAssertEqual(note([main, tree], .remembered(nil), facts: page).noteStart, .page)
        XCTAssertNil(note([tree], .remembered(nil), facts: page, fresh: false).pick)
        XCTAssertNil(note([main], .remembered(nil), facts: page).pick, "another worktree of the repository is not it")
        XCTAssertNil(note([tree, session("u", in: worktree, client: .codexThread(uuid: "u"))], .remembered(nil), facts: page).pick,
                     "two sessions in the checkout: neither")
        XCTAssertNil(note([tree], .remembered(nil), facts: page, complete: false).pick, "not before every client has answered")
        XCTAssertEqual(note([main, tree], .remembered(main), facts: page).pick?.id, "m", "the session it was sent to comes first")
        XCTAssertNil(note([session("f", in: nil)], .remembered(nil), facts: page).pick, "a session in no checkout")
    }

    func testTwoCheckoutsWhosePlacesReadAlikeAreNotOneCheckout() {
        func session(_ id: String, in checkout: String, worktree: String) -> AgentDestination {
            AgentDestination(id: id, name: "x", detail: "vignette", address: .codexThread(uuid: id),
                             place: .repository(name: "vignette", root: Self.project, worktree: worktree, subfolder: nil),
                             checkoutFolder: checkout)
        }
        let codex = session("c", in: "/Users/p/.codex/worktrees/7799/vignette", worktree: SessionPlaces.codexWorktree)
        let codexPage = DestinationChoice.NoteFacts(pageCheckout: "/Users/p/.codex/worktrees/6684/vignette")
        XCTAssertNil(note([codex], .remembered(nil), facts: codexPage).pick, "another Codex worktree of the repository")
        let menu = session("w", in: "/Users/p/Code/vignette/.worktrees/menu", worktree: "menu")
        let menuPage = DestinationChoice.NoteFacts(pageCheckout: "/Users/p/Code/worktrees/vignette/menu")
        XCTAssertNil(note([menu], .remembered(nil), facts: menuPage).pick, "another worktree with the same folder name")
    }

    func testALiveNoteNamesTheRuleItsTargetStartedOn() {
        let a = Self.claude("a")
        let both: [LiveNotePopover.Responder] = [.claude, .codex]
        var choice = LiveNotePopover.TargetChoice(starting: .responder(.claude), facts: .init(rememberedAt: Date()))
        XCTAssertNil(choice.resolve(conversing: .codex, responders: both), "nothing to start on before a list")
        XCTAssertTrue(choice.take(.init(destinations: [a], complete: true, fresh: true)))
        XCTAssertEqual(choice.resolve(conversing: .codex, responders: both)?.target, .responder(.codex),
                       "the responder the note before went to, while its conversation is on the screen")
        XCTAssertEqual(choice.reason, .noteBefore)
        choice.facts = .init()
        XCTAssertEqual(choice.resolve(conversing: nil, responders: both)?.target, .responder(.claude), "else the agent used last")
        XCTAssertEqual(choice.reason, .responder)
        choice.handPick = .session(a)
        XCTAssertEqual(choice.resolve(conversing: nil, responders: both)?.target, .session(a))
        XCTAssertEqual(choice.reason, .responder, "a hand pick leaves the rule the note started on")
        let unable = LiveNotePopover.Responder(client: .claude, name: "Claude", problem: "Not signed in.", canPick: false)
        var none = LiveNotePopover.TargetChoice(starting: .responder(.claude))
        _ = none.take(.init(destinations: [a], complete: true, fresh: true))
        XCTAssertEqual(none.resolve(conversing: nil, responders: [unable])?.target, .session(a), "no responder can answer")
        XCTAssertEqual(none.reason, .newest)
    }
}
