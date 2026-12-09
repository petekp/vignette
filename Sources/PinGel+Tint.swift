import AppKit

extension PinGel {
    struct Tint: Equatable {
        var color: SRGB
        /// 0 for the gel's light edge, over dark content, and 1 for its deep edge, over light content.
        var deepness: CGFloat
        /// The deep edge's colour, when it is not `ui.pinGelDeep` of `color`.
        var deep: SRGB? = nil

        /// The gel of a pin `maker` made over `rect` of the picture, in image px: in the pin's colour,
        /// or grey once `resolved`, with its deep edge where that stands out more from `backdrop` there.
        /// `wasDeep` is the edge the same shape took before, which it keeps within `markStyle`'s margin.
        static func pin(_ maker: PinMaker, resolved: Bool, over rect: CGRect, backdrop: LivePacket.Luminance?, markStyle: MarkStyle,
                        wasDeep: Bool? = nil) -> Tint {
            let color = PinShading.color(of: maker, resolved: resolved, markStyle: markStyle)
            let own = PinShading.deepColor(of: maker, resolved: resolved, markStyle: markStyle)
            let share = markStyle.pin.gelDeep
            let deep = own ?? SRGB(red: color.red * share, green: color.green * share, blue: color.blue * share)
            return Tint(color: color, deepness: deepness(of: color, deep: deep, over: rect, backdrop: backdrop, wasDeep: wasDeep,
                                                         margin: markStyle.pin.gelDeepMargin), deep: own)
        }

        /// 1 where `deep` stands out more than `color` from `backdrop` under `rect`, in image px, and 0
        /// elsewhere or with no backdrop. With `wasDeep`, the other edge takes over only by `margin`
        /// (`InkContrast.deepWins(behind:wasDeep:margin:)`).
        static func deepness(of color: SRGB, deep: SRGB, over rect: CGRect, backdrop: LivePacket.Luminance?, wasDeep: Bool? = nil,
                             margin: CGFloat = 0) -> CGFloat {
            guard let brightness = backdrop?.mean(in: rect) else { return 0 }
            let contrast = InkContrast(ice: color.cgColor, deep: deep.cgColor)
            let wins = wasDeep.map { contrast.deepWins(behind: brightness, wasDeep: $0, margin: Double(margin)) } ?? contrast.deepWins(behind: brightness)
            return wins ? 1 : 0
        }

        var isDeep: Bool { deepness >= 0.5 }
    }
}
