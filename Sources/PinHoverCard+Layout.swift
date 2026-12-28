import AppKit

extension PinHoverCard {
    /// Sets the words and the avatar, lays them out across a card `width` wide, and answers the card's
    /// size, at least `least` tall. The message's first line is level with the avatar's middle.
    func measure(_ words: Words, width: CGFloat, least: CGFloat) -> CGSize {
        let ui = Settings.shared.data.ui, inset = ui.pinPopoverInset, side = ui.pinAvatarSize
        message.stringValue = words.message
        replies.stringValue = words.replies ?? ""
        replies.isHidden = words.replies == nil
        avatar.frame = CGRect(x: inset, y: inset, width: side, height: side)
        avatar.layer?.cornerRadius = side / 2
        Self.paint(avatar, as: words.writer)
        let afterAvatar = inset + PinPopover.wordsIndent, wordsWidth = max(width - inset - afterAvatar, 0)
        let font = ui.pinWordsFont, lineMiddle = (font.ascender - font.descender) / 2
        message.preferredMaxLayoutWidth = wordsWidth
        Self.place(message, x: afterAvatar, y: avatar.frame.midY - lineMiddle, width: wordsWidth)
        var bottom = message.frame.maxY + font.descender
        if words.replies != nil {
            Self.place(replies, x: afterAvatar, y: message.frame.maxY + ui.pinHoverRowGap, width: wordsWidth)
            bottom = replies.frame.minY + replies.firstBaselineOffsetFromTop
        }
        return CGSize(width: width, height: max(least, bottom + inset, avatar.frame.maxY + inset))
    }

    /// Puts `label`'s text `width` wide at `x`, outside the padding a label keeps round its text, as Auto
    /// Layout places the popover's labels by their alignment rects. So the card's words line up with a
    /// popover comment's.
    private static func place(_ label: NSTextField, x: CGFloat, y: CGFloat, width: CGFloat) {
        let pad = label.alignmentRectInsets
        label.frame = CGRect(x: x - pad.left, y: y, width: width + pad.left + pad.right, height: label.fittingSize.height)
    }

    /// How far the panel reaches past the card on every side, so neither the card's shadow nor its teardrop's is cut off.
    static func shadowRoom(_ ui: UITweaks) -> CGFloat {
        max(PinGel.margins.margin(at: ui.pinElevation + PinHeight.raised), 2 * (ui.pinHoverShadowRadius + abs(ui.pinHoverShadowOffset)))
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
        if let teardropGlass { fill.wear(teardropGlass, frame: teardropView.bounds, behind: behindTeardrop) }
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
