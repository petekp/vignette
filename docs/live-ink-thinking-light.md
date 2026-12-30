# The thinking light

Part of live ink (`docs/live-ink.md`). The code is `LivePinLight.swift` (the light in a pin), `LivePinTide.swift` (how strong that is, and where),
`LiveThinkingLight.swift` (the band and the sheen), `LiveRimLight.swift` (the rim) and
`LiveMarksLayer.think` in `LiveMarksLayer+Finish.swift`, which starts and stops them.

While an ask waits, for the responder or for its turn, the pins and the note it is about carry the
thinking light: a slow tide of light goes round the rim of each pin, and a sheen crosses the note once every 1.15 s.

The tide is three waves added together (`LivePinTide`). They fit the rim once, twice and three times, so it has no
seam. The first goes round in `ui.thinkingPinLap` seconds, the second is slower and the third quicker. Their speeds and brightness
drift by `ui.thinkingPinUnevenness`, on periods that never line up, so no two laps are alike and there is no moment where it starts
over. The whole rim stays faintly lit. The tide is a function of the time since thinking began, so a pin drawn by a
flight, a fold or the demo shows the light Core Animation plays elsewhere.

While the tide shows, the pin's own rim is dark (`PinGel.Shape.Light.works`). The light is two more drawings of
the pin, each the rim's light alone (`GlassLook.onlyLight`), over the glass and under the number. Each shows through a
small picture as its mask. Core Animation plays the masks in pieces of 4 s (`LivePinTide.piece`), whose pictures a background thread makes once
for every pin. The main thread adds the next piece a whole piece ahead, and does nothing in between. One drawing is blue and shows the faint light, and the other is white and
shows the strong, since a mask alone would dim the blue to grey.

A pin that moves is drawn again at each refresh, so in a flight and in the demo its own gel draws the light with it (`PinGel.Tide`,
`gelPieceTide` in `InkGelPieces.metal`), from the same strengths (`SentPinsLayer.hold`). Two more drawings and new masks at each step left a landing of many pins too little of a refresh.

Where ink is drawn, as in the Live Ink tab's masthead, a band of light runs along the ink. It is brightest and
widest at its middle and fades towards its ends, in a glow. On gel ink its width is a share of the
gel's width (`ui.inkGelWidth`). On an arrow it runs from tail to head and rests off the head before the next pass, so it
points the way the arrow does.

On a loop, a circle or a box, the band laps once a beat with no rest, and crosses the point where
the hand began and ended with no cut. A hand's loop overshoots its start or stops short of it, and
live ink draws a loop past its start, so the band's path is cut to one turn where the line comes
back nearest its start, and closed. That turn is laid twice end to end, and the band runs from the
first turn into the second, so its jump back at each beat lands where it already is. A band is at
most half its loop long, so a small loop still shows where the band is.

Every light counts from one start, so marks that began waiting at different moments move together.
The light fades in and out over 0.2 s. With motion off a pin's light stands still, brightest on the upper left of its rim, and
the ink brightens and holds at 35% of the light's brightness.

A popover waiting on an answer, the sent note and then its conversation, carries the light round
its rim (`RimLight`): a soft light that leaves from under the arrow and goes round clockwise once
every two beats, seen through a thin ring at the body's edge and a fainter, wider one for its glow.
It is white on a dark popover and the ink's light colour (`ui.inkGelLight`) on a light one, where
white would not show. It counts from the same start, so the note and the conversation that
takes its place show the light at the same point. With motion off the whole rim glows at 35% of its
brightness and holds.

The brightness of a pin's light, the band's brightness, length, width and glow, and the rim's
brightness, are the tweak panel's Live ink "Thinking light" rows (`ui.thinkingPinBrightness`, `thinkingPinLap`, `thinkingPinUnevenness`, `thinkingBrightness`, `thinkingLength`, `thinkingWidth`,
`thinkingGlow`, `thinkingRimBrightness`).
