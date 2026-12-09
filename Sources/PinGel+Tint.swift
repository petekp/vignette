import AppKit

extension PinGel {
    struct Tint: Equatable {
        var color: SRGB
        /// 0 for the gel's light edge, over dark content, and 1 for its deep edge, over light content.
        var deepness: CGFloat
        /// The deep edge's colour, when it is not `ui.pinGelDeep` of `color`.
        var deep: SRGB? = nil

        /// The gel of a pin `maker` made whose teardrop's square is `rect` of the picture, in image px: in the
        /// pin's colour, or grey once `resolved`. Its teardrop, its area's outline and their handles take one
        /// edge, so they read as one colour. That is the deep edge only where it stands out more from
        /// `backdrop` both under `rect` and along `outline`, the strips the outline covers, since the deep edge
        /// of the person's pin all but vanishes over dark content. `wasDeep` is the edge the pin took before,
        /// which it keeps within `markStyle`'s margin.
        static func pin(_ maker: PinMaker, resolved: Bool, over rect: CGRect, along outline: [CGRect] = [], backdrop: LivePacket.Luminance?,
                        markStyle: MarkStyle, wasDeep: Bool? = nil) -> Tint {
            let color = PinShading.color(of: maker, resolved: resolved, markStyle: markStyle)
            let own = PinShading.deepColor(of: maker, resolved: resolved, markStyle: markStyle)
            let share = markStyle.pin.gelDeep
            let deep = own ?? SRGB(red: color.red * share, green: color.green * share, blue: color.blue * share)
            let parts = outline.isEmpty ? [[rect]] : [[rect], outline]
            let deepEverywhere = parts.allSatisfy {
                deepness(of: color, deep: deep, under: $0, backdrop: backdrop, wasDeep: wasDeep, margin: markStyle.pin.gelDeepMargin) == 1
            }
            return Tint(color: color, deepness: deepEverywhere ? 1 : 0, deep: own)
        }

        /// The strips of the picture an outline `width` wide covers along `area`'s edge, in image px.
        static func strips(along area: CGRect, width: CGFloat) -> [CGRect] {
            let outer = area.insetBy(dx: -width / 2, dy: -width / 2), side = max(outer.height - 2 * width, 0)
            return [CGRect(x: outer.minX, y: outer.minY, width: outer.width, height: width),
                    CGRect(x: outer.minX, y: outer.maxY - width, width: outer.width, height: width),
                    CGRect(x: outer.minX, y: outer.minY + width, width: width, height: side),
                    CGRect(x: outer.maxX - width, y: outer.minY + width, width: width, height: side)]
        }

        /// 1 where `deep` stands out more than `color` from `backdrop` under `rect`, in image px, and 0
        /// elsewhere or with no backdrop. With `wasDeep`, the other edge takes over only by `margin`
        /// (`InkContrast.deepWins(behind:wasDeep:margin:)`).
        static func deepness(of color: SRGB, deep: SRGB, over rect: CGRect, backdrop: LivePacket.Luminance?, wasDeep: Bool? = nil,
                             margin: CGFloat = 0) -> CGFloat {
            deepness(of: color, deep: deep, under: [rect], backdrop: backdrop, wasDeep: wasDeep, margin: margin)
        }

        /// The same under `rects` together, each counting by its area.
        static func deepness(of color: SRGB, deep: SRGB, under rects: [CGRect], backdrop: LivePacket.Luminance?, wasDeep: Bool? = nil,
                             margin: CGFloat = 0) -> CGFloat {
            let weighed = rects.compactMap { rect in backdrop?.mean(in: rect).map { ($0 * rect.width * rect.height, rect.width * rect.height) } }
            let area = weighed.reduce(0) { $0 + $1.1 }
            guard area > 0 else { return 0 }
            let brightness = weighed.reduce(0) { $0 + $1.0 } / area
            let contrast = InkContrast(ice: color.cgColor, deep: deep.cgColor)
            let wins = wasDeep.map { contrast.deepWins(behind: brightness, wasDeep: $0, margin: Double(margin)) } ?? contrast.deepWins(behind: brightness)
            return wins ? 1 : 0
        }

        var isDeep: Bool { deepness >= 0.5 }
    }
}
