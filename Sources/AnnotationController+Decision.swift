import AppKit

// MARK: The decision rail

extension AnnotationController {
    /// The open card's decision rail, nil while the open card asks nothing.
    var decision: DecisionRailModel? { decisionRail.model }

    func wireDecisionRail() {
        decisionRail.onStage = { [weak self] id in self?.stage { $0.stage(id) } }
        decisionRail.onChangeAnswer = { [weak self] in self?.changeRail { $0.changeAnswer() } }
        decisionRail.onKeepAnswer = { [weak self] in self?.changeRail { $0.keepAnswer() } }
        decisionRail.onShow = { [weak self] in self?.decisionReads.show($0) }
        decisionRail.onPoint = { [weak self] id in self?.point(at: id) }
        decisionRail.onType = { [weak self] in self?.decisionLight.clearKeyLight() }
        decisionRail.onChooseSession = { [weak self] in self?.toolbar.showTargetMenu() }
        // Drawing on the picture or a key the rail does not take puts a key's light out.
        let press = editor.onPress
        editor.onPress = { [weak self] in
            self?.decisionLight.clear()
            press?()
        }
        let key = editor.onKey
        editor.onKey = { [weak self] in
            self?.decisionLight.clearKeyLight()
            key?()
        }
        decisionRail.onSend = { [weak self] in self?.sendFromRail(by: .click) }
        decisionRail.onReturn = { [weak self] in self?.sendFromRail(by: .returnKey) }
        decisionRail.onMessageEnd = { [weak self] in self?.window?.makeKey() }
        decisionRail.onClose = { [weak self] in self?.escInField() }
        toolbar.onDecisionReturn = { [weak self] in self?.sendFromRail(by: .commandReturn) }
        toolbar.onDecisionKey = { [weak self] key in self?.decisionKey(key) ?? false }
        let barKeys = editor.takesKey
        editor.takesKey = { [weak self] key, modifiers in
            if barKeys?(key, modifiers) == true { return true }
            guard let self, decision != nil, editor.core.gesture == nil else { return false }
            if key == .returnKey, modifiers.isEmpty {
                sendFromRail(by: .returnKey)
                return true
            }
            return toolbar.model.focus == nil && decisionKey(key, modifiers, onPicture: true)
        }
    }

    /// Opens the rail for `shot` when its card asks a question, or takes it away.
    func openDecision(of shot: Screenshot) {
        let card = Agent.decision(of: shot.url)
        decisionLight.reset()
        toolbar.model.decides = card != nil
        decisionRail.open(card, sent: card == nil ? [] : decisionReads.sent(shot.key))
        decisionOfferChanged(toolbar.model.offer)
        guard decision != nil else { return }
        refreshDecision(of: shot.key)
        refreshDecisionAge(of: shot.key)
    }

    /// Reads the open card's sends again when `key` is its file. A send under way takes the picture home, so
    /// its rail stays as it was pressed.
    func refreshDecision(of key: ScreenshotKey) {
        guard let decision, current?.key == key, !toolbar.model.sending else { return }
        var rail = decision.rail
        rail.refresh(decisionReads.sent(key))
        if decision.rail != rail { decision.rail = rail }
        let progress = rail.answer.flatMap { decisionReads.progress(key, $0.at) }
        if decision.progress != progress { decision.progress = progress }
    }

