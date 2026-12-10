# A white border round the editor's pins, 2026-12-09

A pin's gel could match what is under it. Over mid-grey text, a blue band or a photo, its outline
fell to about 1.3:1 against the picture. Each pin shape in the editor now has a thin white border
outside it, `ui.pinGelBorder` wide. It first shipped at 1.25 pt and was thinned to 1 pt on 2026-12-10,
chosen by eye; the 1 pt column below is that width. The rule is in `docs/rules/pin-gel.md`.

## How it was measured

An offscreen harness compiled `Sources/InkGel.metal` and drew an area pin, its selected ring and
handles, and a teardrop without an area at 2x, over six pictures. Those were a recreation of
mid-grey text on a dark page, white, black, a white page with a saturated blue band, a photo and a
busy web page. It measured the WCAG contrast ratio between the picture as drawn and the clean
picture. For the outline it took the band that differs most at each 1 pt step along it: the rod's
middle, or a band just inside or outside it. The figure below is the 10th percentile of those
steps. For a teardrop it took a band through its body or just outside it. The harness is a scratch
tool and is not in the repo.

## What it showed

Outline, 10th percentile against the picture, with the share of steps at 3:1 or more:

| Picture | No border | 1 pt | 1.25 pt |
|---|---|---|---|
| Grey text | 1.63 (25%) | 2.41 (86%) | 2.71 (89%) |
| White | 5.87 (100%) | 5.87 (100%) | 5.87 (100%) |
| Black | 3.69 (100%) | 9.13 (100%) | 12.24 (100%) |
| Blue band | 1.32 (46%) | 2.15 (46%) | 2.66 (46%) |
| Photo | 1.30 (3%) | 1.62 (12%) | 1.63 (18%) |
| Busy page | 2.10 (86%) | 3.27 (91%) | 3.49 (93%) |

Each figure comes from one render, about 170 steps along one outline, with no interval. Taking the
band that differs most at each step raises every setting's figure alike, so the columns compare
fairly with each other, but the ratios are not what a person would measure on one line. At 1.25 pt
the outline's 10th percentile is still under 3:1 over the grey text, the blue band and the photo.

A teardrop without an area, over the grey text, measured 1.40 with no border, 2.64 at 1 pt and 3.21
at 1.25 pt. Of the two widths, only 1.25 pt takes it past 3:1, the WCAG minimum for a graphic, by a
small margin in one render. 1.25 pt also gives the higher outline figure of the two on every
picture the border changes. It is 2.5 px on a Retina screen and still reads as a thin line.

White on white adds nothing, and the gel's deep edge already stands out there. Over the photo's
light sky the white border stands out little, so the outline stays near 1.6 there.

A selected pin's ring sits `ui.pinGelRingGap` out from its teardrop. With a border on both, the
two borders filled the gap and the ring merged with the teardrop into one white shape. So a
selected pin's ring and teardrop have no border, and the ring stays its outline. A selected pin
therefore looks and measures as it did before. Its ring measured 3.75 over the grey text, 10.78
over black, 3.19 over the photo, 2.90 over the blue band, 2.52 over white and 2.05 over the busy
page.

The border adds one test and a few multiplies per pixel to the gel's light pass. Its cost was not
measured with this shader. In an earlier comparison, a border drawn by a copy of the shader added
about 9 µs to a 308 µs frame of the harness.
