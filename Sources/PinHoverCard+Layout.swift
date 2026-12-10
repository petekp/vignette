import AppKit

extension PinHoverCard {
    /// Sets the words and the avatar, lays them out across a card `width` wide, and answers the card's
    /// size, at least `least` tall. The words start under the name, as a comment's do in the popover.
    func measure(_ words: Words, maker: PinMaker, width: CGFloat, least: CGFloat) -> CGSize {
        let ui = Settings.shared.data.ui, inset = ui.pinPopoverInset, side = ui.pinAvatarSize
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
        let nameWidth = min(Self.textWidth(of: name), wordsWidth)
        Self.place(name, x: afterAvatar, y: avatar.frame.midY - name.fittingSize.height / 2, width: nameWidth)
        let timeX = afterAvatar + nameWidth + ui.pinTimeGap
        let timeWidth = inset + column - timeX
        if timeWidth > 0 {
            Self.place(time, x: timeX, y: name.frame.minY + name.firstBaselineOffsetFromTop - time.firstBaselineOffsetFromTop, width: timeWidth)
        } else {
            time.frame = .zero
        }
        Self.place(firstLine, x: afterAvatar, y: name.frame.maxY + ui.pinWordsGap, width: wordsWidth)
        var last = firstLine
        if words.footnote != nil {
            Self.place(replies, x: afterAvatar, y: firstLine.frame.maxY + ui.pinHoverRowGap, width: wordsWidth)
            last = replies
        }
        let lastBaseline = last.frame.minY + last.firstBaselineOffsetFromTop
        return CGSize(width: width, height: max(least, lastBaseline + inset, avatar.frame.maxY + inset))
    }

    /// Puts `label`'s text `width` wide at `x`, outside the padding a label keeps round its text, as Auto
    /// Layout places the popover's labels by their alignment rects. So the card's words line up with a
    /// popover comment's.
    private static func place(_ label: NSTextField, x: CGFloat, y: CGFloat, width: CGFloat) {
        let pad = label.alignmentRectInsets
        label.frame = CGRect(x: x - pad.left, y: y, width: width + pad.left + pad.right, height: label.fittingSize.height)
    }

    /// How wide `label`'s text is, without its padding.
    private static func textWidth(of label: NSTextField) -> CGFloat {
        let pad = label.alignmentRectInsets
        return max(label.fittingSize.width - pad.left - pad.right, 0)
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
