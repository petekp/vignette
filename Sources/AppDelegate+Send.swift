import AppKit

extension SendNotice.State {
    init(_ outcome: SubmissionOutcome) {
        switch outcome {
        case .accepted: self = .sent
        case .queued: self = .queued
        case .uncertain: self = .uncertain
        case .notSubmitted, .destinationChanged: self = .failed
        }
    }
}

extension AppDelegate {
    func wireAnnotatorSend() {
        annotator.onSend = { [weak self] shot, drawing, destination, title, message, picked in
            self?.sendDrawing(drawing, of: shot, to: destination, titled: title, message: message, picked: picked)
        }
        annotator.onPick = { [weak self] key, pick in self?.requests.repick(key, to: pick) }
        annotator.decisionPicks = { [weak self] key in self?.requests.picks(of: key) ?? [] }
        annotator.sends = AnnotationController.Sends(
            has: { [unowned self] in requests.hasSent($0) },
            messages: { [unowned self] in requests.sentMessages(of: $0) },
            settle: { [unowned self] in requests.settleField(of: $0, holding: $1) },
            keepSettled: { [unowned self] in requests.keepSettledFields() })
    }

    /// Send, from the annotator's toolbar. The drawing is rendered without closing anything; the
    /// image leaves the editor only once that rendering and the request are stored, so a failure
    /// anywhere before then leaves the drawing exactly where the hand left it.
    ///
    /// A Reply to the agent's own image, with the drawing exactly as the agent sent it, sends the
    /// person's words and no picture: the agent has it (`ScreenshotRequests.Picture.unchanged`).
    /// With no words either there is nothing new to send. The bar's Reply is unavailable then
    /// (`AnnotatorToolbar.Model.nothingToReply`), and Return copies and closes as Done does.
    func sendDrawing(_ drawing: Drawing, of shot: Screenshot, to destination: AgentDestination, titled title: String, message: String?,
                     picked: Decision.Picked? = nil) {
        guard !annotator.sending, let opening = annotator.opening else { return }
        let name = shot.url.lastPathComponent
        let carried = ScreenshotRequests.Carried.of(card: shot.url, origin: requests.origin(of: shot.url)?.address,
                                                    destination: destination.address,
                                                    asTheAgentSent: Agent.hasSentDrawing(drawing, at: shot.url), message: message,
                                                    picked: picked != nil)
        if carried == .nothingNew {
            Log.write("[send] \(name): nothing new to reply with; copied as Done")
            return finishAnnotation(shot, drawing)
        }
        let wordsAlone = carried == .wordsAlone
        let agentTitle = wordsAlone ? Agent.title(of: shot.url)?.title : nil
        annotator.sending = true
        if wordsAlone, ScreenshotRequests.isPNG(shot.url) {
            return submit(.unchanged(card: shot.url, title: agentTitle, png: nil), of: shot, to: destination, titled: title, message: message,
                          picked: picked)
        }
        let ui = settings.data.ui
        let rendered = carried.rendering(drawing)
        let apps = settings.data.sendCaptureApps ? CaptureApps.read(shot.url) : []
        let rendering = RenderingQueue.shared.render(rendered, imageAt: shot.url, output: .request, style: ui.textStyle, markStyle: ui.markStyle,
                                                     layout: .picture)
        rendering.whenDone { [weak self] output in
            guard let self else { return }
            // A rendering that answers after the opening Send was pressed in has ended belongs to no
            // image now, even the same one opened again: it is dropped, and nothing is sent and
            // nothing closed. The image open now has its own `sending`, which this leaves alone.
            guard annotator.opening == opening, let shot = annotator.current else {
                Log.write("[send] dropped \(name); the editor moved on"); return
            }
            guard let png = sendable(output, shot.key.name) else { return }
            if wordsAlone {
                return submit(.unchanged(card: shot.url, title: agentTitle, png: png), of: shot, to: destination, titled: title, message: message,
                              picked: picked)
            }
            let heard = commentDeliveries.heard(rendered.pins, on: shot.key, by: destination.address)
            let picture = ScreenshotRequests.Picture.drawing(png: png, pins: rendered.pins, base: output.base, apps: apps, heard: heard)
            submit(picture, of: shot, to: destination, titled: title, message: message, picked: picked)
        }
    }

