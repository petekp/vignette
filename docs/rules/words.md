# Words

How Vignette tells a person what happened, how it speaks, and which words it uses where.

- Vignette has no toasts. What happened is said on something already on screen. A copy or a stitch
  marks its card (`ThumbnailController.showCopied`). A failed copy (`showNotCopied`), a drawing
  that could not be written (`showNotSaved`, "Not saved") or a failed send (`SendNotice`) says why
  on the card, and a card that is not on screen comes up as the lone
  thumbnail to say it. A card says one of these at a time, the newest winning, and a send waiting
  for its answer still gets it after a newer notice took the card, so a failure is never lost
  (`CardNotices`, `docs/card-notices-2026-10-02.md`). A paste the editor cannot take beeps. A settings.json that did not parse, or
  a settings write that failed, is a warning at the top of the Settings window's General tab. A command from a script answers in
  the log.
  `docs/no-toasts-2026-09-30.md` has what each toast became.
- `docs/voice.md` is how Vignette speaks: clear, short and humble, pointing to what can happen
  next. It has the rules and every message written to them, the Settings switches' in `docs/voice-settings.md`. A new or changed message follows it
  and is added there.
- Two vocabularies, and they do not mix. Every string a user reads says draw: the buttons, the menu
  items, the toggles, the section headings, the notices on cards. Every name a script, a log reader or a
  compiler reads says annotate: the URL ids (`vignette://annotate`, `copy-annotated`), the log tags
  (`[annotate]`), the settings keys (`quickAnnotate`, `annotateOnCapture`), the `-annotated.png`
  suffix, and every identifier. A label is free to change; those are a contract. The editor window
  is still the annotator in both, because it is a thing rather than an action.
- `docs/glossary.md` is Vignette's vocabulary: screenshots and the corner, drawing, and the agent
  loop. It says what each word means and what not to call it; use its words in code, docs and labels. It guards most that an agent session is a conversation and a pane is a place.
