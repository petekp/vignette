import XCTest

@MainActor
class AtSearchTestCase: XCTestCase {
    func session(_ id: String) -> AgentDestination {
        AgentDestination(id: id, name: id, address: .claudeSession(id), lastUsed: Date(timeIntervalSince1970: 0))
    }

    func typing(_ list: [AgentDestination], in toolbar: AnnotatorToolbar) throws -> NSTextView {
        let focus = HerdrFocus(pane: "p", tab: "t", agents: [.init(pane: "p", session: list[0].id, tab: "t")])
        toolbar.model.shown = true
        toolbar.model.begin(replyTo: nil, carryingTarget: false)
        toolbar.model.answered(DestinationChoice.choose(
            .init(destinations: list, complete: true, fresh: true, herdr: focus), for: .send(cameFrom: nil)))
        XCTAssertEqual(toolbar.model.target?.id, list[0].id)
        toolbar.place(below: NSRect(x: 60, y: 373, width: 1257, height: 333), gap: 9)
        toolbar.panel.contentView?.layoutSubtreeIfNeeded()
        runTheMainQueue()
        func field(in view: NSView) -> NSTextField? {
            if let field = view as? NSTextField, field.isEditable { return field }
            return view.subviews.lazy.compactMap(field(in:)).first
        }
        let message = try XCTUnwrap(toolbar.panel.contentView.flatMap(field(in:)))
        XCTAssertTrue(toolbar.panel.makeFirstResponder(message))
        return try XCTUnwrap(message.currentEditor() as? NSTextView)
    }

    func listing(_ list: [AgentDestination]) -> DestinationChoice.Answer {
        DestinationChoice.choose(.init(destinations: list, complete: true, fresh: true), for: .send(cameFrom: nil))
    }

    func type(_ keys: String, in toolbar: AnnotatorToolbar) throws {
        for key in keys {
            let codes: [Character: UInt16] = ["\r": 36, "\t": 48, "\u{1B}": 53, "\u{F701}": 125]
            let flags: NSEvent.ModifierFlags = key == "\u{F701}" ? [.numericPad, .function] : []
            toolbar.panel.sendEvent(try XCTUnwrap(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: toolbar.panel.windowNumber, context: nil,
                characters: String(key), charactersIgnoringModifiers: String(key), isARepeat: false, keyCode: codes[key] ?? 0)))
        }
    }

    func waitForKeysToLeaveTheImage(_ toolbar: AnnotatorToolbar) {
        runTheMainQueue(within: AnnotatorToolbar.keysForMessageWait - 0.5) { toolbar.keysForMessage == nil }
    }

    func key(_ character: String, code: UInt16 = 0, _ modifiers: NSEvent.ModifierFlags = [], isRepeat: Bool = false) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: 0, context: nil,
                                       characters: character, charactersIgnoringModifiers: character, isARepeat: isRepeat, keyCode: code))
    }
}
