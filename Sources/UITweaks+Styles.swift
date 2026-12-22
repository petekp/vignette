import AppKit

extension UITweaks {
    var inkHandFeel: InkHand.Feel {
        InkHand.Feel(width: self.inkHandWidth, speed: self.inkHandSpeed, thinnest: self.inkHandThinnest, widest: self.inkHandWidest,
                     memory: Int(self.inkHandSpeedMemory.rounded()), smoothing: Int(self.inkHandWidthSmoothing.rounded()),
                     startTaper: self.inkHandStartTaper, startWidth: self.inkHandStartWidth, endTaper: self.inkHandEndTaper, endWidth: self.inkHandEndWidth)
    }

    var editorMetrics: EditorMetrics {
        EditorMetrics(dragDistance: self.dragDistance, hitMargin: self.hitMargin, cornerHitSize: self.cornerHitSize, edgeHitSize: self.edgeHitSize,
                      smallSide: self.smallSide, handleSize: self.handleSize, dotRadius: self.dotRadius, dotHitRadius: self.dotHitRadius,
                      smallestRectangle: self.smallestRectangle, shortestArrow: self.shortestArrow, textDragDelay: self.textDragDelay,
                      textDragDistance: self.textDragDistance, newTextSize: self.newTextSize, selectionOutlineWidth: self.selectionOutlineWidth)
    }

    /// The system font's weight nearest `value`, 100 to 900. The system font draws only its nine named
    /// weights, whatever weight it is asked for (measured on macOS 15), so a weight picks one: 100 is
    /// the first.
    static func weight(_ value: Double, fallback: Double) -> NSFont.Weight {
        let weights: [NSFont.Weight] = [.ultraLight, .thin, .light, .regular, .medium, .semibold, .bold, .heavy, .black]
        let weight = value.isFinite ? min(max(value, 100), 900) : fallback
        return weights[Int((weight / 100).rounded()) - 1]
    }

    /// The style every text is set in.
    var textStyle: TextStyle {
        TextStyle(personFont: self.textFont, personWeight: Self.weight(self.textWeight, fallback: UITweaks().textWeight),
                  agentFont: self.agentTextFont, agentWeight: Self.weight(self.agentTextWeight, fallback: UITweaks().agentTextWeight),
                  lineHeight: self.textLineHeight, padTop: self.notePaddingTop, padBottom: self.notePaddingBottom, padSide: self.notePaddingSide,
                  widthCap: self.noteMaxWidth, badgeInset: self.badgeInset, badgeOverlap: self.badgeOverlap, agentSize: self.agentTextSize / 100)
    }

    /// How big a new drawing's marks are on its screenshot.
    var markScaleRule: MarkScaleRule {
        MarkScaleRule(power: self.markScalePower, smallestNoteText: self.smallestNoteText, newTextSize: self.newTextSize)
    }

    /// How big the marks are on a card live ink makes: full size on any picture, since the card shows
    /// a window as live ink drew on it, at the screen's own size. An agent's note keeps its floor.
    var liveInkMarkScaleRule: MarkScaleRule {
        MarkScaleRule(power: 0, smallestNoteText: self.smallestNoteText, newTextSize: self.newTextSize)
    }

    /// The colour at `path`. One that is not `#rrggbb` takes the default's, as `validated` has already
    /// reported.
    private func color(_ path: KeyPath<UITweaks, String>) -> SRGB { SRGB(hex: self[keyPath: path]) ?? SRGB(hex: UITweaks()[keyPath: path])! }

    /// How every mark is painted.
    var markStyle: MarkStyle {
        return MarkStyle(strokeWidth: self.strokeWidth, edgeWidth: self.edgeWidth, personColor: color(\.personColor), agentColor: color(\.agentColor),
                         edgeColor: color(\.edgeColor), wordColor: color(\.noteTextColor), shadowOpacity: self.shadowOpacity,
                         arrowheadLength: self.arrowheadLength, arrowheadWidth: self.arrowheadWidth, pin: pinStyle)
    }

