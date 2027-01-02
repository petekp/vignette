# Memory

- Memory is bounded where images are held. `Thumbnailer` keeps decoded images under `budgetBytes`,
  least recently used out first, and `FlightImages` lets go of its screen-size flight decodes
  whenever the stack hides. Every image that reaches a card, a flight or the editor is decoded before it gets there
  (`Thumbnailer`), in the colour space of the screen it will be shown on (`space:`, from
  `NSScreen.colorSpace`). Core Animation does any work left at the first commit that shows an
  image, on the main thread: it decodes an `NSImage(data:)`, and it converts an image in any other
  colour space. That conversion cost 21 ms for a 3024 by 1964 sRGB image, and 0.05 ms once
  `Thumbnailer.converted(_:to:)` had redrawn it. A capture from the same display is already in that
  space; an agent's push, a stitch or a capture from another display can be in another. Renderings and stitches read the file
  itself, so their output does not change. The editor shows the screenshot decoded no larger than
  the visible screen in device pixels, which is the same decode a flight asks for and is counted in
  the thumbnail cache's budget (both ask `Thumbnailer.screenPixels(on:)` and the screen's colour
  space); `editor.clear()` lets it and the marks' layers go when the annotator hides, and
  `removeCards` lets a card's marks go when it leaves the column. A card holds its own picture, out
  of the cache's reach, so a column longer than 100 cards and `recentCount` lets the pictures of
  cards far from the view go and takes them back as the view comes near (`CardPictures`). Only the newest
  `recentCount` cards decode into the cache (`ThumbnailController.cachesPicture`), so decodes past them
  never push out the newest cards' pictures. Text bitmaps are capped by their
  owner's plan (the `MarkLayers` rule in `docs/rules/editor-and-drawings.md`), and renderings run one at a time (`RenderingQueue`). A
  stitch decodes one piece at a time and draws at the capped output size.
- The glass of the editor's pins bends the screenshot from a texture of its own (`PinPicture`), 4 bytes a pixel and a third more
  for its smaller copies: about 32 MB for a 3024 by 1964 screenshot. It is made off the main thread, only when the picture has
  a pin, and the flight and the editor share one. The backdrop (`PinBackdrop`) and both gels
  (`PinGel`) hold it, so all of them let it go when the last pin goes or the annotator hides (`EditorPins.clear`). The
  marks take a second texture of at most 4,000,000 pixels, about 21 MB, for the part of the picture they cover.
- Live ink keeps its newest picture, and the last one that showed the place of each unsent pin the newest doesn't show
  (`waiting.pictures`, `docs/live-ink-pins.md`). Each is 4 bytes a pixel, about 20 MB for a 1400 by 900 pt window at 2x, and its
  PNG. Pins in one picture share it. It goes as its last pin is sent or deleted, or a newer picture shows that place.
- Every image decode honours the file's EXIF orientation flag, or the picture shows sideways. Decode with
  `CGImageSourceCreateThumbnailAtIndex` and `kCGImageSourceCreateThumbnailWithTransform: true`.
  `scripts/check-image-decodes.py`, run by `build.sh --test`, enforces it.
- A picture's brightness, which chooses a pin's edge, is worked out where the picture is decoded (`Thumbnailer.luminance`),
  because it reads every pixel. The editor and a flight share the value from the file's first decode. A second
  decode's differs slightly, and a pin near the point where the edges change would change edge with it.
