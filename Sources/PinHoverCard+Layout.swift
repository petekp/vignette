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

    /// Lays the card out at its whole size and draws its glass, rim and shadow, and the teardrop under it,
    /// once a show.
    func layOut() {
        guard let shown else { return }
        let radius = shown.body.height / 2, corner = sharp ? tipCorner : nil
        frame = shown.card.offsetBy(dx: -shown.room.minX, dy: -shown.room.minY)
        clip.frame = bounds
        content.frame.origin = .zero
        teardropView.frame = shown.start.offsetBy(dx: -shown.room.minX, dy: -shown.room.minY)
        faceHolder.frame = teardropView.bounds
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        face.root.position = CGPoint(x: -shown.start.minX, y: -shown.start.minY)
        layer?.shadowPath = Self.outline(of: CGRect(origin: .zero, size: bounds.size), radius: radius, sharp: corner)
        Self.cut(glass, to: bounds.size, radius: radius, sharp: corner)
        CATransaction.commit()
        if let fillLook {
            fill.wear(fillLook.tint, dome: fillLook.dome, radius: shown.start.height / 2, sharp: fillLook.sharp, frame: teardropView.bounds)
        }
        if let rimColors {
            rim.wear(rimColors.color, deep: rimColors.deep, radius: radius, sharp: corner.map { PinGel.Corner(right: $0.right, bottom: $0.bottom) },
                     frame: bounds)
        }
    }

    /// The card `progress` of the way from `ui.pinHoverFrom` of its size about the teardrop's tip to its whole
    /// size, and `opacity` of the way from clear to opaque. The glass lets the teardrop under it show through, so
    /// the teardrop fades out over the second half of the fade, once the card is there to take its place. Only
    /// the layer's transform and the views' opacity change, so a step draws nothing again.
    func reveal(_ progress: CGFloat, opacity: CGFloat) {
        let p = min(max(progress, 0), 1), o = min(max(opacity, 0), 1), from = min(max(Settings.shared.data.ui.pinHoverFrom, 0), 1)
        let scale = from + (1 - from) * p
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer?.setAffineTransform(CGAffineTransform(translationX: tip.x, y: tip.y).scaledBy(x: scale, y: scale).translatedBy(x: -tip.x, y: -tip.y))
        layer?.shadowOpacity = shadowOpacity * Float(o)
        CATransaction.commit()
        for view in [glass, rim, content] as [NSView] { view.alphaValue = o }
        teardropView.alphaValue = 1 - min(max((o - 0.5) * 2, 0), 1)
    }
}
