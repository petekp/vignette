import QuartzCore

extension InkMarkLayer {
    /// Draws a short line once, out of sight, so the first gel a person sees does not wait for Metal
    /// to set itself up.
    static func warmUp(scale: CGFloat) {
        let layer = InkMarkLayer(scale: scale)
        let line = InkHand.Stroke(points: [CGPoint(x: 0, y: 0), CGPoint(x: 30, y: 4), CGPoint(x: 60, y: 0)], widths: [1, 1, 1])
        layer.showPen(line, settled: 0, markStyle: Settings.shared.data.ui.markStyle)
        guard let commands = InkGel.metal?.queue.makeCommandBuffer(),
              layer.encode(at: CACurrentMediaTime(), time: InkClock.shared.time, into: commands) != nil else { return }
        commands.commit()
    }
}
