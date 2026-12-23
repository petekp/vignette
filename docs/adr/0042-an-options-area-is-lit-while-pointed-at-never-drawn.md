# An option's area is lit while pointed at, and never drawn

Status: accepted, 2026-12-23. Amends ADR 0040.

A question often asks about parts of one picture: three looks stacked in one screenshot, or two
button styles side by side. The person has to match each option's words to its part of the
picture by eye. Marks could point at the parts, but a mark is part of the drawing. It would be in
the picture the person sends back, and it covers what the person is judging.

## What happens

An option may carry `"area": {"x", "y", "w", "h"}`, fractions of the picture from its top left.
While the person points at the option in the rail, or stages it with a key, the rest of the picture
dims and the area stays lit. Nothing is drawn on the picture otherwise. The light is a layer over
the picture, never a mark: it is not in the drawing file, not in the rendered picture, and not in
Send's line. The picture takes no clicks for options. Picking stays in the rail and on the keys.

The field is optional. A card stored before it opens as before, and an option without one lights
only its linked marks, or nothing.

## What was weighed

- Labels on the picture, a badge per option at its part. Pete picked the light instead on
  2026-12-23: labels sit on what the person is judging, and the rail's own labels already name
  each option.
- Crops of each part inside the option cards. They make the rail tall and show the parts small,
  beside the full picture that already shows them.
- Options laid out under the picture. They take the picture's height on a short screen.
- Picking by a click on the area. A click on the picture draws or pins, and an area under a click
  would take that away.
