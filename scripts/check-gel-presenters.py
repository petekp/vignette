#!/usr/bin/env python3
"""Fails when code outside `InkClock.swift` presents a Metal drawable.

A gel layer shows what was last presented to it. `InkClock` presents every gel's drawing on its
tick, in one transaction. A second presenter drawing the same layer made the pin gel's outline
show another zoom step than the picture's (`docs/pin-zoom-jitter-2026-12-06.md`). A drawable is
presented with `drawable.present()`, `commands.present(drawable)` or `GelDrawable.show(...)`, which
`InkClock.swift` holds.

`ALLOWED` names the files that present on their own, each with why. A file there that no longer
presents fails too, so the list stays true. Comments and strings are not read.
`scripts/build.sh --test` runs this before the build. Pass a repository folder to check another
checkout. Exit status 1 lists each problem as `file:line: ...`.
"""
import importlib.util
import pathlib
import re
import sys

HERE = pathlib.Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("agent_folders", HERE / "check-agent-folders.py")
agent_folders = importlib.util.module_from_spec(spec)
spec.loader.exec_module(agent_folders)

THE_ONE_PLACE = "InkClock.swift"
PRESENT = re.compile(r"\bdrawable\s*\.\s*present\s*\(|\.\s*present\s*\(\s*(?:\w+\.)*\w*[dD]rawable\b|\bGelDrawable\s*\.\s*show\s*\(")

ALLOWED = {
    "PinGel.swift":
        "drawNow presents the pin gel's drawing itself, so a shape the editor adds reaches the screen "
        "in the transaction that moves the picture (docs/rules/pin-gel.md); the clock leaves the gel "
        "alone for PinGel.clockHold afterwards, so the two do not both draw it during a zoom",
    "LiveInkHand.swift":
        "InkMarkLayer.changingGel draws and presents a gel layer's drawing itself when the layer is "
        "resized or a change draws at once, so the new frame and its drawing share one transaction "
        "(docs/live-ink-inking.md). Whether the clock can draw the same layer in the same moment, the "
        "two-presenter problem of the pin gel, is unchecked",
    "PointerField.swift":
        "draw presents the pointer field's ring itself, placed in the same transaction, so the ring "
        "does not lag the pointer; the field is not a clock gel. Whether it can draw while the clock "
        "does is unchecked",
    "PeelPlayer.swift":
        "draws the sheets of deleted cards off the main thread, which are no gel and the clock never "
        "draws (docs/rules/peel.md)",
    "PeelSurface.swift":
        "presents the sheets' frame that takes a card's place in the transaction that takes the card "
        "away; PeelPlayer draws no other until that transaction is sent (docs/rules/peel.md)",
}


def presents(text):
    """The line of each drawable presented in the code, outside comments and strings."""
    code = agent_folders.code_only(text)
    for match in PRESENT.finditer(code):
        yield agent_folders.line_of(text, match.start())


def main():
    repo = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else HERE.parent)
    problems, allowed_seen = [], set()
    for path in sorted(repo.glob("Sources/**/*.swift")):
        if path.name == THE_ONE_PLACE:
            continue
        for line in presents(path.read_text()):
            if path.name in ALLOWED:
                allowed_seen.add(path.name)
                continue
            problems.append(f"{path.relative_to(repo)}:{line}: a drawable presented outside InkClock can "
                            "race the clock's own drawing of the same layer; draw on the clock, or add "
                            "the file to ALLOWED in scripts/check-gel-presenters.py with why it presents itself")
    for name in sorted(set(ALLOWED) - allowed_seen):
        problems.append(f"scripts/check-gel-presenters.py: {name} is allowed to present but presents nothing; "
                        "take it out of ALLOWED")
    for problem in problems:
        print(problem, file=sys.stderr)
    if problems:
        print(f"gel presenters: {len(problems)} problem(s)", file=sys.stderr)
        return 1
    print(f"gel presenters: InkClock, and {len(allowed_seen)} allowed file(s) that present themselves")
    return 0


if __name__ == "__main__":
    sys.exit(main())
