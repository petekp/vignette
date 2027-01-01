# Glass

- Words on glass are light in dark appearance, and macOS draws its glass nearly white over a white page: a
  comment's words read at 1.6:1 there. `GlassShade` covers the glass with one near-black, under the words, as
  much as `ui.glassDark` says. At 0.85 words read at 7:1 or better and grey hints at 4.5:1 or better over a black page,
  a white one, a page of bright text and a photo.
- The placeholder of every field for a message or a comment is one colour of ours on every macOS
  (`MessageTextField.placeholderColor`), since the system's is about 2:1 on macOS 15. In the message field it reads at 5:1 or
  better over a white and a black page. In a comment it reads at 4.5:1 or better in dark appearance. In light it reads at
  5.2:1 or better over a white page and a photo, 4.4:1 over a page of bright text and 3.1:1 over a black one, where even
  full black reads at only 4.4 to 4.6:1.
- A new surface with words on glass takes the shade: `GlassShadeFill` in SwiftUI, `GlassShadeView` in AppKit, and
  `GlassShadeView.shade(popoverOf:)` or `PopoverShade` for a system popover. Never a number of its own.
- The shade of a system popover goes in the view round its content, which AppKit clips to the popover's outline, so
  the arrow and the edge darken with the body. A fill in the content leaves the arrow light. `NSPopover.hasFullSizeContent`
  reaches the arrow too, but shrinks the body by its margins.
- The toolbar and the decision rail cover their glass at least 0.72 and 0.8, whatever `ui.glassDark` is, since
  a picture's colour would show through a panel that wide.
- The session menu keeps `SessionMenuBacking`'s own cover: its names read at 9.6:1 and its times at 5:1 over a white page.
- Light appearance has no shade, but for a live comment without the keys, its reply and the menu bar intro. Its words
  are dark, so its weak page is a black one: without the cover a reply reads at about 2:1 there.
- macOS draws the glass of a window without the keys dark grey over a dark page. In light appearance a near-white covers
  a comment's glass as much as `GlassShade.lightCover` while it lacks them, which keeps the grey it has with them, and
  its words dim less than in dark appearance. They read at 5.1:1 or better. The cover comes and goes in the turn of
  `fadeGlass`, so the cross-fade carries it. A reply never has the keys, so its cover stays, and a sent comment has it
  too: the reply takes its place in one frame, so the two must look the same.
- macOS blends words with the glass under them only in its own popovers. On a comment's glass, words are flat colours
  (`NoteLayout.wordsColor`, `comment-popovers.md`). The quieter ones, the ↩ and a reply's row, are `NoteLayout.quietColor`.
- A capture of chosen windows draws `.behindWindow` blending as flat grey, so it says nothing about the contrast of
  the grown message field or a tooltip. Set the effect view to `.withinWindow` over a page in its own
  window to measure one.
