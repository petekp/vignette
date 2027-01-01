import AppKit

// MARK: Where the note starts

extension LiveInk {
    var noteAgent: AgentClient {
        note?.target.responder
            ?? DestinationChoice.noteTarget(in: nil, conversing: responders.conversing, responders: responders.offers).target.agent
    }

    /// Starts the responder the note this pin goes to will be aimed at, so its first answer does not
    /// wait for a cold start. A note to a session starts no process. Called on every press; `prepare`
    /// starts the process only once. With no note open, it is the
    /// one the next note will start on, which needs the sessions listed: once a chord hold, while a
    /// responder a note could start on has no process, and decided on the first complete answer. The
    /// note opens with that listing, and gets its later answers.
    func prepareResponder() {
        if let note {
            if let client = note.target.responder { responders.prepare(client) }
            return
        }
        if lastTarget?.target.session == nil, let client = responders.conversing { return responders.prepare(client) }
        guard listing?.hold != inkings, responders.anyToStart else { return }
        let listing = LiveInkHoldListing(hold: inkings)
        self.listing = listing
        guard let listSessions else { return prepareNextNote(from: nil) }
        listSessions { [weak self] candidates in
            guard let self, self.listing === listing else { return }
            if listing.answer(candidates) { prepareNextNote(from: candidates) }
        }
    }

    private func prepareNextNote(from candidates: DestinationChoice.Candidates?) {
        let start = DestinationChoice.noteTarget(in: candidates, remembered: lastTarget?.target.session, facts: noteFacts(),
                                                 conversing: responders.conversing, responders: responders.offers)
        if let client = start.target.responder { responders.prepare(client) }
    }

    /// What a new note knows before its window is read: when the note before was sent, which counts
    /// for a responder only while its conversation is on the screen, what it passed over, and Send's kept pick.
    func noteFacts() -> DestinationChoice.NoteFacts {
        let beforeCounts = lastTarget?.target.session != nil || responders.conversing != nil
        return DestinationChoice.NoteFacts(rememberedAt: beforeCounts ? lastTarget?.at : nil, kept: keptPick?(), passedOver: lastTarget?.passedOver)
    }

    /// Tells `panel` about the window its pin, the mark `anchor`, is on: whether it is Herdr's, and
    /// the checkout serving its page, which is looked up off the main thread. A lookup that ends after
    /// the note has moved to another pin is dropped.
    func learn(_ page: LivePacket.Page?, for panel: LiveNotePopover, on anchor: Mark.ID) {
        let app = page.flatMap { NSRunningApplication(processIdentifier: $0.owner)?.bundleIdentifier }
        panel.facts.onHerdr = app == HerdrFocus.bundleID
        guard let location = page?.location, let port = LivePageServer.localPort(of: location) else {
            panel.facts.pageCheckout = nil
            return
        }
        Task { @MainActor [weak self, weak panel] in
            let started = Date()
            let checkout = await Task.detached(priority: .userInitiated) { LivePageServer.checkoutFolder(serving: location) }.value
            Log.write("[live-ink] page port=\(port) checkout=\(checkout == nil ? "none" : "found") ms=\(Int(Date().timeIntervalSince(started) * 1000))")
            guard let self, let panel, self.note === panel, self.notePlace?.anchor == anchor else { return }
            panel.facts.pageCheckout = checkout
        }
    }
}
