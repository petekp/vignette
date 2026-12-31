import Foundation

extension UITweaks {
    /// Live ink's tweaks: the pointer, the answers, the thinking light, the person's ink and an
    /// agent's marks on the live screen (`TweakCatalog+LiveInk.swift`).
    struct LiveInk: Decodable, Equatable {
        var liveInkFieldDelay = 0.25     // how long the chord is held before the pointer is the Comment cursor, unless a press comes sooner
        // The note that opens on the first word heard, before any ink: how far it keeps from the pointer,
        // in points from the pointer to the note's arrow
        var liveInkNoteClearance = 40.0
        // The veil that dims the display round the boxes the person draws
        var liveInkVeilLight = 0.2       // 0 to 1: how dark it is over a light page
        var liveInkVeilDark = 0.42       // over a dark page
        var liveInkVeilFade = 0.4        // how long it takes to come in
        var liveInkVeilLift = 0.5        // how long it takes to go once the person writes
        // Live ink's answers
        var liveInkDrawOn = 0.5          // how long an answer's mark takes to draw itself on
        var liveInkHideFade = 0.12       // a mark fading out as its window minimises or shrinks past it, or as it is set aside
        var liveInkShowFade = 0.22       // a mark fading back in once its window is back or has grown over it
        var liveInkTextSize = 15.0       // an answer's note, in points of the screen
        var liveInkTextWidth = 320.0     // the widest an answer's note wraps at, in points
        // How the pins of a sent comment fly to its card (`SentPinsLeaving`)
        var sentPinSpeed = 3.0            // how many times its even speed one leaves at; it slows down from there
        var sentPinCircles = 0.5          // the share of the comments left near their card whose first pin goes round it
        var sentPinCirclesWithin = 320.0  // how near the card those are, in points of the screen
        var sentPinCircle = 0.0           // 0 round the card's corner, 1 behind the whole card, 2 twice round the corner
        // How the first pin of a sent comment lands on its card (`SentPinsLanding`)
        var sentPinPull = 14.0            // how fast the spring that lands it pulls, in radians a second
        var sentPinBounce = 0.18          // 0 to 0.9: how far it goes past its place before it is still
        var sentPinReach = 2.05           // how many times as fast its tip's spring pulls
        var sentPinWeight = 0.1           // how much it weighs beside the card, which takes that share of its speed
        var sentPinLightLead = 0.13       // seconds before its tip touches the card that the thinking light starts in it
        // The thinking light while an ask waits for its answer (`LiveMarksLayer.think`, `LivePinLight`, `RimLight`)
        var thinkingPinBrightness = 1.0   // 0 to 1: the light that goes round inside a pin (`LivePinTide`)
        var thinkingPinLap = 2.4          // how many seconds its brightest patch takes to go round
        var thinkingPinUnevenness = 0.8   // 0 to 1: how far its speed and brightness drift
        var thinkingBrightness = 0.45     // 0 to 1: the band of light that runs along the ink
        var thinkingLength = 110.0        // the band's length along the line, in points
        var thinkingWidth = 1.1           // the band's width at its middle, as a share of the line's
        var thinkingGlow = 12.0           // how far the band's glow reaches round the line, in points
        var thinkingRimBrightness = 0.45  // 0 to 1: the light that runs round a popover's rim
        // The gel of live ink's lines: how far each knob turns it from `GelLook.unturned` (`GelKnob`), -1 to 1.
        var gelPlump = 0.3
        var gelSoft = 0.0
        var gelDeep = -0.05
        var gelWet = 0.05
        var gelAlive = -0.4
        var gelQuiet = 1.0
        // The person's live ink (`InkGel`).
        var inkGelLight = "#0085ff"      // its colour
        var inkGelDeep = "#051a91"       // the deep blue it turns toward over light content
        var inkGelColourFade = 0.5       // seconds a stroke or a pin's edge takes to fade to a new colour when what is behind it changes
        var inkGelWidth = 8.0            // the line's width, in points of the screen
        var inkGelMotion = 1.0           // 0 to 3: how fast the currents drift; 0 holds them still
        // The person's live ink as the hand draws it (`InkHand.Feel`). Widths are multiples of `inkGelWidth`.
        var inkHandWidth = 0.9           // the width where the hand moves at its average speed
        var inkHandSpeed = 0.42          // how much each multiple of the average speed narrows it
        var inkHandThinnest = 0.72
        var inkHandWidest = 1.4
        var inkHandSpeedMemory = 48.0    // pointer events the average speed is taken over
        var inkHandWidthSmoothing = 6.0  // points either side that a width is averaged with
        var inkHandStartTaper = 14.0     // points the line narrows over where the pen lands
        var inkHandStartWidth = 0.38     // its width where the pen lands, a share of the full width
        var inkHandEndTaper = 26.0       // points a loop narrows over where the pen lifts
        var inkHandEndWidth = 0.3
        var inkSettle = 0.3              // seconds of the spring a drawn loop or arrow settles onto its shape on
        var inkSettleBounce = 0.25       // 0 to 0.9: how far it swings past its shape before it is still
        var inkSettleStagger = 0.08      // seconds after the line's end lets go that its start does
        // An agent's marks on the live screen, drawn as light (`LightMarkLayer`)
        var lightGlow = 3.0              // the tight glow's reach, in points, over a dark window
        var lightGlowWide = 9.0          // the wide glow's
        var lightGlowStrength = 1.0      // multiplies the glows once the mark has settled
        var lightGlowDrawing = 1.0       // multiplies the glows while the mark draws itself on
        var lightCoreWhite = 0.75        // how white the core's middle is over a dark window
        var lightGlintLength = 26.0      // points of the glint that runs at the head as a mark draws on
        var lightGlintFade = 0.15        // seconds the glint takes to go once the mark is drawn
        var lightOverLight = 1.0         // multiplies the glows over a light window, where they tint it
    }
}
