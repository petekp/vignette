import AppKit

extension LiveNoteCards {
    /// A session's answer to a note, as its result card: the note's window captured afresh, with the
    /// answer drawn on it as a card draws one, each mark at the words it names in that capture, since
    /// the session has likely changed what the window shows. Answers nil when the window cannot be
    /// captured, and the reply then becomes a card on the picture the session was sent.
    func drawFresh(_ answer: LiveAnswer, for record: ScreenshotRequests.Record, on note: Note,
                   done: @escaping ([Int]?) -> Void) {
        guard let window = note.window else { return done(nil) }
        let request = record.id
        let destination = AgentDestination(id: record.destinationID, name: record.destinationName, address: record.address)
        let ui = Settings.shared.data.ui
        Task { @MainActor [weak self] in
            do {
                let packet = try await LivePacket.build(at: CGPoint(x: note.ink.midX, y: note.ink.midY), window: window, ink: [],
                                                        style: ui.textStyle, markStyle: ui.markStyle)
                // A window off the screen, minimized or closed, is not captured: `build` takes the
                // window under the point then, which is another app's.
                guard packet.windowID == window else {
                    Log.write("[live-ink] no result capture for request=\(request): its window is not on the screen")
                    return done(nil)
                }
                let card = ResultCard(frame: packet.frame, pixels: PixelSize(width: packet.capture.width, height: packet.capture.height),
                                      pointScale: packet.scale, page: packet.page, lines: packet.lines)
                let drawn = card.marks(for: answer, about: note.ink, style: ui.textStyle, smallestText: ui.smallestNoteText,
                                       agent: note.destination.client.rawValue)
                Log.write("[live-ink] result for request=\(request) marks=\(answer.marks.count) notFound=\(drawn.notDrawn.count)")
                guard let self else { return done(nil) }
                let asking = DecisionCard.asking(answer, id: DecisionCard.actionsID(request: request), targets: drawn.targets,
                                                 note: record.message)
                addResult(packet.capture, pointScale: packet.scale, marks: drawn.marks, answering: [request], from: destination,
                          asking: asking) { shot in
                    done(shot == nil ? nil : drawn.notDrawn)
                }
            } catch {
                Log.write("[live-ink] no result capture for request=\(request): \(error)")
                done(nil)
            }
        }
    }

    /// A session's answer that came after its note's result card was made, drawn on that card, each
    /// mark at the words it names in the card's picture. Answers nil when there is no such card, and
    /// the reply then becomes a card on the picture the session was sent.
    func drawOnResultCard(_ answer: LiveAnswer, for record: ScreenshotRequests.Record, on note: Note,
                          done: @escaping ([Int]?) -> Void) {
        let request = record.id
        guard let made = note.resultCard, let file = made.file, FileManager.default.fileExists(atPath: file.url.path) else {
            return done(nil)
        }
        let ui = Settings.shared.data.ui
        let agent = note.destination.client.rawValue
        Task { @MainActor [weak self] in
            let image = made.image
            let lines = await Task.detached(priority: .userInitiated) { LivePacket.read(image) }.value
            // The page is not known here, so the words may go anywhere on the picture.
            let card = ResultCard(frame: made.frame, pixels: PixelSize(width: image.width, height: image.height),
                                  pointScale: made.pointScale, page: nil, lines: lines)
            let drawn = card.marks(for: answer, about: note.ink, style: ui.textStyle, smallestText: ui.smallestNoteText, agent: agent)
            Log.write("[live-ink] result for request=\(request) marks=\(answer.marks.count) notFound=\(drawn.notDrawn.count) on \(file.key.name)")
            guard let self else { return done(nil) }
            if let asking = DecisionCard.asking(answer, id: DecisionCard.actionsID(request: request), targets: drawn.targets,
                                                note: record.message) {
                Agent.record(decision: asking, on: file.url)
            }
            guard !drawn.marks.isEmpty else { return done(drawn.notDrawn) }
            addMarks(drawn.marks, agent, file.key) { result in
                guard case .failure(let failure) = result else { return done(drawn.notDrawn) }
                Log.write("[live-ink] error result marks \(file.key.name): \(failure)")
                done(nil)
            }
        }
    }

    /// A live ink note's result, as a card from the session it went to: `window`, the note's window
    /// as it was when the result came, with `marks` from the session's answer. It carries the agent
    /// and the session as a push with `add` does, so it wears the agent's tab and Reply on it goes
    /// back to that session. `requests` are the notes the card answers, and it takes the pins of the first. Answers the card, or nil
    /// when it was not made.
    func addResult(_ window: CGImage, pointScale: CGFloat, marks: [AgentMark], answering requests: [String], from destination: AgentDestination,
                   asking: DecisionCard? = nil, done: @escaping (Screenshot?) -> Void) {
        folder.writeCard(named: "Live ink result", png: { LivePacket.screenshotPNG(window, pointScale: pointScale) },
                         from: destination) { [weak self] shot in
            guard let self, let shot else { return done(nil) }
            let name = shot.key.name
            let agent = destination.client.rawValue
            if let asking { Agent.record(decision: asking, on: shot.url) }
            let show = { [weak self] in
                guard let self else { return }
                Log.write("[live-ink] result card \(name) agent=\(agent) marks=\(marks.count) notes=\(requests.count)")
                if let lead = requests.first { cards.foldSentPins(lead, on: shot, answering: requests) }
                folder.ready(shot)
                done(shot)
            }
            guard !marks.isEmpty else { return show() }
            addMarks(marks, agent, shot.key) { result in
                if case .failure(let failure) = result { Log.write("[live-ink] error result marks \(name): \(failure)") }
                show()
            }
        }
    }
}
