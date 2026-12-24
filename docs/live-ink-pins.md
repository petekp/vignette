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
  teardrop and the area's outline are the editor's gel (`docs/rules/pin-gel.md`). Two pins that overlap
  stay two teardrops: live ink makes no clusters.
- The gel is kept in pieces (`PinGelPieces`). A Metal layer over a whole area took 100 MB for one of
  1500 x 1000 pt, nearly all of it empty. Only the band along the edge has a picture, cut into pieces that
  never overlap, each shown by a layer of its own. The shader works out a rounded box's field where the
  editor's gel reads it from a texture, and draws the same picture (`docs/live-pin-cost-2026-12-23.md`).
- A picture on show is never drawn into, and neither is one the window server still reads
  (`IOSurface.isInUse`). When none is free, the pieces stay where they show and the clock's next tick
  draws them.
- A drag that lengthens an area makes room for the longest one at once, so its later steps make no
  picture. That room goes 1 s after the area last changed, and the pictures not on show 1 s after the last
  drawing.
- Its edge is chosen from the screen behind it (`InkBackdrop.brightness(around:reading:)`), as ink's
  colour is. It is chosen as the pin first shows, when the screen is read again, and when its window comes
  to rest (`LiveWindows.Tracked.moved`). Choosing it redraws the pin, so it is not chosen while a window
  moves.
- A pin placed blooms out of its tip as a new one does in the editor. One that moves from a screen's
  overlay to a window's does not bloom again.
- The thinking light laps the teardrop, not the area. When its ask is done, a flat green copy of the pin
  fades in over it, and both fade away.