    /// The PNG a rendering for Send made, or nil after saying on the bar why it made none.
    private func sendable(_ output: PendingRendering.Output, _ name: String) -> Data? {
        guard let png = output.png, output.failure == nil else {
            let failure = output.failure ?? .writeFailed("the rendering made no image")
            Commands.error("send", failure.code, "\(name): \(failure)")
            if case .unreadableImage = failure { annotator.sendFailed(Self.unreadable(name)) }
            else { annotator.sendFailed("Vignette couldn't render the drawing. The log has details.") }
            return nil
        }
        return png
    }

    private static func unreadable(_ name: String) -> String {
        "Vignette can't read \(name). It may have been moved or deleted."
    }

    private func submit(_ picture: ScreenshotRequests.Picture, of shot: Screenshot, to destination: AgentDestination,
                        titled title: String, message: String?, picked: Decision.Picked?) {
        let record: ScreenshotRequests.Record
        do {
            record = try requests.send(picture, source: shot.key, to: destination, message: message,
                                       instructions: settings.data.sendInstructions,
                                       grace: settings.data.ui.sendGraceSeconds, cardTitle: title, picked: picked,
                                       handPicked: annotator.handPick == destination.address, typed: annotator.typedMessage(sentAs: message))
        } catch {
            annotator.sendFailed((error as? ScreenshotRequests.Refusal)?.reason ?? "Vignette couldn't send the drawing. The log has details.")
            return
        }
        commentDeliveries.sendCarried(picture.pins, on: shot.key, request: record.id, to: destination)
        // Stored, so the request survives whatever the client does next. The image goes home
        // with a send notice rather than a Copied one: copying is Done's contract. A queued run
        // carries on. `sending` stays on, so the button keeps its plane while the bar leaves;
        // the next `prepare` resets it.
        sentShots[record.id] = shot
        annotator.sent(to: destination, as: record)
        thumbnail.showSending(shot, request: record.id, to: destination, titled: title, grace: requests.grace(of: record.id))
        thumbnail.annotationSent()
    }

    func unsend(_ shots: [Screenshot]) {
        let cancelled = shots.flatMap { requests.unsend(file: $0.key) }
        let what = shots.count == 1 ? shots[0].url.lastPathComponent : "\(shots.count) files"
        if cancelled.isEmpty { Commands.error("unsend", .nothingToUnsend, "\(what): no send of it is waiting") }
        else { Commands.ok("unsend", "request=\(cancelled.map(\.id).joined(separator: ",")) \(what)") }
    }

