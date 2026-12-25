# Build, signing and the build's checks

`docs/building.md` says how to build, run and sign. These are the rules a change must keep.

## Build and signing

- Signing: `scripts/build.sh` reads the
  gitignored `scripts/signing.env` (identity and team) and this Mac's names the Developer ID
  certificate. Keep it that way here: Accessibility trust is tied to the signature's designated
  requirement, and an ad-hoc signature changes on every build (`docs/building.md` has the details).

## File size

- A commit that grows a file past 5,000 tokens (about 20,000 bytes) is refused by the token-limit
  pre-commit hook. `.token-ceilings` lists the files allowed over it, each with its ceiling.
- An edit that grows a file already over the limit is refused too. Split such a file when a change first needs it to grow: move whole members or topics into
  extension or topic files in a commit of their own, change no behaviour, then make the change.
  Add a ceiling only when the file's parts share private state by design, as
  `ThumbnailController.swift` does.

## Checks the build runs

`scripts/build.sh --test` runs the checks it names before the build, so a new `scripts/check-*.py` needs a line there. The animation and display
link checks are in `motion.md`.

- `scripts/check-metal-libraries.py` fails `makeDefaultLibrary()` with no bundle; `scripts/check-gel-presenters.py`
  a drawable presented outside `InkClock` or `ALLOWED`.
- `scripts/check-gel-clock.py` fails a `Tween` that does not pass `ticks: .inkClock`, and a
  `ScreenLink` or repeating `Timer` outside its `ALLOWED` list, in a file that names a pin gel or moves
  the picture under one (`AnnotationController*.swift`, `EditorView*.swift`) (`docs/rules/pin-gel.md`).