    /// Says the answer's age anew while the card stays open.
    private func refreshDecisionAge(of key: ScreenshotKey) {
        let opened = decision
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in
            guard let self, let opened, decision === opened, current?.key == key else { return }
            opened.now = Date()
            refreshDecisionAge(of: key)
        }
    }

    func placeDecision(beside frame: NSRect) {
        let center = NSPoint(x: frame.midX, y: frame.midY)
        guard decision != nil, let room = (NSScreen.screens.first { $0.frame.contains(center) } ?? NSScreen.main)?.visibleFrame else { return }
        decisionRail.place(beside: frame, in: room)
        decisionLight.draw()
    }

    /// The rail's Send goes where the bar's offer does.
    func decisionOfferChanged(_ offer: ToolbarOffer) {
        guard let decision else {
            editor.finishes = offer.finishes
            return
        }
        decision.hasSession = offer.destination != nil
        // Return goes through the rail's rules (`allowsSend`), whatever the bar offers.
        editor.finishes = .init(returnKey: .send, commandReturn: .send)
    }

    /// The person's own marks and comments, which the rail's chip counts.
    func countForDecision(_ drawing: Drawing) {
        guard let decision else { return }
        decision.marks = drawing.marks.filter { !$0.agent }.count
        decision.comments = drawing.pins.flatMap(\.comments).filter { !$0.agent }.count
        lookForNewDrawing(drawing, decision)
    }

    /// Whether an answered card's drawing holds something to send: anything the person changed since it opened,
    /// or something they left there after their last send.
    private func lookForNewDrawing(_ drawing: Drawing, _ decision: DecisionRailModel) {
        guard decision.rail.answer != nil, let key = current?.key else { return }
        let part = DecisionDrawing(drawing)
        if let opened = decision.opened {
            decision.drawingIsNew = opened.isNew || opened.drawing != part
            return
        }
        decision.opened = (part, false)
        decisionReads.isNew(key, drawing) { [weak decision] isNew in
            guard isNew, let decision else { return }
            decision.opened?.isNew = true
            decision.drawingIsNew = true
        }
    }

    /// A digit stages its option; Up and Down move the staged one, except on the picture while a
    /// mark is selected, which they nudge. A digit typed on a box or arrow just drawn starts its
    /// note. True when the key was taken.
    func decisionKey(_ key: EditorCore.Key, _ modifiers: EditorCore.Modifiers = [], onPicture: Bool = false) -> Bool {
        guard let decision, modifiers.isEmpty else { return false }
        // With only the answer showing there is nothing to stage, and a digit can start the follow-up.
        guard !decision.rail.isFolded else { return false }
        switch key {
        case .character(let character):
            guard let number = character.wholeNumberValue, number >= 1 else { return false }
            if onPicture, let note = editor.core.noteMark, editor.core.selection == [note.id] { return false }
            if stage({ $0.stage(number: number) }), case let options = decision.rail.question.options, options.indices.contains(number - 1) {
                light(options[number - 1], by: .key)
            }
            return true
        case .up, .down:
            if onPicture, !editor.core.selection.isEmpty { return false }
            if stage({ $0.move(by: key == .down ? 1 : -1) }), let marked = decision.rail.marked {
                light(marked, by: .key)
            }
            return true
        default:
            return false
        }
    }

    private func changeRail(_ change: (inout DecisionRail) -> Void) {
        guard let decision else { return }
        change(&decision.rail)
        Log.write("[decision] answer \(decision.rail.isFolded ? "folded" : "opened")")
    }

    @discardableResult
    private func stage(_ change: (inout DecisionRail) -> Bool) -> Bool {
        guard let decision else { return false }
        var rail = decision.rail
        guard change(&rail) else { return false }
        decision.rail = rail
        editorUntouched = false
        Log.write("[decision] staged \(rail.staged.joined(separator: ",").isEmpty ? "none" : rail.staged.joined(separator: ","))")
        return true
    }

    /// The pointer on an option's card in the rail, or off them all with nil.
    private func point(at id: String?) {
        guard let decision else { return }
        guard let id, let option = decision.rail.question.options.first(where: { $0.id == id }) else {
            decisionLight.leave()
            return
        }
        light(option, by: .pointer)
    }

    /// Lights `option`'s part of the picture, or for an option with none lets the dimming go.
    private func light(_ option: Decision.Option, by source: DecisionLight.Source) {
        guard let decision else { return }
        decisionLight.attach(to: editor.picture.layer, pixels: editor.core.drawing.pixels)
        decisionLight.show(decision.rail.card.lit(option), destructive: option.isDestructive, by: source)
    }

    /// What sends from a card with a question: Send's button, Return, or Cmd+Return, which is also
    /// what the bar and a comment's popover finish with.
    enum DecisionPress { case click, returnKey, commandReturn }

    private func sendFromRail(by press: DecisionPress) {
        guard decision != nil, !toolbar.model.sending else { return }
        guard let destination = toolbar.model.offer.destination else {
            decision?.show(hint: "Choose a session to send to")
            return
        }
        decisionPress = press
        editor.send(to: destination)
    }

    /// Whether a send the editor handed over goes (`DecisionRail.returnPress`). Return sends only to
    /// the session the card came from, and an option that can't be undone goes only by a click.
    /// Says why not on the rail.
    func allowsSend() -> Bool {
        let press = decisionPress
        decisionPress = .commandReturn
        guard let decision else { return true }
        guard toolbar.model.offer.destination != nil else {
            decision.show(hint: "Choose a session to send to")
            return false
        }
        if press == .returnKey, case .send = toolbar.model.offer {
            decision.show(hint: "⌘Return sends to the session you pick")
            return false
        }
        let hasDrawing = decision.rail.answer == nil ? !toolbar.model.drawingAsSent : decision.drawingIsNew
        switch decision.rail.returnPress(hasWords: toolbar.model.sentMessage != nil, hasDrawing: hasDrawing) {
        case .send: return true
        case .clickToSend where press == .click: return true
        case .clickToSend(let title):
            decision.show(hint: "Click \(title) to send it")
            return false
        case .nothing:
            decision.pulse()
            return false
        }
    }
}
