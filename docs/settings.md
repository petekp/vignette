# Settings

`~/.config/vignette/settings.json` is the source of truth. The Settings window edits it, and so can
you or your agent. Open it from the menu bar under Settings…, or with `open -g vignette://settings`.
It has four tabs, General, Screenshots, Live Ink and Agents, plus Developer when `debug` is on. The
app reloads the file within a second of a save. `VIGNETTE_SETTINGS=<path>` in the environment points
a launch at another file, which is how tests and agents keep away from the real one. That launch
also keeps Apple's screenshot settings in `<bundle id>.screencapture` instead of
`com.apple.screencapture`, so it never moves where your screenshots are saved.

```json
{
  "version": 2,
  "screenshotsFolder": "~/Dropbox/Screenshots",
  "appleThumbnail": false,
  "windowShadow": false,
  "format": "png",
  "recentCount": 30,
  "recentHotkey": "double-rshift",
  "hideMenuBarIcon": false,
  "launchAtLogin": true,
  "quickAnnotate": false,
  "sendInstructions": "If a drawing would answer better than words, you can send one back.",
  "annotateOnCapture": false,
  "copyOnCapture": true,
  "sendCaptureApps": false,
  "liveInk": false,
  "debug": false,
  "agentSkill": "unasked",
  "setup": "unasked",
  "ui": { "cardMaxWidth": 208 },
  "appleOriginal": { "location": "~/Desktop", "showThumbnail": true, "disableShadow": false, "type": "png" }
}
```

- **`version`** is the file's format version, which Vignette writes. A Vignette older than the file
  reads it and never writes to it, so it cannot drop keys it does not know.
- **`screenshotsFolder`** is one setting for two things: where Cmd+Shift+3/4/5 saves and what
  Vignette watches. Vignette follows macOS here: pick a folder in the Options menu of Cmd+Shift+5
  and Vignette watches it at once. Set it here, or with Save to in Settings → Screenshots, and macOS
  saves there.
- **`appleThumbnail`** is the value Vignette keeps Apple's floating thumbnail at while it runs. The
  first launch turns it off, because Apple's thumbnail holds the file back for about five seconds.
  Every launch puts it back if something else changed it. Quitting Vignette turns Apple's thumbnail
  back on when macOS showed it before, and the next launch turns it off again. The
  `restore-apple-defaults` command sets it to what macOS had before. While it is `true`,
  Settings → Screenshots shows a Turn Off button that sets it back to `false`.
- **`windowShadow`** is Apple's drop shadow around a captured window, another Apple default that
  Vignette writes. Turn it off for window shots with no shadow margin.
- **`format`** is the file type Apple saves, such as `"png"`. Vignette writes this one too.
- **`recentCount`** is how many cards the recent stack holds. Raise it to reach further back.
  Settings → General sets it from 1 to 100, under How many to show. The file takes up to 1000.
- **`recentHotkey`** opens the recent stack. `"double-rshift"` by default, a double tap of right
  Shift, which needs Accessibility permission. A key combination needs none. The other double taps
  are `double-lshift`, `double-rcmd` and `double-ropt`. A key combination is written like
  `cmd+shift+2`. Picking Key Combination… writes `"cmd+shift+2"` and waits for the keys you want.
  The setup window on first launch is where this is normally chosen.
- **`hideMenuBarIcon`** removes Vignette's menu bar icon. In Settings → General it is Show in menu
  bar, which is the reverse. Opening Vignette again, from Finder or Spotlight, still opens the
  Settings window, and so does `vignette://settings`.
- **`launchAtLogin`** is Open at login, which adds Vignette to your login items. A new settings file
  has it on. The setup window shows the switch and applies it when you close the window. If you
  remove Vignette under Open at Login in System Settings, the next launch turns this off instead of
  adding it back.
- **`quickAnnotate`** is Close after copying a drawing. On, Copy in the annotator, or Return, copies
  the image you drew on and closes the annotator and the stack at once, instead of returning you to
  the stack. It also drops any screenshots still waiting to be drawn on.
- **`sendInstructions`** is the sentence after the image in the line Send and Reply put in a
  session, with no control in the window. `From Vignette: "<path>".` before it is fixed: the skill
  loads on "From Vignette:", and the path is the drawing. It is kept to one line, since the plugin
  delivers each line as its own message, so line breaks and tabs become spaces. An empty one leaves
  the line at the path.
- **`annotateOnCapture`** is Instant Draw in Settings and the menu bar: it opens every new
  screenshot in the annotator right away, instead of showing a thumbnail. A screen recording still
  shows a thumbnail.
- **`copyOnCapture`** is Copy to Clipboard in Settings and the menu bar. It puts every new
  screenshot on the clipboard as it lands: the image, plus its file URL and path for apps that take
  those. It is on by default. An image that arrives through `add` skips this and Instant Draw, since
  a push from an agent is not a capture.
