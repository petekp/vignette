# Live ink's pins

A live pin is a person's numbered comment on the live screen, on a point or on an area. Nothing places
one yet: today the person's strokes are still ink (`docs/live-ink-inking.md`).

- A live pin is a `Mark` that carries a `LivePin`: its number and its place. The mark's rectangle is the area, or a point
  pin's teardrop. So a window moves it, fades it and hides it as it does any mark
  (`LiveWindows.translated`), and `LiveWindows.point(of:)` puts a point pin on the window under its tip. A
  mark never carries one into a drawing's file.
- Its teardrop faces the way a pin's does in the editor (`PinTeardrop.facing`), by the edges of the screen it was
  placed on. That is decided once. Decided again on each move, a teardrop would flip as its window is
  dragged past the screen's edge.
- Each pin has its own `LivePinLayer` in its mark's layer, so it fades, thinks and leaves alone. The
  teardrop is the editor's gel (`docs/rules/pin-gel.md`) and the area's outline is flat, in the gel's
  colour and with its white border (`docs/live-pin-cost-2026-12-23.md`). Two pins that overlap stay two
  teardrops: live ink makes no clusters.
- Its edge is chosen from the screen behind it (`InkBackdrop.brightness(around:reading:)`), as ink's
  colour is. It is chosen as the pin first shows, when the screen is read again, and when its window comes
  to rest (`LiveWindows.Tracked.moved`). Choosing it redraws the pin, so it is not chosen while a window
  moves.
- A pin placed blooms out of its tip as a new one does in the editor. One that moves from a screen's
  overlay to a window's does not bloom again.
- The thinking light laps the teardrop, not the area. When its ask is done, a flat green copy of the pin
  fades in over it, and both fade away.
