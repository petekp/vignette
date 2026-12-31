import Foundation

extension TweakCatalog {
    static let liveInkSections: [TweakSection] = [
        TweakSection("Live ink gel", lab: .annotationStudio, inkSamples: true, [
            TweakGroup("Moonrise", GelKnob.allCases.map(\.tweak),
                       caption: { _ in "What a line of live ink is made of. Comment pins and their areas' outlines are glass, under Comments. Moonrise is every knob where it ships. " + GelKnob.allCases.map { "\($0.name) runs from \($0.ends.low.lowercased()) to \($0.ends.high.lowercased())." }.joined(separator: " ") }),
            TweakGroup("Colour and light", [
                .colour("inkGelLight", "Blue", \.inkGelLight),
                .colour("inkGelDeep", "Deep blue", \.inkGelDeep),
                .number("inkGelColourFade", "Edge fade", \.inkGelColourFade, 0...2, step: 0.05, unit: "s", safe: 0...10),
                .number("inkGelWidth", "Width", \.inkGelWidth, 1...12, step: 0.25, unit: "pt", safe: 0.5...30),
                .number("inkGelMotion", "Drift speed", \.inkGelMotion, 0...3, step: 0.05, safe: 0...3),
            ], caption: { _ in "Your live ink and your comment pins are the blue, and turn some of the way to the deep blue over light windows. A line's edge is lit over dark windows and dark over light ones. A stroke that crosses both takes one edge for its whole length. Vignette reads what is behind the ink when you start inking and after an answer is drawn. When that changes the edge, it fades over Edge fade, and so does a comment pin's. The light stands still, above and a little to the left. Alive turned far up gives a line slow currents, and drift speed is how fast they move. At 0 they stand still too." }),
        ]),
        TweakSection("Live ink hand", inkSamples: true, [
            TweakGroup("Width from speed", [
                .number("inkHandWidth", "At average speed", \.inkHandWidth, 0.3...1.5, step: 0.01, safe: 0.05...5),
                .number("inkHandSpeed", "Speed effect", \.inkHandSpeed, 0...1, step: 0.01, safe: 0...3),
                .number("inkHandThinnest", "Thinnest", \.inkHandThinnest, 0.2...1, step: 0.01, safe: 0.05...5),
                .number("inkHandWidest", "Widest", \.inkHandWidest, 1...3, step: 0.05, safe: 0.05...5),
                .number("inkHandSpeedMemory", "Speed memory", \.inkHandSpeedMemory, 4...200, unit: "events", safe: 1...1000),
                .number("inkHandWidthSmoothing", "Width smoothing", \.inkHandWidthSmoothing, 0...20, unit: "points", safe: 0...50),
            ], caption: { _ in "A line is wider where the hand slows and thinner where it hurries. At average speed it is the first width; Speed effect is how much each multiple of the average speed narrows it, between Thinnest and Widest. Widths are multiples of the gel's width. The average is over the last Speed memory pointer events, about 120 a second, and each width is averaged with the Width smoothing points either side, 2 pt apart." }),
            TweakGroup("Tapers", [
                .number("inkHandStartTaper", "Start taper", \.inkHandStartTaper, 0...60, unit: "pt", safe: 0...500),
                .number("inkHandStartWidth", "Start width", \.inkHandStartWidth, 0...1, step: 0.01, safe: 0...1),
                .number("inkHandEndTaper", "End taper", \.inkHandEndTaper, 0...80, unit: "pt", safe: 0...500),
                .number("inkHandEndWidth", "End width", \.inkHandEndWidth, 0...1, step: 0.01, safe: 0...1),
                .number("inkSettle", "Settle onto shape", \.inkSettle, 0...1.5, step: 0.05, unit: "s", safe: 0...10),
                .number("inkSettleBounce", "Settle bounce", \.inkSettleBounce, 0...0.8, step: 0.01, safe: 0...0.9),
                .number("inkSettleStagger", "Settle stagger", \.inkSettleStagger, 0...0.4, step: 0.01, unit: "s", safe: 0...2),
            ], caption: { _ in "The line narrows over its first Start taper points to Start width of its width, and a loop over its last End taper points. When the pen lifts, a loop or an arrow springs from where the hand drew it onto its shape. Settle onto shape is the spring's length and Settle bounce how far it swings past the shape. The line's end lets go first, and its start Settle stagger later." }),
        ]),
        TweakSection("Answer light", inkSamples: true, [
            TweakGroup("Glow", [
                .number("lightGlow", "Tight glow reach", \.lightGlow, 0...20, step: 0.5, unit: "pt", safe: 0...100),
                .number("lightGlowWide", "Wide glow reach", \.lightGlowWide, 0...40, step: 0.5, unit: "pt", safe: 0...200),
                .number("lightGlowStrength", "Glow", \.lightGlowStrength, 0...2, step: 0.05, safe: 0...3),
                .number("lightGlowDrawing", "Glow while drawing", \.lightGlowDrawing, 0...2, step: 0.05, safe: 0...3),
                .number("lightOverLight", "Over light windows", \.lightOverLight, 0...3, step: 0.05, safe: 0...5),
                .number("lightCoreWhite", "White middle", \.lightCoreWhite, 0...1, step: 0.05, safe: 0...1),
            ], caption: { _ in "An agent's marks are light: a core whose middle is White middle of the way to white, in a tight glow and a wide one. Glow while drawing is their strength as the mark draws itself on, and Glow once it settles. Over a light window the glows can only tint it, so Over light windows sets their strength there." }),
            TweakGroup("Glint", [
                .number("lightGlintLength", "Glint length", \.lightGlintLength, 0...120, unit: "pt", safe: 0...500),
                .number("lightGlintFade", "Glint fade", \.lightGlintFade, 0...1, step: 0.05, unit: "s", safe: 0...5),
            ], caption: { _ in "A bright piece of the line runs at the mark's head as it draws itself on, and fades over Glint fade once it is drawn." }),
        ]),
        TweakSection("Live ink", lab: .annotationStudio, [
            TweakGroup(nil, [
                .number("liveInkDrawOn", "Answer draw-on", \.liveInkDrawOn, 0...2, step: 0.05, unit: "s", safe: 0...60),
                .number("liveInkTextSize", "Answer text size", \.liveInkTextSize, 8...32, unit: "pt", safe: 4...200),
                .number("liveInkTextWidth", "Answer text width", \.liveInkTextWidth, 120...800, step: 10, unit: "pt", safe: 40...2000),
                .number("liveInkHideFade", "Hide fade", \.liveInkHideFade, 0...1, step: 0.01, unit: "s", safe: 0...10),
                .number("liveInkShowFade", "Show fade", \.liveInkShowFade, 0...1, step: 0.01, unit: "s", safe: 0...10),
            ], caption: { _ in "A window's marks fade out as it minimises or shrinks past them, and fade back in when they can show again." }),
            TweakGroup("Dim round a comment", [
                .number("liveInkVeilLight", "Over light pages", \.liveInkVeilLight, 0...0.8, step: 0.01, safe: 0...1),
                .number("liveInkVeilDark", "Over dark pages", \.liveInkVeilDark, 0...0.8, step: 0.01, safe: 0...1),
                .number("liveInkVeilFade", "Fade in", \.liveInkVeilFade, 0...1.5, step: 0.05, unit: "s", safe: 0...10),
                .number("liveInkVeilLift", "Fade out", \.liveInkVeilLift, 0...1.5, step: 0.05, unit: "s", safe: 0...10),
            ], caption: { _ in "Placing a comment dims the rest of the display until you write in it. The first two are how dark it gets." }),
            TweakGroup("Flight to the card", [
                .number("sentPinSpeed", "Speed at the start", \.sentPinSpeed, 1.5...5, step: 0.1, safe: 1...8),
                .number("sentPinCircles", "Go round the card", \.sentPinCircles, 0...1, step: 0.05, safe: 0...1),
                .number("sentPinCirclesWithin", "Go round within", \.sentPinCirclesWithin, 0...600, step: 10, unit: "pt", safe: 0...4000),
                .number("sentPinCircle", "Way round", \.sentPinCircle, 0...2, step: 1, safe: 0...2),
            ], caption: { _ in "A sent comment's pin is fastest as it leaves and slows down all the way to its card. Speed at the start is how many times its even speed that is. Some comments left near the card go behind it and round before they land: Go round the card is the share that do, and Go round within is how near they are." }),
            TweakGroup("Landing on the card", [
                .number("sentPinPull", "Pull", \.sentPinPull, 8...30, step: 0.5, safe: 2...60),
                .number("sentPinBounce", "Bounce", \.sentPinBounce, 0...0.8, step: 0.01, safe: 0...0.9),
                .number("sentPinReach", "Tip's reach", \.sentPinReach, 1...4, step: 0.05, safe: 1...10),
                .number("sentPinWeight", "Weight", \.sentPinWeight, 0...0.4, step: 0.005, safe: 0...1),
                .number("sentPinLightLead", "Light before touch", \.sentPinLightLead, 0...0.3, step: 0.01, unit: "s", safe: 0...1),
            ], caption: { _ in "A sent comment's pin springs onto its card's corner. A stronger Pull lands it sooner, and Bounce is how far it goes past its place. Its tip gets there first: Tip's reach is how many times as strong the tip's own pull is. Weight is how hard it pushes the card. The thinking light starts in it that long before the tip touches." }),
            TweakGroup("Thinking light", [
                .number("thinkingPinBrightness", "Pin brightness", \.thinkingPinBrightness, 0...1, step: 0.05, safe: 0...1),
                .number("thinkingPinLap", "Pin lap", \.thinkingPinLap, 1...8, step: 0.1, unit: "s", safe: 0.2...60),
                .number("thinkingPinUnevenness", "Pin unevenness", \.thinkingPinUnevenness, 0...1, step: 0.05, safe: 0...1),
                .number("thinkingBrightness", "Band brightness", \.thinkingBrightness, 0...1, step: 0.05, safe: 0...1),
                .number("thinkingLength", "Band length", \.thinkingLength, 10...240, unit: "pt", safe: 1...2000),
                .number("thinkingWidth", "Band width", \.thinkingWidth, 0.1...2, step: 0.05, safe: 0.01...5),
                .number("thinkingGlow", "Band glow reach", \.thinkingGlow, 0...24, step: 0.5, unit: "pt", safe: 0...100),
                .number("thinkingRimBrightness", "Rim brightness", \.thinkingRimBrightness, 0...1, step: 0.05, safe: 0...1),
            ], caption: { _ in "While an ask waits for its answer, brighter patches of light move round the rim of its pins, a band of light runs along its ink, and a light runs round the rim of its popover. Pin lap is how long the brightest patch takes to go round, and Pin unevenness is how far the patches speed up, slow down and swell. The band is brightest at its middle and fades towards its ends. Band width is a share of the line's width." }),
        ]),
        TweakSection("Pointer", [
            TweakGroup("Comment cursor", [
                .number("liveInkFieldDelay", "Delay", \.liveInkFieldDelay, 0...1, step: 0.05, unit: "s", safe: 0...60),
            ], caption: { _ in "While Control and Option are held, the pointer is the Comment cursor. It waits for the delay, or for a press, so the chord on its way to a shortcut does not change it." }),
            TweakGroup("Note before a pin", [
                .number("liveInkNoteClearance", "Distance", \.liveInkNoteClearance, 0...160, unit: "pt", safe: 0...1000),
            ], caption: { _ in "With speech on, the note opens on the first word you say, before you place a pin, this far from the pointer. It moves away when the pointer comes near, and moves to your pin once you place one." }),
        ]),
    ]
}