    var pinStyle: PinStyle {
        PinStyle(side: self.pinSize, numberSize: self.pinNumberSize, numberWidth: self.pinNumberWidth, numberWeight: self.pinNumberWeight,
                 clusterOverlap: self.clusterOverlap,
                 clusterPadding: self.clusterPadding, farthestMove: self.pinFarthestMove, listNarrowest: self.commentListNarrowest,
                 listWidestBelow: self.commentListWidestBelow, listWidthBeside: self.commentListWidthBeside,
                 listRowPadding: self.commentListRowPadding, listWordsGap: self.commentListWordsGap,
                 listParagraphSpacing: self.commentListParagraphSpacing, gradient: self.pinGradient, bottomShade: self.pinBottomShade, rimWidth: self.pinRimWidth,
                 shadowRadius: self.pinShadowRadius, shadowOffset: self.pinShadowOffset, shadowOpacity: self.pinShadowOpacity,
                 logoSize: self.pinLogoSize, answerSize: self.pinAnswerSize, oneColourLogoSize: self.pinOneColourLogoSize,
                 resolvedColor: color(\.pinResolvedColor), personColor: color(\.inkGelLight), personDeepColor: color(\.inkGelDeep),
                 gelDome: self.pinGelDome, gelDeep: self.pinGelDeep, gelDeepMargin: self.pinGelDeepMargin, gelRod: self.pinGelRod,
                 gelHandle: self.pinGelHandle, gelHandleCore: self.pinGelHandleCore,
                 gelHandleRounding: self.pinGelHandleRounding, gelHandleCoreShadow: self.pinGelHandleCoreShadow,
                 gelHandleCoreShadowRadius: self.pinGelHandleCoreShadowRadius, gelHandleCoreColor: color(\.pinGelHandleCoreColor),
                 gelRing: self.pinGelRing, gelRingGap: self.pinGelRingGap,
                 gelRingColor: color(\.pinGelRingColor), gelRingDeepColor: color(\.pinGelRingDeepColor),
                 gelFaceShadow: self.pinGelFaceShadow, gelFaceShadowRadius: self.pinGelFaceShadowRadius,
                 offerSize: self.pinOfferSize, offerGap: self.pinOfferGap)
    }

    /// The names a text style tweak takes: macOS's text styles, which follow the system's text size.
    static let textStyleNames = ["largeTitle", "title1", "title2", "title3", "headline", "subheadline", "body", "callout", "footnote",
                                 "caption1", "caption2"]

    /// The system font in the text style named `name` (`textStyleNames`), or in `fallback` for a name
    /// that is not one.
    static func font(textStyle name: String, fallback: NSFont.TextStyle) -> NSFont {
        let styles: [String: NSFont.TextStyle] = ["largeTitle": .largeTitle, "title1": .title1, "title2": .title2, "title3": .title3,
                                                  "headline": .headline, "subheadline": .subheadline, "body": .body, "callout": .callout,
                                                  "footnote": .footnote, "caption1": .caption1, "caption2": .caption2]
        return .preferredFont(forTextStyle: styles[name] ?? fallback)
    }

    /// A writer's name in the pin popover, at its text style's size and its own weight.
    var pinNameFont: NSFont {
        let size = Self.font(textStyle: self.pinNameTextStyle, fallback: .subheadline).pointSize
        return .systemFont(ofSize: size, weight: Self.weight(self.pinNameWeight, fallback: UITweaks().pinNameWeight))
    }

    /// A comment's words, in the popover, its field and the hover card.
    var pinWordsFont: NSFont { Self.font(textStyle: self.pinWordsTextStyle, fallback: .body) }

    /// A tag in a comment's words, at their size and its own weight.
    var pinTagFont: NSFont {
        .systemFont(ofSize: pinWordsFont.pointSize, weight: Self.weight(self.pinTagWeight, fallback: UITweaks().pinTagWeight))
    }

    /// The small words round a comment: its time, a delivery's status and note, who resolved the pin,
    /// the agent at work, and the hover card's time and replies.
    var pinDetailFont: NSFont { Self.font(textStyle: self.pinDetailTextStyle, fallback: .subheadline) }

    /// The small words' colour: macOS's secondary label colour at `pinDetailOpacity` of its opacity, resolved in
    /// plain Aqua or Dark Aqua. In the popover content's vibrant appearance that colour resolves to an opaque
    /// grey, which an opacity cannot dim. Resolved plain, it is translucent there as on the card, so the card's
    /// and the popover's small words are the same colour.
    var pinDetailColor: NSColor {
        let share = min(max(self.pinDetailOpacity, 0), 1)
        return NSColor(name: nil) { appearance in
            let plain = appearance.bestMatch(from: [.aqua, .darkAqua]).flatMap(NSAppearance.init(named:)) ?? appearance
            var color = NSColor.secondaryLabelColor
            plain.performAsCurrentDrawingAppearance {
                color = NSColor.secondaryLabelColor.usingColorSpace(.sRGB) ?? color
            }
            return color.withAlphaComponent(color.alphaComponent * share)
        }
    }

    /// The writer's name on the hover card, at its text style's size and the popover's name weight.
    var pinHoverNameFont: NSFont {
        let size = Self.font(textStyle: self.pinHoverNameTextStyle, fallback: .headline).pointSize
        return .systemFont(ofSize: size, weight: Self.weight(self.pinNameWeight, fallback: UITweaks().pinNameWeight))
    }
}