    /// Where the bar can send while this image is open, and the session it came from: an agent's
    /// reply to a request, or a push that named its session. Reading the sessions runs
    /// subprocesses, so it answers later; the bar offers Send once it has a session to send to.
    func refreshDestinations(for shot: Screenshot) {
        guard let opening = annotator.opening else { return }
        let capture = captureOrigin?.windows(of: shot.url)
        let unsentPick = requests.unsentPick(of: shot.key)
        let kept = annotator.beginDestinations(replyTo: requests.origin(of: shot.url), capture: capture, unsentPick: unsentPick)
        let asked = CACurrentMediaTime()
        let app = FocusReturn.shared.previousApp
        guard let client = AgentApp.client(of: app), let pid = app?.processIdentifier else {
            return listDestinations(for: shot, opening: opening, asked: asked, cameFrom: nil, kept: kept, unsentPick: unsentPick)
        }
        if let bundleID = app?.bundleIdentifier, !DestinationChoice.appRuleApplies(app: bundleID, capture: capture) {
            Log.write("[send] came from the \(client.label) app, capture shows \(capture?.first?.app ?? "another app"): thread not read")
            return listDestinations(for: shot, opening: opening, asked: asked, cameFrom: nil, kept: kept, unsentPick: unsentPick)
        }
        // The thread the agent's app shows is read before anything is listed: Claude Code's list
        // comes first and would settle the target on the session in herdr's focus, which you were not in.
        let launched = app?.launchDate
        DispatchQueue.global(qos: .userInitiated).async {
            let shown = AgentApp.shownThread(pid: pid, launched: launched)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.annotator.opening == opening else { return }
                Log.write("[send] came from the \(client.label) app, showing \(shown ?? "no thread") after=\(Int((CACurrentMediaTime() - asked) * 1000))ms")
                self.listDestinations(for: shot, opening: opening, asked: asked, cameFrom: (client, shown), kept: kept, unsentPick: unsentPick)
            }
        }
    }

    private func listDestinations(for shot: Screenshot, opening: Opening, asked: CFTimeInterval,
                                  cameFrom: (client: AgentClient, shown: String?)?, kept: AgentDestination?, unsentPick: AgentAddress?) {
        guard annotator.opening == opening, let current = annotator.current else { return }
        let last = lastSession(of: current.key, pins: annotator.editor.drawing(of: current.key)?.pins ?? [])
        sessions.list(including: SessionListing.readByID(kept: kept, cameFrom: cameFrom, last: last?.address, unsentPick: unsentPick)) { [weak self] candidates in
            guard let self else { return }
            Log.write("[send] sessions \(candidates.destinations.count)\(candidates.complete ? " complete" : "")\(candidates.fresh ? "" : " kept") after=\(Int((CACurrentMediaTime() - asked) * 1000))ms \(shot.url.lastPathComponent)")
            // A file can reopen while its earlier destination listing is still running.
            guard self.annotator.opening == opening else { return }
            self.annotator.destinationsAnswered(DestinationChoice.choose(candidates, for: .send(cameFrom: cameFrom, kept: kept, last: last, unsentPick: unsentPick)))
        }
    }

    func connectSendsToCards() {
        thumbnail.origin = { [unowned self] in requests.origin(of: $0) }
        folderWrites.callbacks.senderName = { [weak self] address, answer in self?.sessions.senderName(of: address, answer) }
        folderWrites.callbacks.nameComments = { [weak self] sender, session, key in
            guard let self else { return }
            drawings.name(sender, of: session, on: key, style: settings.data.ui.textStyle)
        }
        folderWrites.callbacks.senderRecorded = { [weak self] shot in
            self?.thumbnail.refreshSender(of: shot)
            self?.annotator.refreshSender(of: shot)
        }
        thumbnail.queuedSend = { [unowned self] in requests.queuedSend(of: ScreenshotKey(asGiven: $0.path)) }
        requests.callbacks.withdrawing = { [weak self] record in
            guard let self else { return }
            thumbnail.withdrawing(Screenshot(key: requests.sourceKey(of: record)), request: record.id)
        }
        requests.callbacks.queueChanged = { [weak self] record in
            guard let self else { return }
            sendQueueChanged(record)
            thumbnail.refreshSent(of: Screenshot(key: requests.sourceKey(of: record)))
        }
        requests.callbacks.arrived = { [weak self] record in
            guard let self else { return }
            annotator.sendArrived(requests.sourceKey(of: record))
        }
        requests.callbacks.laterAnswer = { [weak self] record, state, reason in
            guard let self else { return }
            @MainActor func says() {
                thumbnail.later(Screenshot(key: requests.sourceKey(of: record)), request: record.id, client: record.address.client,
                                titled: record.cardTitle ?? record.destinationName, state, reason: reason)
            }
            guard state == .failed else { return says() }
            commentDeliveries.sendChanged(record.id, to: .failed, reason: reason)
            thumbnail.endSentPins(record.id, says: says)
        }
    }

    func storedDrawing(_ key: ScreenshotKey) -> Drawing? {
        PixelSize(imageAt: key.url).flatMap { drawings.read(key, pixels: $0, style: settings.data.ui.textStyle) }
    }
}
