import AppKit

extension PinGel {
    struct Tint: Equatable {
        var color: SRGB
        /// What it lies on (`InkContrast.ground`), which its edge follows.
        var ground: CGFloat
        /// The colour it turns toward over light content, when it is not `GelLook.deepShare` of `color`.
        var deep: SRGB? = nil
        /// How far it turns toward that colour, 0 to 1.
        var turns: CGFloat = CGFloat(GelLook.deepOnLight)

        /// The gel of a pin `maker` made whose teardrop's square is `rect` of the picture, in image px: in the
        /// pin's colour, or grey once `resolved`. Its teardrop, its area's outline and their handles take one
        /// edge, so they read as one colour: the pale one where either `rect` or `outline`, the strips the outline covers,
        /// lies on dark content of `backdrop`, since a dark edge vanishes there. `was` is the ground the pin was
        /// judged to lie on before, which holds within `markStyle`'s margin.
        static func pin(_ maker: PinMaker, resolved: Bool, over rect: CGRect, along outline: [CGRect] = [], backdrop: LivePacket.Luminance?,
                        markStyle: MarkStyle, was: CGFloat? = nil) -> Tint {
            let color = PinShading.color(of: maker, resolved: resolved, markStyle: markStyle)
            let grounds = [[rect], outline].filter { !$0.isEmpty }.map {
                InkContrast.ground(behind: brightness(under: $0, of: backdrop) ?? 0, was: was, margin: Double(markStyle.pin.gelDeepMargin))
            }
            return Tint(color: color, ground: grounds.contains(0) ? 0 : grounds.max() ?? 0,
                        deep: PinShading.deepColor(of: maker, resolved: resolved, markStyle: markStyle))
        }

        /// The one colour of the pin's thinking light (`LivePinLight`): paler the darker what the pin lies on.
        var lit: Tint {
            let share = GelLook.deepShare, light = InkContrast.lightness(of: ground)
            let deep = deep ?? SRGB(red: color.red * share, green: color.green * share, blue: color.blue * share)
            let pale = Self.paleOnDark.mixed(with: Self.paleOnLight, by: light)
            let color = color.mixed(with: deep, by: light * turns).mixed(with: pale, by: 0.8 - 0.34 * light)
            return Tint(color: color, ground: ground, deep: color, turns: turns)
        }

        private static let paleOnDark = SRGB(red: 0.84, green: 0.92, blue: 1), paleOnLight = SRGB(red: 0.68, green: 0.76, blue: 1)

        /// A selected pin's ring over `rect` of the picture: white, or the first of `dark` that stands out from what is there.
        /// The colour it wore before, `was`, holds within `margin`. It has no dark edge of its own.
        static func ring(_ white: SRGB, dark: [SRGB], over rect: CGRect, backdrop: LivePacket.Luminance?, was: Tint?, margin: CGFloat) -> Tint {
            let behind = brightness(under: [rect], of: backdrop) ?? 0, held = was.map { $0.ground > 0 ? $0.deep ?? $0.color : $0.color }
            func stands(_ color: SRGB) -> CGFloat { InkContrast.ratio(of: color.cgColor, behind: behind) * (color == held ? 1 + margin : 1) }
            let colors = [white] + dark, best = colors.first { stands($0) >= standsOut } ?? colors.max { stands($0) < stands($1) } ?? white
            return Tint(color: white, ground: best == white ? 0 : 0.5, deep: best == white ? was?.deep ?? dark.first : best, turns: 1)
        }

        /// The contrast ratio a ring needs from what it lies on.
        private static let standsOut: CGFloat = 3

        /// The strips of the picture an outline `width` wide covers along `area`'s edge, in image px.
        static func strips(along area: CGRect, width: CGFloat) -> [CGRect] {
            let outer = area.insetBy(dx: -width / 2, dy: -width / 2), side = max(outer.height - 2 * width, 0)
            return [CGRect(x: outer.minX, y: outer.minY, width: outer.width, height: width),
                    CGRect(x: outer.minX, y: outer.maxY - width, width: outer.width, height: width),
                    CGRect(x: outer.minX, y: outer.minY + width, width: width, height: side),
                    CGRect(x: outer.maxX - width, y: outer.minY + width, width: width, height: side)]
        }

        /// The mean brightness of `backdrop` under `rects` together, each counting by its area, or nil with no backdrop.
        private static func brightness(under rects: [CGRect], of backdrop: LivePacket.Luminance?) -> CGFloat? {
            let weighed = rects.compactMap { rect in backdrop?.mean(in: rect).map { ($0 * rect.width * rect.height, rect.width * rect.height) } }
            let area = weighed.reduce(0) { $0 + $1.1 }
            return area > 0 ? weighed.reduce(0) { $0 + $1.0 } / area : nil
        }
    }
}
