import Foundation

extension UITweaks {
    /// The editor's tweaks: its handles and hit areas, the pins and the comment list, the marks and the
    /// stitch (`TweakCatalog+Editor.swift`).
    struct Editor: Decodable, Equatable {
        // The editor (`EditorMetrics`): screen pt, the same size at any zoom, unless it says otherwise
        var dragDistance = 4.0           // how far a press travels before it is a drag
        var hitMargin = 4.0              // added to a stroke's half-width to make its hit band
        var cornerHitSize = 13.5         // a corner handle's hit area, a square centred on the corner
        var edgeHitSize = 9.0            // an edge handle's hit area, a strip along the whole side
        var smallSide = 16.0             // a mark shorter than this keeps its handles' hit areas outside it
        var handleSize = 8.0             // the corner square drawn
        var dotRadius = 4.0              // an arrow dot's drawn radius
        var dotHitRadius = 12.0          // an arrow dot's hit radius, and its halo's
        var smallestRectangle = 4.0      // a new rectangle's shortest side
        var shortestArrow = 8.0          // a new arrow's shortest length
        var textDragDelay = 0.15         // seconds a Text tool press waits before a sideways drag sets a wrap width; a threshold, not motion
        var textDragDistance = 24.0      // and the sideways travel it needs
        var newTextSize = 17.0           // pt of the drawing, not of the screen
        var selectionOutlineWidth = 3.5  // the whole outline, light edge included; it runs this far outside a mark
        var noteSettleDuration = 0.25    // seconds a note takes to move to its balanced lines when typing ends
        // Comments (`PinStyle`): drawing pt, or shares of a pin's size, or multiples of the list's text size.
        // The popover's, the hover card's and the menus' lengths are screen pt
        var pinSize = 34.0               // the square a teardrop fits in
        var pinBloomDuration = 0.3       // seconds a new pin in the editor takes to bloom out of its tip
        var pinBloomFrom = 0.0           // the share of its size it blooms from
        var pinOfferSize = 0.47          // the teardrop a new box offers to become a comment with, a share of the pin's size
        var pinOfferGap = 4.0            // screen pt between it and the box's corner square
        var pinNumberSize = 0.48
        var pinNumberWidth = 0.64        // the widest a number is set
        var pinNumberWeight = 600.0      // 100 Ultralight to 900 Black, as the nearest of the system font's weights
        var clusterOverlap = 0.34        // pins cluster when their bodies overlap by more than this share of their width
        var clusterPadding = 0.65        // beside a cluster's label
        var pinFarthestMove = 6.0        // pin sizes a rendering may move a teardrop from its place
        var commentListNarrowest = 12.0  // a rendering's list of comments
        var commentListWidestBelow = 36.0
        var commentListWidthBeside = 24.0
        var commentListRowPadding = 0.6
        var commentListWordsGap = 0.75
        var commentListParagraphSpacing = 0.4
        var pinGradient = 0.24
        var pinBottomShade = 0.1
        var pinRimWidth = 1.25
        var pinShadowRadius = 5.25
        var pinShadowOffset = 4.5
        var pinShadowOpacity = 0.35
        var pinLogoSize = 0.5            // an agent's logo on its pin, a share of the pin's size
        var pinAnswerSize = 0.4          // the dot on a pin an agent answered
        var pinOneColourLogoSize = 1.0   // a one-colour logo on its white circle, the avatar and the answer dot, a share of the circle
        var pinResolvedColor = "#8e8e93" // every resolved pin, macOS's system grey
        var pinPopoverWidth = 340.0      // screen pt
        var pinPopoverInset = 12.0
        var pinPopoverSpacing = 12.0
        var pinPopoverArrow = 11.0       // how far its arrow reaches; its foot is as wide as a system popover's for that
        var pinPopoverCorner = 22.0
        var pinPopoverOpenDuration = 0.2 // seconds it takes to open or close; half of it to go before it changes sides
        var pinPopoverOpenFrom = 0.96    // the share of its size it opens from, about its arrow's tip
        var pinListImageSize = 18.0
        var pinListTitleWidth = 320.0
        var pinPostSize = 24.0
        var pinFieldPadding = 3.0        // round the post button inside the popover's field
        var pinPopoverDuration = 0.3     // seconds a change inside the popover takes to settle
        var pinComposerLines = 6.0       // the lines a comment's field grows to before it scrolls
        var pinFieldGrowDuration = 0.28  // seconds the field's growth eases out over; on whole points a line's last point lands at about 0.6 of it
        var pinFieldGrowEase = 4.0       // how the field's growth eases out: 1 is linear, higher starts faster and slows more
        var pinDeleteSize = 16.0         // a comment's trash button in the popover, and its ✓
        var pinButtonSymbolSize = 1.0    // the trash's and the ✓'s symbol, a share of that button
        var pinButtonRestOpacity = 0.0   // the trash and an open pin's ✓ while the pointer and the focus are elsewhere
        var pinPostSymbolSize = 1.0      // the post button's symbol, a share of the button
        var pinFieldTextInset = 0.85     // where the field's words start, a share of the capsule's round end
        var pinAvatarSize = 17.0         // the writer's avatar on a comment's top line, in the popover and the hover card
        var pinNameGap = 8.0             // after the avatar on that line
        var pinTimeGap = 4.0             // after the name, before the time
        var pinWordsGap = 4.0            // between the name and the comment's words
        var pinNoteGap = 6.0             // between a comment's words and its delivery's note
        var pinAvatarLetterSize = 0.52   // an initial or a letter on an avatar, a share of the avatar
        // The text styles of the popover and the hover card: the names of macOS's text styles, which follow the system's text size
        var pinNameTextStyle = "subheadline"     // a writer's name in the popover
        var pinNameWeight = 600.0                // and its weight, 100 to 900
        var pinWordsTextStyle = "body"           // a comment's words, the field, and the hover card's message
        var pinTagWeight = 600.0                 // a tag's weight in a comment's words and the field, 100 to 900
        var pinTagDarkLift = 0.4                 // how far a tag's accent colour is blended toward white in Dark Mode, 0 to 1
        var pinTagGlow = 1.0                     // the glow behind a posted comment's tag, a share of its full strength
        var pinTagLightStrength = 0.6            // how far the light moves a tag's colour while the agent works on its comment, 0 to 1
        var pinTagLightSpeed = 1.7               // how fast that light moves through the tag
        var pinTagOfferOpacity = 0.7             // the rest of an agent's name an @ offers in the field, a share of the tag's colour
        var pinDetailTextStyle = "subheadline"   // the time, a delivery's status and note, "Resolved by …", "Claude is working", the hover card's reply count
        var pinDetailOpacity = 0.9       // the small text's opacity, a share of macOS's secondary label colour's
        var pinHoverWidth = 272.0        // the card a pin opens under the pointer
        var pinHoverDuration = 0.2       // seconds it takes to open
        var pinHoverFrom = 0.96          // the share of its size the card opens from, about the teardrop's tip
        var pinHoverWait = 0.15          // seconds the pointer rests on a pin before its card opens
        var pinHoverRowGap = 8.0         // between its message and its reply count
        var pinHoverPastRim = 1.0        // how far the card reaches past the teardrop's rim, so the rim's soft edge stays under it
        var pinHoverShadowOpacity = 0.21
        var pinHoverShadowRadius = 8.0
        var pinHoverShadowOffset = 0.0   // down
        var pinLight = 1.0               // how much light the glass of a marker gives off
        var pinBend = 1.0                // how much that glass bends the screenshot at its edge, in the editor
        var pinElevation = 5.0           // how high a marker at rest is, pt: its shadow falls that much farther from it
        var pinShadowSoftness = 1.0      // how soft that shadow is
        var pinShadowStrength = 1.0      // and how dark
        var pinGelDeepMargin = 0.25      // how far past the line between dark and light content, as a share of contrast ratio, an edge or a ring changes in the editor
        var pinGelOutline = 4.5          // an area's outline, screen pt
        var pinGelHandle = 12.0          // the gel square on each corner of a selected area pin's area, screen pt
        var pinGelHandleCore = 5.0       // the white square in its middle, screen pt
        var pinGelHandleRounding = 0.5   // the rounding of the square and its core, a share of its side
        var pinGelHandleCoreShadow = 0.35 // the shadow that lifts the core off the gel, 0 to 1
        var pinGelHandleCoreShadowRadius = 0.75 // that shadow's blur, screen pt
        var pinGelHandleCoreColor = "#ffffff"
        var pinGelRing = 2.5             // the gel ring round a selected pin, screen pt
        var pinGelRingGap = 2.0          // between the ring and the pin, screen pt
        var pinGelRingColor = "#ffffff"  // the ring, wherever this has 3:1 against the content
        var pinGelRingDeepColor = "#3a3a3c" // and elsewhere, a graphite, on agents' and resolved pins
        var pinGelRim = 2.0              // the rim of a pin's hover card, screen pt
        var pinGelFaceShadow = 0.4       // the shadow under a gel pin's number or logo
        var pinGelFaceShadowRadius = 1.5 // its blur, screen pt
        // Marks (`MarkStyle`, `TextStyle`)
        var personColor = "#e03131"      // a person's marks, as #rrggbb
        var agentColor = "#364fc7"       // every agent's marks
        var edgeColor = "#ffffff"        // the edge around every mark
        var noteTextColor = "#ffffff"    // the words on a note's tag
        var strokeWidth = 3.5            // pt of the drawing
        var edgeWidth = 1.5              // pt, outside a stroke on both sides and around a note's tag
        var shadowOpacity = 1.0          // multiplies the marks' shadows' darkness; 0 turns them off
        var textFont = "rounded"         // a person's notes: rounded, monospaced, serif, default, or an installed font family
        var agentTextFont = "monospaced" // an agent's notes
        var textWeight = 600.0           // 100 Ultralight to 900 Black, as the nearest of the font's weights
        var agentTextWeight = 600.0
        var agentTextSize = 1.33         // an agent's note, as a percentage of the image's width
        var textLineHeight = 1.32        // a multiple of the text's size
        var notePaddingTop = 0.42        // the tag around a note's words, in multiples of the text's size
        var notePaddingBottom = 0.47
        var notePaddingSide = 0.8
        var noteMaxWidth = 18.0          // a note without a wrap width wraps at this many times its size
        var badgeInset = 0.35            // an agent's badge from its tag's left edge, in multiples of the text's size
        var badgeOverlap = 0.2           // and how far it overlaps the tag's top edge
        var arrowheadLength = 4.5        // multiples of the stroke width
        var arrowheadWidth = 4.0
        var markScalePower = 0.5         // how marks shrink on a screenshot smaller than the screen: 0 never, 1 in step with its size
        var smallestNoteText = 16.0      // px a new note's text never falls below, as a reader that resizes the image sees it
        // Stitch
        var stitchLongSide = 4096.0      // a composition longer than this is scaled down to it
    }
}
