import SwiftUI

/// Marks a card as a screen recording rather than a screenshot, since its poster frame alone looks
/// like one, and a click on it opens it instead of drawing. Shows the length once it has been read.
struct RecordingBadge: View {
    let duration: TimeInterval?
    let size: CGFloat
    var body: some View {
        HStack(spacing: size * 0.2) {
            Image(systemName: "video.fill").font(.system(size: size * 0.45, weight: .semibold))
            if let duration { Text(RecordingBadge.format(duration)).font(.system(size: size * 0.55, weight: .semibold).monospacedDigit()) }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, size * 0.35)
        .frame(height: size)
        .background(Capsule().fill(.black.opacity(0.7)))
        .fixedSize()
        .allowsHitTesting(false)
    }

    /// m:ss, or h:mm:ss past an hour, to the nearest second. Never 0:00: a clip under half a second
    /// still recorded something.
    static func format(_ seconds: TimeInterval) -> String {
        let total = max(1, Int(seconds.rounded()))
        let (h, m, s) = (total / 3600, total / 60 % 60, total % 60)
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}