- **`sendCaptureApps`** is Tell agents which app a screenshot shows, in Settings → Agents. While it
  is on, each new screenshot keeps the names of the apps it shows, up to three, the largest first,
  on its file as an extended attribute. Send then names them in the line it puts in a session: "The
  screenshot shows Safari and Xcode." Only app names are kept, never a window's title or a URL. A
  screenshot taken while it was off names none. Off by default.
- **`liveInk`** is Live ink in Settings → Live Ink and in the menu bar menu. While it is on, hold
  Control and Option, or the pair `liveInkChord` names, and click a spot or drag a box over any app to
  pin a comment there. Return in the comment field asks Claude or Codex, which answers on the screen, or
  sends the comment to an agent session. `open -g vignette://live-ink-clear` takes every pin and answer
  off the screen. It needs Accessibility, like the double tap, and Screen Recording to ask. An ask to Claude runs Claude Code on your own Claude
  account and costs about one to four cents. An ask to Codex runs on a ChatGPT sign-in of its own
  and counts toward your plan's usage limit. Off by default.
- **`liveInkChord`** is Hold to comment in Settings → Live Ink: the pair of modifiers you hold to
  comment. It is `control+option` by default. The others are `control+shift`, `option+shift`,
  `control+command` and `option+command`.
- **`liveInkSpeech`** is Speak while you comment: what you say while you hold the keys goes into the
  comment. It needs the microphone and speech recognition, and the words are made on this Mac. Off by default.
- **`liveInkSendWhenQuiet`**: with speech on, the ask goes as you let go of the keys, without
  Return, once every pin has words and none were typed. Turned off, the comment waits for Return. On by
  default. Settings → Live Ink has it as Ask when you let go, shown while Speak while you comment is on.
- **`liveInkOffered`** records that live ink's one-time offer was made, to an install that finished
  setup before setup had a live ink page. This Mac keeps its own record too, so a file synced from
  another Mac doesn't skip the offer here.
- **`liveInkAskedClaude`** and **`liveInkAskedCodex`** record that an ask has gone to that agent,
  which ends the note's first line about what the agent sees. This Mac keeps its own record too.
- **`debug`** shows the Developer tab and the menu's Developer section. It also unlocks the
  `tweaks`, `check-lab`, `intro-lab`, `setup-lab`, `live-ink-stroke`, `live-ink-ask`,
  `live-ink-chord-down` and `live-ink-chord-up` commands, `install-skill?root=`, and `file=` outside
  the screenshots folder.
- **`agentSkill`** records only whether the app has offered the skill for coding agents:
  `unasked` until the offer, then `off`. The setup window's last page makes the offer. Whether the
  skill is installed is read from disk, and the Agents tab's switches install or remove it per
  agent. An older file holding `on` is read as `off`
  (see [agents.md](agents.md)).
- **`setup`** records whether the first-run setup window has had its turn: `unasked`, then `done`.
  It is written when the window closes, so a launch quit part way through asks again. This Mac
  keeps its own record too, so a file synced from another Mac does not skip setup here.
- **`ui`** holds the design numbers. See below.
- **`appleOriginal`** records what macOS was doing before Vignette's first launch changed anything.
  `restore-apple-defaults` puts those values back.

## The ui section

The `ui` section holds the design numbers: card sizes, corners, shadows, hover buttons, animation
durations and curves, how long a thumbnail and a card's notice stay, backdrop blur and tint, the
annotator window's limits, the drawing editor's sizes, and a stitch's largest size. It also holds
the behaviour those numbers drive: how far a card bows and swells on its way to the annotator, how
narrow the stack goes to make room for it and how far it stays from it, how deep the drag-select's
edge band is and how fast it scrolls there, how near an edge of the image a zoom holds that
edge, the ring live ink shows round the pointer while its pair is held, how an answer
to live ink is drawn: how long its marks take to draw on, and the size and widest wrap of its notes,
and the coin, light, spin and bloom of the check on a copied or sent card (the `check` keys).

The defaults are the tuned UI, so a fresh install looks the same. A key the app does not know is
ignored, and a key you leave out takes its default, so a line you no longer want is safe to delete.
The file holds only the `ui` values that differ from the defaults. Vignette leaves the rest out
when it writes, so a default tuned in a later version reaches you.

Settings → Screenshots sets one `ui` number: `thumbnailSeconds`, as Show the thumbnail for, from 2
to 15 seconds.

`"ui": {"motion": 0}` turns every animation off. The system's Reduce Motion does the same.

With `debug` on, a floating panel of sliders edits these live. Open it with Tweak UI… in the
Settings window's Developer tab or the menu, or with `open -g vignette://tweaks`. Its sections are
Cards, Hover buttons, Swipe away, Timings, Flights, Backdrop, Annotator, Editor, Comments, Marks,
Notes, Stitch, Live ink gel, Live ink hand, Answer light, Live ink, Pointer, Menu bar intro, Setup
and Check, under a Changed list of the values that differ from the defaults. Its Preview menu brings
up the thumbnail, the stack and the annotator while you tweak, and opens the Menu Bar Intro Lab,
which tunes the setup window's flight into the menu bar, the Check Lab (`vignette://check-lab`),
which tunes the check on copied and sent cards, the Setup Lab and the Comments Lab. Reset All…
clears every `ui` value, and each section has its own Reset button.

