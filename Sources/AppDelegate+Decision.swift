import AppKit

extension AppDelegate {
    /// Gives the decision rail its reads, and has it read again when a send or a reply changes what they say.
    func connectDecisionRail() {
        let turns = DecisionTurns(connections: requests.connections)
        annotator.decisionReads = DecisionReads(
            sent: { [unowned self] in requests.picks(of: $0) },
            progress: { [unowned self] in requests.progress(of: $0, since: $1, isWorking: turns.isWorking) },
            isNew: { [weak self] key, drawing, answer in self?.isNew(drawing, on: key, answer: answer) },
            show: { [weak self] in self?.annotate([Screenshot(key: ScreenshotKey(asGiven: $0.path))]) })
        turns.onChange = { [weak self] request in
            guard let self, let record = requests.requests[request] else { return }
            annotator.refreshDecision(of: requests.sourceKey(of: record))
        }
        let before = requests.callbacks
        requests.callbacks.arrived = { [weak self] record in
            before.arrived(record)
            guard let self else { return }
            if record.picked != nil {
                turns.watch(record.id, in: AgentDestination(id: record.destinationID, name: record.destinationName, address: record.address))
            }
            annotator.refreshDecision(of: requests.sourceKey(of: record))
        }
        requests.callbacks.queueChanged = { [weak self] record in
            before.queueChanged(record)
            guard let self else { return }
            annotator.refreshDecision(of: requests.sourceKey(of: record))
        }
        requests.callbacks.present = { [weak self] shot in
            before.present(shot)
            guard let self, let reply = requests.keptReply(at: shot.url), let record = requests.requests[reply.requestID] else { return }
            annotator.refreshDecision(of: requests.sourceKey(of: record))
        }
    }

    /// Compares the drawing with what the card's newest send carried: the comments' words with the ones its
    /// session has, and the picture with the one sent. A drawing it can't compare counts as new.
    private func isNew(_ drawing: Drawing, on key: ScreenshotKey, answer: @escaping (Bool) -> Void) {
        if Agent.hasSentDrawing(drawing, at: key.url) { return answer(false) }
        guard let last = requests.sends(of: key).last(where: { $0.reachedClient == true }) else { return answer(true) }
        let said = drawing.handedOver.pins.flatMap(\.comments).filter { !$0.agent }
        guard said.allSatisfy({ commentDeliveries.sessionHas($0.text, for: $0.id, on: key, session: last.address) }) else { return answer(true) }
        let ui = settings.data.ui, sent = ReplyProtocol.requestDirectory(root: requests.root, requestID: last.id).appendingPathComponent("image.png")
        let rendering = RenderingQueue.shared.render(drawing.handedOver, imageAt: key.url, output: .request, style: ui.textStyle,
                                                     markStyle: ui.markStyle, layout: .picture)
        rendering.whenDone { output in
            guard let png = output.png else { return answer(true) }
            DispatchQueue.global(qos: .userInitiated).async {
                let isNew = (try? Data(contentsOf: sent)) != png
                DispatchQueue.main.async { answer(isNew) }
            }
        }
    }
}
