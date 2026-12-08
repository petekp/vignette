# Resolved pins

Resolving and reopening a pin, and what a hand-over leaves out. The rest of the pins' rules are in `pins.md`, which lists them.

- A resolved pin's ask is done (`Pin.resolved`, `Pin.Resolution`). It keeps its number, place and
  comments, and is grey, the system grey `#8e8e93` (`ui.pinResolvedColor`, which `PinShading.color` reads): in the editor's
  gel, on cards and in flights, in its hover card's rim, and in menus. It clusters
  only with resolved pins, so a cluster is all grey or all in colour (`PinPlacement`). A ✓ on the
  first comment's top line in the popover resolves the pin (`ResolveAction`, `pin-popover.md`).
  It is one "Resolve" undo step, with the field's words posted in it while it holds some
  (`ComposerInput.resolve`). A resolved pin's popover opens on "Resolved by Claude, 1 min. ago"
  (`PinResolveControls`), its comments in the secondary label colour, its field's placeholder
  "Reply to reopen", and its ✓ filled, which reopens it. Reopen is one "Reopen" step, after any
  draft is posted. A new comment reopens
  the pin in its own step, since it asks again. The hover card adds "Resolved by …" after the
  replies. VoiceOver says "resolved" after a resolved pin's name, and offers Resolve or Reopen as an
  action on the pin. The canvas has no contextual menu, so neither is in one.
- Copy (Done, Cmd+C), Copy on a card, a drag, a stitch's first copy and Send leave resolved pins out
  (`Drawing.handedOver`). A rendering, the clipboard's words, Send's line and `pins.json` then hold
  only open pins, and a drawing with no marks whose pins are all resolved copies the screenshot
  itself. Copied items pasted inside Vignette (`CopiedItems`) and a stitch's drawing keep resolved
  pins resolved.
- An agent resolves a pin with `"resolve": true` on an answer in `pins=`, or with `--resolve` on a
  reply, naming pins its `--comments` answer. The pin is then resolved by that agent, at the time of
  its comment (`AgentAuthor.resolution`, `Pin.answered`). An answer without it reopens a resolved
  pin. A new pin takes no `resolve`.
