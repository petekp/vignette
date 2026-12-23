import AppKit

// MARK: Holding the pen still

extension LiveInk {
    /// Every marks layer, the screens' and the windows'.
    private var marksLayers: [LiveMarksLayer] { surfaces.map(\.overlay.marks) + windows.marksLayers }

    /// The pen went down while inking: the wait for the pending ink stops, and its fill fades.
    func pressedWhileHolding() {
        holdTimer?.invalidate()
        holdTimer = nil
        guard hold.pressed() else { return }
        let fade = Self.fillTakeBack * Settings.shared.fadeScale
        marksLayers.forEach { $0.takeBackHeldFills(fade: fade) }
    }

    /// The pen came up while inking: with ink pending, the wait starts again, and light fills the
    /// pending ink back from where the pen lifted. With no wait, the ink joins its note now.
    func liftedWhileHolding() {
        guard isInking else { return }
        let now = Date()
        guard let commitsAt = hold.lifted(at: now, seconds: Settings.shared.data.ui.liveInkHoldSeconds) else { return }
        let wait = commitsAt.timeIntervalSince(now)
        guard wait > 0 else { return commitHeldInk() }
        fill(over: wait)
        holdTimer = Timer.scheduledTimer(withTimeInterval: wait, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.commitHeldInk() }
        }
    }

    /// Runs one front of light through the pending ink over `seconds`, the newest mark first, each from
    /// where the pen lifted back to where it landed. With motion off, it all brightens evenly instead.
    private func fill(over seconds: TimeInterval) {
        let ui = Settings.shared.data.ui
        let newestFirst = hold.pending.reversed().compactMap { id in marks.first { $0.id == id } }
        let lengths = newestFirst.map { Double($0.shape(pointScale: 1, markStyle: ui.markStyle)?.stroked?.length ?? 0) }
        let even = Settings.shared.motionScale == 0
        let begin = CACurrentMediaTime()
        var times: [Mark.ID: (begin: CFTimeInterval, duration: CFTimeInterval)] = [:]
        for (mark, time) in zip(newestFirst, LiveInkHold.fillTimes(lengths: lengths, over: seconds)) {
            times[mark.id] = even ? (begin, seconds) : (begin + time.start, time.duration)
        }
        let look = HoldFillBand.Look(ui)
        marksLayers.forEach { $0.fillHeld(times, look: look, even: even) }
    }

    /// The pending ink joins the note: the wait ran out, or a key cut the chord short. The agent's
    /// marks its picks took go for good. While the chord is held, the note opens on the ink or moves
    /// to it, with the keys; a menu open now holds the note until the release, which closes the menu
    /// first. `finishing` is how long the fill takes to reach the ink's
    /// start, when the chord was cut short before it had.
    func commitHeldInk(finishing: CFTimeInterval = 0) {
        holdTimer?.invalidate()
        holdTimer = nil
        let present = Set(marks.map(\.id))
        let release = hold.commit()
        let joined = release.marks.filter(present.contains)
        let settings = Settings.shared
        marksLayers.forEach {
            $0.commitHeldFills(finishing: finishing * settings.motionScale, fade: Self.fillSettle * settings.fadeScale)
        }
        guard !joined.isEmpty else { return }
        for id in joined { _ = asks.reduce(.drew(id)) }
        let picked = Set(release.picked.map(\.mark.id))
        if !picked.isEmpty { remove(picked) }
        Log.write("[live-ink] held ink joined the note marks=\(joined.count)")
        if let extent = newInk.last?.shapeExtent { prefetch(at: CGPoint(x: extent.midX, y: extent.midY)) }
        if isInking, !chordInterrupted, releaseWatch == nil {
            let menus = LiveMenus.open()
            if menus.isEmpty { showNote() } else {
                let owners = menus.map { NSRunningApplication(processIdentifier: $0.pid)?.localizedName ?? "pid \($0.pid)" }
                Log.write("[live-ink] note waits for the release: a menu is open owners=\(owners)")
            }
        }
        showMarks()
    }

    /// The chord was let go, or inking ended, before the wait ran out: the pending ink fades, and an
    /// agent's mark a pending pick took comes back where it was. Committed ink stays. Answers whether
    /// any ink went.
    @discardableResult
    func takeBackHeldInk() -> Bool {
        holdTimer?.invalidate()
        holdTimer = nil
        let release = hold.takeBack()
        guard !release.marks.isEmpty else { return false }
        for picked in release.picked where asks.isAnswer(picked.mark.id) { putBack(picked) }
        remove(Set(release.marks))
        showMarks()
        Log.write("[live-ink] held ink taken back marks=\(release.marks.count)")
        return true
    }

    /// Puts an agent's mark a pick took back on its window, or on the surface under it.
    private func putBack(_ picked: LiveInkHold.Picked) {
        let mark = picked.mark
        drawingOn.insert(mark.id)
        if let window = picked.window, let target = windows.target(id: window) {
            windows.pin(mark, to: target)
            return
        }
        let among = inking.isEmpty ? activeSurfaces() : inking
        let centre = mark.shapeExtent.map { CGPoint(x: $0.midX, y: $0.midY) }
        guard let surface = among.first(where: { surface in centre.map(surface.overlay.globalFrame.contains) ?? false }) ?? among.first
        else { return }
        add(mark, on: surface, among: among, markStyle: Settings.shared.data.ui.markStyle)
    }

    /// Makes an answer's loop or arrow the person's own, drawn again in their colour, so the next ask
    /// is about what it points at. An answer that loops two candidates asks which one, and a tap picks
    /// it; the rest of the answer stays until that ask. While the chord is held, the pick is pending:
    /// the answer's mark leaves the screen and stays the answer's until the pick joins the note.
    func pick(_ mark: Mark, on surface: Surface, among: [Surface]) {
        let own = Mark(geometry: mark.geometry)
        stroked(own, picking: LiveInkHold.Picked(mark: mark, window: windows.window(of: mark.id)))
        // Shown in the person's colour already when the pointer rested on it first.
        if preview != .pick(mark.id) { drawingOn.insert(own.id) }
        justPicked = own.id
        place(own, on: surface, among: among, markStyle: Settings.shared.data.ui.markStyle)
        if isInking { takeOff([mark.id]) } else { remove([mark.id]) }
    }

    /// How long a fill takes to fade when the pen goes down again.
    static let fillTakeBack: CFTimeInterval = 0.2
    /// How long a fill takes to reach the ink's start when a key cuts the chord short before it has.
    static let fillFinish: CFTimeInterval = 0.2
    /// How long a fill takes to fade once its ink has joined the note.
    static let fillSettle: CFTimeInterval = 0.6
}
