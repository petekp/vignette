import AppKit

// MARK: The tap

extension LiveInk {
    /// Takes the pointer's events while inking lasts, or leaves them to the overlays when macOS refuses
    /// (`sharePresses`).
    func startTap(since began: Date) {
        guard tap == nil else { return }
        tap = LiveInkTap.start { [weak self] input, press in self?.tapped(input, press) }
        tap?.onTurnedOff = { [weak self] in
            self?.sharePresses()
            self?.letGoOfCursor()
        }
        let ms = Int(Date().timeIntervalSince(began) * 1000)
        Log.write(tap == nil ? "[live-ink] error tap refused by macOS; the overlay takes the presses" : "[live-ink] tap on ms=\(ms)")
    }

    /// The overlays take the presses the tap does not.
    func sharePresses() {
        let tapTakesPresses = tap?.takesPresses == true
        inking.forEach { $0.overlay.tapTakesPresses = tapTakesPresses }
    }

    /// Called once the overlays have stopped inking, or they would take the pointer for a moment.
    func stopTap() {
        defer { sharePresses() }
        guard let tap else { return }
        tap.stop()
        self.tap = nil
        keyTap?.hearEveryPress()
        Log.write("[live-ink] tap off")
    }

    private func tapped(_ input: LiveInkOverlay.Input, _ press: Int?) {
        pointerActed(input, press: press)
    }
}
