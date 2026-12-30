import CoreGraphics
import simd

extension PinGel {
    /// The thinking light at one moment, as a gel draws it itself round its first marker while that moves. `LivePinLight` is the
    /// same light over a marker that stays where it is.
    struct Tide: Equatable {
        /// How much of the light's two drawings shows at each place round the rim (`LivePinTide.places`), and at the first again.
        let shows: [SIMD2<Float>]
        /// How bright it is, 0 to 1.
        let shines: Float

        private static let dark = [SIMD2<Float>](repeating: .zero, count: LivePinTide.places + 1)

        /// `light` as it goes round. One that shows nothing is the same at every moment.
        @MainActor init(_ light: CommentPinLook.Light) {
            shines = Float(LivePinLight.beneath(light).works)
            guard shines > 0 else {
                shows = Self.dark
                return
            }
            let strengths = LivePinTide(Settings.shared.data.ui).strengths(at: light.time), ranges = LivePinTide.shown
            var shows = strengths.map { SIMD2(Float(LivePinTide.share(of: $0, in: ranges[0])), Float(LivePinTide.share(of: $0, in: ranges[1]))) }
            shows.append(shows[0])
            self.shows = shows
        }

        /// What the shader takes to light `marker`, in the coordinates of a gel lit by `look` and `scale` px a point.
        @MainActor func glass(on marker: Shape, look: GlassLook, scale: CGFloat) -> GlassTide {
            var look = look
            look.onlyLight = 1
            let seen = LivePinLight.seen(on: marker), glows = LivePinLight.glows
            return GlassTide(look: look, middle: SIMD2(Float(seen.midX * scale), Float(seen.midY * scale)),
                             glows: SIMD2(Float(glows[0]), Float(glows[1])), extent: Float(seen.width / 2 * scale), shines: shines,
                             places: Float(LivePinTide.places))
        }
    }
}
