import Foundation

extension UITweaks {
    /// Live ink's tweaks: the pointer field, the answers, the thinking light, the person's ink and an
    /// agent's marks on the live screen (`TweakCatalog+LiveInk.swift`).
    struct LiveInk: Decodable, Equatable {
        // The pointer field, which says the screen is taking ink while the chord is held: the ring round
        // the pointer.
        var liveInkFieldDelay = 0.25     // how long the chord is held before it shows, unless a press shows it sooner
        var liveInkFieldFade = 0.5       // how long it fades in and out, and the ring grows in
        var liveInkFieldOpacity = 1.0
        // The ring: a soft pool of light in the ink colour round the pointer, clear in the middle so what
        // the pointer is on still reads.
        var liveInkFieldSize = 23.0      // the ring's radius in points; 0 turns it off
        var liveInkFieldGlow = 1.0       // 0 to 1: the ink-coloured light on and round the ring
        var liveInkFieldFollow = 0.04    // how long the ring takes to catch up with the pointer; 0 holds it on it
        var liveInkFieldStretch = 0.6    // 0 to 1: how far the ring stretches along the way the pointer moves
        var liveInkFieldClear = 0.4      // how much of the lamp's middle is left alone
        var liveInkFieldSpread = 1.7     // Lamp: how far its light reaches, in ring sizes
        // Lamp's life: how its pool of light moves on its own
        var liveInkLampBreath = 0.15     // 0 to 0.5: how far its size and light rise and fall
        var liveInkLampBreathSeconds = 3.5 // how long one breath takes
        var liveInkLampEnergy = 0.6      // 0 to 1.5: how much brighter and wider it grows while the pointer moves fast
        var liveInkLampDrift = 0.3       // 0 to 1: light drifting slowly round inside the pool
        var liveInkLampVoice = 0.8       // 0 to 1.5: how much brighter and wider it grows with the voice while live ink listens
        // The note that opens on the first word heard, before any ink: how far it keeps from the pointer,
        // in points from the middle of the pointer's ring to the note's arrow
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
        // The thinking light while an ask waits for its answer (`LiveMarksLayer.think`, `LivePinLight`, `RimLight`)
        var thinkingPinBrightness = 1.0   // 0 to 1: the light that goes round inside a pin
        var thinkingBrightness = 0.45     // 0 to 1: the band of light that runs along the ink
        var thinkingLength = 110.0        // the band's length along the line, in points
        var thinkingWidth = 1.1           // the band's width at its middle, as a share of the line's
        var thinkingGlow = 12.0           // how far the band's glow reaches round the line, in points
        var thinkingRimBrightness = 0.45  // 0 to 1: the light that runs round a popover's rim
        // The gel of live ink and of pins: how far each knob turns it from `GelLook.unturned` (`GelKnob`), -1 to 1.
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
        var inkGelMotion = 1.0           // 0 to 3: how fast the light and the currents drift; 0 holds them still
        var inkGelLightLag = 0.5         // seconds the light takes to reach the pointer once it stops; 0 keeps it on the pointer
        var inkGelLightSway = 0.15       // 0 to 0.8: how far the light swings past the pointer
        var inkGelPointerLight = 1.0     // 0 to 1: how much of the light comes from the pointer rather than from one side
        var inkGelPointerHeight = 120.0  // how high over the screen the pointer's light hangs, in points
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
