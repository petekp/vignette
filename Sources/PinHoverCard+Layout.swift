import AppKit

extension PinHoverCard {
    /// Sets the words and the avatar, lays them out across a card `width` wide, and answers the card's
    /// size, at least `least` tall. The words start under the name, as a comment's do in the popover.
    func measure(_ words: Words, maker: PinMaker, width: CGFloat, least: CGFloat) -> CGSize {
        let ui = Settings.shared.data.ui, inset = ui.pinPopoverInset, gap = ui.pinNameGap, side = ui.pinAvatarSize
        name.stringValue = words.name
        time.stringValue = words.time ?? ""
        firstLine.stringValue = words.firstLine
        replies.stringValue = words.footnote ?? ""
        replies.isHidden = words.footnote == nil
        avatar.frame = CGRect(x: inset, y: inset, width: side, height: side)
        avatar.layer?.cornerRadius = side / 2
        Self.paint(avatar, as: maker)
        let column = max(width - 2 * inset, 0), afterAvatar = inset + PinPopover.wordsIndent
        let wordsWidth = max(column - PinPopover.wordsIndent, 0)
        let nameSize = name.fittingSize, nameWidth = min(nameSize.width, wordsWidth)
        name.frame = CGRect(x: afterAvatar, y: avatar.frame.midY - nameSize.height / 2, width: nameWidth, height: nameSize.height)
        let timeSize = time.fittingSize
        let timeTop = name.frame.minY + name.firstBaselineOffsetFromTop - time.firstBaselineOffsetFromTop
        time.frame = CGRect(x: name.frame.maxX + gap, y: timeTop, width: max(inset + column - name.frame.maxX - gap, 0), height: timeSize.height)
        let topLine = max(avatar.frame.maxY, name.frame.maxY)
        firstLine.frame = CGRect(x: afterAvatar, y: topLine + ui.pinWordsGap, width: wordsWidth, height: firstLine.fittingSize.height)
        var bottom = firstLine.frame.maxY
        if words.footnote != nil {
            replies.frame = CGRect(x: afterAvatar, y: bottom + ui.pinHoverRowGap, width: wordsWidth, height: replies.fittingSize.height)
            bottom = replies.frame.maxY
        }
        return CGSize(width: width, height: max(least, bottom + inset))
    }

    /// How far the panel reaches past the card on every side, so the card's shadow is not cut off.
    static func shadowRoom(_ ui: UITweaks) -> CGFloat {
        max(24, 2 * (ui.pinHoverShadowRadius + abs(ui.pinHoverShadowOffset)))
    }

    /// The card `progress` of the way from the teardrop to its whole size. It starts as the teardrop, its
    /// fill and number on, and as it grows the fill gives way to the glass, the rim comes in, the number
    /// goes, and the card's rows come in from the top, the writer first.
    func grow(to progress: CGFloat) {
        guard let shown else { return }
        let p = min(max(progress, 0), 1)
        func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * p }
        func ramp(_ from: CGFloat, _ to: CGFloat) -> CGFloat { min(max((p - from) / (to - from), 0), 1) }
        frame = CGRect(x: mix(shown.start.minX, shown.card.minX) - shown.room.minX, y: mix(shown.start.minY, shown.card.minY) - shown.room.minY,
                       width: mix(shown.start.width, shown.card.width), height: mix(shown.start.height, shown.card.height))
        let radius = mix(shown.start.height / 2, shown.body.height / 2), corner = sharp ? tipCorner : nil
        for view in [clip, faceHolder] as [NSView] { view.frame = bounds }
        content.frame.origin = CGPoint(x: tipCorner.right ? bounds.width - shown.card.width : 0, y: 0)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        face.root.position = CGPoint(x: -(shown.room.minX + frame.minX), y: -(shown.room.minY + frame.minY))
        layer?.shadowOpacity = shadowOpacity * Float(ramp(0, 0.35))
        layer?.shadowPath = Self.outline(of: CGRect(origin: .zero, size: bounds.size), radius: radius, sharp: corner)
        Self.cut(glass, to: bounds.size, radius: radius, sharp: corner)
        CATransaction.commit()
        glass.alphaValue = ramp(0, 0.35)
        fill.alphaValue = 1 - ramp(0.03, 0.35)
        fill.isHidden = fill.alphaValue == 0
        if let fillLook {
            fill.wear(fillLook.tint, dome: fillLook.dome, radius: radius, sharp: fillLook.sharp, frame: bounds)
            // A card turned away from an edge grows away from the teardrop's tip, and its glass has no square
            // corner, so the body's square corner rounds as the body fades.
            fill.cut(to: sharp ? nil : Self.outline(of: CGRect(origin: .zero, size: bounds.size), radius: radius, corner: fillLook.sharp,
                                                    cornerRadius: radius * ramp(0, 0.35)))
        }
        if let rimColors {
            rim.wear(rimColors.color, deep: rimColors.deep, radius: radius, sharp: corner.map { PinGel.Corner(right: $0.right, bottom: $0.bottom) },
                     frame: bounds)
        }
        rim.alphaValue = ramp(0, 0.3)
        faceHolder.alphaValue = 1 - ramp(0, 0.2)
        for label in [avatar, name, time] as [NSView] { label.alphaValue = ramp(0.2, 0.7) }
        firstLine.alphaValue = ramp(0.3, 0.8)
        replies.alphaValue = ramp(0.4, 0.9)
    }
}
