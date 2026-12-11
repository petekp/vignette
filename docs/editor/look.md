# The drawing editor: Look

Part of [the drawing editor](../editor.md), which lists its parts.

## 2. Look

Most numbers below are defaults. The tweaks panel's Editor, Marks and Notes sections change them.

| What | How it looks |
|---|---|
| Stroke | 3.5 pt, centred on the outline, with round caps and joins, inside a 1.5 pt white edge on each side. The edge casts the tag's shadows, as a 17 pt note's tag would. |
| Rectangle | A closed path with sharp corners |
| Ellipse | Inscribed in its frame |
| Arrow body | A straight line, a circular arc through both ends and the bend point, or a freehand arrow's smooth curve through its `via` points |
| Arrowhead | A filled triangle at the tip, 4.5 stroke widths long and 4 wide, per [Decision 18](decisions.md). A short arrow gets a smaller head, at most half the body's length. |
| Text | SF Pro Rounded Semibold at 17 pt, left-aligned, on a tag. The line height is 1.32 times the size. An agent's text is SF Mono Semibold. |
| Tag | Filled with the mark's colour, inside a 1.5 pt white edge, with padding of 0.42 em above, 0.47 em below and 0.8 em at the sides. Its corners are half the height of a one-line tag, so one line is a pill. The edge casts two faint shadows. |
| Words on a tag | White |
| Tag width | As wide as its longest line. A text without a wrap width wraps at 18 em, or at the image's edge less 2% if that is closer. Lines are balanced: the tag takes the narrowest width that keeps the same number of lines. While typing, lines wrap without balancing, so words do not jump from line to line under the caret. When typing ends, the tag springs to its balanced size over `ui.noteSettleDuration` while the words cross-fade to their new lines. |
| Agent's badge | A white capsule on the top edge of an agent's tag, 0.35 em from its left, with the agent's logo and name. It rises above the tag and overlaps its edge by 0.2 em, so the tag keeps a person's note's padding. A name longer than 10 em is cut short with an ellipsis. The tag is at least as wide as the badge. The badge's shadow is lighter than the tag's. |
| Selection outline | A 1.5 screen pt line in `#3182ed` over a light edge, so it shows on blue and dark screenshots. The two together are `ui.selectionOutlineWidth` wide, 3.5 screen pt by default. It runs outside the mark's ink, so the mark's colour shows. The frame around several selected marks uses the same line. |
| Hover | The selection outline at half opacity, so the two can be told apart |
| Resize handles | 8 screen pt squares with a near-black fill and a 1.5 screen pt blue stroke, at the four corners of the selection outline |
| Arrow dots | Circles of radius 4 screen pt, white fill, 1.5 screen pt blue stroke. A hovered dot gets a 12 screen pt halo, blue at 20% opacity. |
| Brush | A rectangle with a 1 screen pt stroke, grey at 25% opacity, over a grey fill at 10%. The same rectangle shows the width a Text tool drag sets. |
| Caret while typing | The colour of the words on the tag |
| Selected text while typing | Blue background, white letters |
| Cursors | The system's, except the Comment tool's, which is the crosshair with a small pin in the person's colour up and to its right: a crosshair while drawing, the arrow in Select, the I-beam where a click types, resize cursors on handles, an open hand on arrow dots, a closed hand while moving. On macOS 14, which has no diagonal resize cursor, a corner handle shows the crosshair. |
| Behind the image | `#1a1a1a`, so a screenshot's transparent pixels are never see-through: in the editor, on a card and in flight |

Marks and text scale with the zoom. Handles, selection and hover outlines, dots, the brush and hit
areas stay the same size on screen. Each step of a zoom moves both in the same frame.