### The drawing editor's numbers

These set how the editor feels. The panel has them in its Editor section, except New text size,
which is under Notes. A change reaches an open editor at once. Sizes are in screen points unless
the table says otherwise, so they look the same at any zoom.

| Key | Default | What it sets |
|---|---|---|
| `dragDistance` | 4 | How far a press travels before it is a drag |
| `hitMargin` | 4 | Added to half a stroke's width to make the band that hits it |
| `cornerHitSize` | 13.5 | A corner handle's hit area, a square centred on the corner |
| `edgeHitSize` | 9 | An edge handle's hit area, a strip along the whole side |
| `smallSide` | 16 | A mark shorter than this on a side keeps its handles' hit areas outside it |
| `handleSize` | 8 | The corner square drawn |
| `dotRadius` | 4 | An arrow dot's drawn radius |
| `dotHitRadius` | 12 | An arrow dot's hit radius, and its halo's |
| `smallestRectangle` | 4 | A new rectangle's shortest side |
| `shortestArrow` | 8 | A new arrow's shortest length |
| `textDragDelay` | 0.15 | Seconds a Text tool press waits before a sideways drag sets a wrap width. `motion` does not change it. |
| `textDragDistance` | 24 | The sideways travel that drag needs |
| `newTextSize` | 17 | A new text's size, in points of the drawing |
| `selectionOutlineWidth` | 3.5 | The selection outline's whole width, light edge included |
| `noteSettleDuration` | 0.25 | Seconds a note takes to move to its balanced lines when typing ends. `motion` scales it. |

### How marks look

These set how every mark is drawn. The panel has them in its Marks and Notes sections. A change
reaches every place marks are drawn at once: the editor, the cards, a card in flight, a stitch, a
dragged card, and what Copy, Send and a drag render. Widths are in points of the drawing.

| Key | Default | What it sets |
|---|---|---|
| `personColor` | `#e03131` | A person's marks |
| `agentColor` | `#364fc7` | Every agent's marks |
| `edgeColor` | `#ffffff` | The edge around every mark |
| `noteTextColor` | `#ffffff` | The words on a note's tag |
| `strokeWidth` | 3.5 | A shape's stroke |
| `edgeWidth` | 1.5 | The edge outside a stroke and around a tag. 0 turns it off. |
| `shadowOpacity` | 1 | A multiplier on the marks' shadows' darkness. 0 turns them off. |
| `arrowheadLength` | 4.5 | A multiple of the stroke width |
| `arrowheadWidth` | 4 | A multiple of the stroke width |
| `markScalePower` | 0.5 | How far marks shrink on a screenshot smaller than the screen. At 0 they never shrink, and at 1 a note covers the same share of every image. |
| `smallestNoteText` | 16 | The smallest a new note's text gets on a small screenshot, in px as a model that resizes the image sees it |
| `textFont` | `rounded` | A person's notes |
| `textWeight` | 600 | From 100 to 900, the nearest weight the font has |
| `agentTextFont` | `monospaced` | An agent's notes |
| `agentTextWeight` | 600 | From 100 to 900 |
| `agentTextSize` | 1.33 | An agent's note, as a percentage of the image's width, and never under `smallestNoteText`. A person's is `newTextSize`. |
| `textLineHeight` | 1.32 | A multiple of the text's size |
| `notePaddingTop` | 0.42 | The tag above the words, a multiple of the text's size |
| `notePaddingBottom` | 0.47 | Below the words |
| `notePaddingSide` | 0.8 | Each side of the words |
| `noteMaxWidth` | 18 | A note without a wrap width wraps at this many times its size, or at the image's edge |
| `badgeInset` | 0.35 | An agent's badge from its tag's left edge, a multiple of the text's size |
| `badgeOverlap` | 0.2 | How far the badge overlaps the tag's top edge, from 0 to 1.36, its height |

- `markScalePower` and `smallestNoteText` set a drawing's mark scale when it is made
  (`docs/editor/drawing.md`, Size). A change to either rescales the drawing open in the editor,
  at the backing scale it was made at, and `newTextSize` does not. A stored drawing keeps the scale
  it was made with.
- A colour is `#rrggbb`.
- A font is `rounded`, `monospaced`, `serif` or `default`, which pick one of the system font's
  designs, or the name of an installed font family, such as `Avenir Next`.
- A colour or a font that is not valid is replaced by the default and logged as
  `[settings] warning clamped`, like a number out of range.

## Invalid files

A file that does not parse is moved aside as `settings.json.invalid` and replaced with defaults. A
warning at the top of Settings → General says so. If the file cannot be moved aside, Vignette runs
on the defaults and saves nothing until the file is fixed.

If the file stops parsing while Vignette runs, Vignette keeps the settings it has and logs
`[settings] error settings-invalid`. Vignette reads the file again at the next save that parses.

If Vignette cannot create the file, for example because another tool owns `~/.config`, it runs on
the defaults without saving. The same place says so, and changes last until Vignette quits.
