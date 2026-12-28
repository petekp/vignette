import AppKit

// MARK: The tap

extension LiveInk {
    /// Takes the pointer's events while inking lasts, or leaves them to the overlays when macOS refuses.
    func startTap(since began: Date) {
        guard tap == nil else { return }
        tap = LiveInkTap.start { [weak self] input, press in self?.tapped(input, press) }
        tap?.onTurnedOff = { [weak self] in
            self?.inking.forEach { $0.overlay.tapTakesPresses = false }
            self?.letGoOfCursor()
        }
        inking.forEach { $0.overlay.tapTakesPresses = tap != nil }
        let ms = Int(Date().timeIntervalSince(began) * 1000)
        Log.write(tap == nil ? "[live-ink] error tap refused by macOS; the overlay takes the presses" : "[live-ink] tap on ms=\(ms)")
    }

    func stopTap() {
        inking.forEach { $0.overlay.tapTakesPresses = false }
        guard let tap else { return }
        tap.stop()
        self.tap = nil
        keyTap?.hearEveryPress()
        Log.write("[live-ink] tap off")
    }

    private func tapped(_ input: LiveInkOverlay.Input, _ press: Int?) {
        // The gel is lit from the pointer, and its own watch hears no move the tap takes.
        if InkClock.shared.showsInk { InkClock.shared.wake() }
        pointerActed(input, press: press)
    }
}
