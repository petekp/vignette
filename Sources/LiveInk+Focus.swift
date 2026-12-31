import AppKit

extension LiveInk {
    // MARK: Pulling focus

    /// The agent pulling focus: an answer's focus marks, each with its label, shown one stop at a time.
    struct FocusRun {
        let id = UUID()
        let ask: LiveAsks.Ask.ID
        var stops: [[Mark]]
        let holds: [TimeInterval]
        let window: CGWindowID
        /// Where the reply hangs at each stop after the first, by the stop's focus mark's id.
        let replies: [Mark.ID: PopoverPlace]
        var index = -1
        var timer: Timer?
        var watch: [Any] = []
        /// The pointer when the focus came in, in AppKit's global coordinates.
        var origin: CGPoint?
    }

    /// Lets go of the steps and the focus, whichever answer's they are.
    func letGoOfTour(because reason: String) {
        stopSteps()
        letGoOfFocus(because: reason)
    }

    /// Lets go of the steps or the focus when they are ask `id`'s.
    func letGoOfTour(of id: LiveAsks.Ask.ID, because reason: String) {
        if stepsAsk == id { stopSteps() }
        if focusRun?.ask == id { letGoOfFocus(because: reason) }
    }

    /// Captures the window the answer is on and pulls focus to each of `stops` in turn, for as long as
    /// the reply's sentence about it takes to read (`Focus.holds`).
    func pullFocus(_ stops: [[Mark]], window: CGWindowID?, say: String, replies: [Mark.ID: PopoverPlace], for ask: LiveAsks.Ask.ID) {
        guard !stops.isEmpty else { return }
        // One answer's steps or focus at a time: an earlier answer's tour ends as this one's begins.
        letGoOfTour(because: "replaced")
        guard let window else {
            Log.write("[live-ink] focus skipped: the answer is on no window; drawn as circles")
            return showUnfocused(stops, window: nil, for: ask)
        }
        let run = FocusRun(ask: ask, stops: stops, holds: Focus.holds(for: say, stops: stops.count), window: window, replies: replies)
        focusRun = run
        let zooms = stops.compactMap { $0.first?.focus?.zoom }
        let rack = zooms.contains(false), loupe = zooms.contains(true)
        let started = Date()
        Task { @MainActor [weak self] in
            do {
                let capture = try await LivePacket.capture(window: window)
                let picture = await Task.detached(priority: .userInitiated) {
                    FocusPicture.make(capture.image, frame: capture.frame, rack: rack, loupe: loupe)
                }.value
                guard let self, self.focusRun?.id == run.id else { return }
                guard let picture else {
                    self.focusRun = nil
                    Log.write("[live-ink] error focus picture; drawn as circles")
                    return self.showUnfocused(stops, window: window, for: ask)
                }
                Log.write("[live-ink] focus ready ms=\(Int(Date().timeIntervalSince(started) * 1000)) stops=\(stops.count)")
                self.focusRun?.stops = stops.map { stop in
                    stop.map { mark in
                        var mark = mark
                        mark.focus?.show(picture)
                        return mark
                    }
                }
                self.nextFocus()
            } catch {
                Log.write("[live-ink] error focus \(error); drawn as circles")
                guard let self, self.focusRun?.id == run.id else { return }
                self.focusRun = nil
                self.showUnfocused(stops, window: window, for: ask)
            }
        }
    }

    /// Focus could not be pulled, so each stop shows at once as a circle round its target, with its
    /// label, rather than not at all. A stop keeps its id, which the answer's actions name.
    private func showUnfocused(_ stops: [[Mark]], window: CGWindowID?, for ask: LiveAsks.Ask.ID) {
        let marks = stops.joined().map { mark -> Mark in
            guard let focus = mark.focus else { return mark }
            var circle = mark
            circle.geometry = LiveAnswerLayout.circle(around: focus.target)
            circle.focus = nil
            return circle
        }
        _ = asks.reduce(.answerShown(Set(marks.map(\.id)), for: ask))
        drawingOn.formUnion(marks.map(\.id))
        put(marks, window: window, for: ask)
    }

