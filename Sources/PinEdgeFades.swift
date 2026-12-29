import QuartzCore

/// The edges of the editor's pin gel as they show, each fading over `ui.inkGelColourFade` to the edge
/// `EditorPins` chose for its shape, stepped on live ink's clock while one fades.
@MainActor
final class PinEdgeFades<Shape: Hashable> {
    /// Called on each of the clock's refreshes while an edge fades.
    var onStep: (() -> Void)?
    private struct Edge {
        let color: SRGB
        let deep: SRGB?
        var fade: InkColourFade
    }
    private var edges: [Shape: Edge] = [:], drawing: [Shape: Edge] = [:]
    private var ticking = false

    /// The clock holds its tickers by owner and does not rest while it has one.
    isolated deinit {
        if ticking { InkClock.shared.onTick(self, nil) }
    }

    /// `tint` as `shape` shows it at `now`: faded from the edge it last showed in the same colours, or at
    /// once when it is new or its colours changed.
    func shown(_ tint: PinGel.Tint, on shape: Shape, at now: CFTimeInterval) -> PinGel.Tint {
        let held = edges[shape].flatMap { $0.color == tint.color && $0.deep == tint.deep ? $0.fade : nil }
        var fade = held ?? InkColourFade(at: tint.ground, now: now)
        var shown = tint
        shown.ground = fade.step(to: now, toward: tint.ground, settling: Settings.shared.motionUI.inkGelColourFade)
        drawing[shape] = Edge(color: tint.color, deep: tint.deep, fade: fade)
        return shown
    }

    /// Ends a drawing: the shapes it did not show are forgotten, and the clock steps the rest while one fades.
    func drawn() {
        edges = drawing
        drawing = [:]
        tick(edges.values.contains { $0.fade.isFading })
    }

    /// Shows the edges as `other` does, and goes on with their fades from the next drawing.
    func goOn(from other: PinEdgeFades) {
        edges = other.edges
    }

    /// Forgets every edge, so each shows its next one at once.
    func forget() {
        edges = [:]
    }

    /// Stops the clock's steps until the next drawing.
    func pause() {
        tick(false)
    }

    private func tick(_ on: Bool) {
        guard on != ticking else { return }
        ticking = on
        InkClock.shared.onTick(self, on ? { [weak self] _ in self?.onStep?() } : nil)
    }
}