    /// Shows the next stop, and lets the one before go once the new one is mostly in, so the old target
    /// blurs and then the new one sharpens. The reply moves to hang from each stop, and the window's
    /// other marks fade (`lightStop`). After the last stop, lets go.
    private func nextFocus() {
        guard var run = focusRun else { return }
        let previous = run.index >= 0 ? run.stops[run.index] : []
        run.index += 1
        guard run.index < run.stops.count else { return letGoOfFocus(because: "read") }
        let stop = run.stops[run.index]
        run.origin = run.origin ?? NSEvent.mouseLocation
        run.timer = Timer.scheduledTimer(withTimeInterval: run.holds[run.index], repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.nextFocus() }
        }
        focusRun = run
        _ = asks.reduce(.answerShown(Set(stop.map(\.id)), for: run.ask))
        drawingOn.formUnion(stop.map(\.id))
        if let place = stop.first.flatMap({ run.replies[$0.id] }), var reply = asks.ask(run.ask)?.say, case .text(var words) = reply.geometry,
           asks.answer(of: reply.id) == run.ask {
            words.origin = place.body.origin
            reply.geometry = .text(words)
            reply.popover = place
            _ = asks.reduce(.replyRedrawn(reply))
            put(stop + [reply], window: run.window, for: run.ask)
        } else {
            put(stop, window: run.window, for: run.ask)
        }
        lightStop(stop, leaving: previous, on: run.window, reply: asks.ask(run.ask)?.say?.id)
        Log.write("[live-ink] focus stop=\(run.index + 1)/\(run.stops.count) zoom=\(stop.first?.focus?.zoom ?? false) hold=\(String(format: "%.1f", run.holds[run.index]))")
        watchFocus()
        guard !previous.isEmpty else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + Focus.fade * Focus.overlap * Settings.shared.motionScale) { [weak self] in
            self?.dropFocus(previous)
        }
    }

    /// Lets the focus go: the stop on the screen fades out, and the rest of the tour is dropped.
    func letGoOfFocus(because reason: String) {
        guard let run = focusRun else { return }
        focusRun = nil
        run.timer?.invalidate()
        run.watch.forEach(GlobalEvents.shared.remove)
        if run.stops.indices.contains(run.index) { dropFocus(run.stops[run.index]) }
        let all = Set(windows.marks.filter { $0.window == run.window }.map(\.mark.id))
        windows.light(all, among: all)
        Log.write("[live-ink] focus let go because=\(reason)")
    }

    /// While a stop shows, the window's other marks fade to a fifth, so nothing else draws the eye:
    /// all but the stop, the reply, and the person's ink on the stop's target or round it. Ink that
    /// only grazes the target fades. The stop `leaving` keeps
    /// its strength, since it is handing over to this one.
    private func lightStop(_ stop: [Mark], leaving: [Mark], on window: CGWindowID, reply: Mark.ID?) {
        let shown = windows.marks.filter { $0.window == window }.map(\.mark)
        let ids = Set(stop.map(\.id))
        let target = shown.first { ids.contains($0.id) }?.focus?.target ?? .null
        let handing = Set(leaving.map(\.id))
        let onTarget = { (ink: CGRect) in
            target.insetBy(dx: -8, dy: -6).contains(CGPoint(x: ink.midX, y: ink.midY)) || ink.contains(CGPoint(x: target.midX, y: target.midY))
        }
        let lit = shown.filter { mark in
            ids.contains(mark.id) || handing.contains(mark.id) || mark.id == reply
                || (!mark.agent && !asks.isAnswer(mark.id) && mark.shapeExtent.map(onTarget) == true)
        }
        windows.light(Set(lit.map(\.id)), among: Set(shown.map(\.id)))
    }

    private func dropFocus(_ stop: [Mark]) {
        let ids = Set(stop.map(\.id)).intersection(asks.answerMarks)
        guard !ids.isEmpty else { return }
        remove(ids)
        showMarks()
    }

    /// Lets the focus go when the person takes over: a key, a click, a scroll, or the pointer moving
    /// `Focus.pointerReach` from where it was when the focus came in.
    private func watchFocus() {
        guard var run = focusRun, run.watch.isEmpty else { return }
        let heard: (NSEvent) -> Void = { [weak self] event in MainActor.assumeIsolated { self?.focusHeard(event) } }
        let kinds: NSEvent.EventTypeMask = [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel, .mouseMoved]
        run.watch.append(GlobalEvents.shared.add(matching: kinds, handler: heard))
        if let local = NSEvent.addLocalMonitorForEvents(matching: kinds, handler: { heard($0); return $0 }) { run.watch.append(local) }
        focusRun = run
    }

    private func focusHeard(_ event: NSEvent) {
        guard let run = focusRun, run.index >= 0 else { return }
        switch event.type {
        case .mouseMoved:
            let mouse = NSEvent.mouseLocation
            guard let origin = run.origin, hypot(mouse.x - origin.x, mouse.y - origin.y) > Focus.pointerReach else { return }
            letGoOfFocus(because: "pointer")
        case .keyDown: letGoOfFocus(because: "key")
        case .scrollWheel: letGoOfFocus(because: "scroll")
        default: letGoOfFocus(because: "click")
        }
    }
}
