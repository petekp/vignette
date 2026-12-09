#!/usr/bin/env python3
"""Fails when a per-frame driver near a pin gel is not ticked by live ink's clock.

`InkClock` draws every pin gel at the start of its refresh. A spring stepping on a display link of its
own can move, resize or redraw a gel after the clock has drawn it in the same refresh, and the gel then
shows its old picture at its new place for a frame or more (docs/zoom-start-gap-2026-12-07.md,
docs/pin-gel-clock-order-2026-12-08.md). A `Tween` passes `ticks: .inkClock` to step at the start of
the clock's refresh instead.

The files checked are those whose code names a pin gel (`PinGel`, `PinGelRim`, `PinGelBody`), and
those that move the picture under the editor's gel: `AnnotationController*.swift` (the zoom's
springs) and `EditorView*.swift`. In them, every `Tween(...)` passes `ticks: .inkClock`, and every
`ScreenLink(...)` and repeating `Timer` is in `ALLOWED`.

`ALLOWED` names each driver that moves no gel by its file, the function or property it is made in and
its kind, with why. An entry that no longer matches a driver fails too, so the list stays true. Comments and
strings are not read. `scripts/build.sh --test` runs this before the build. Pass a repository folder
to check another checkout. Exit status 1 lists each problem as `file:line: ...`.
"""
import importlib.util
import pathlib
import re
import sys

HERE = pathlib.Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("agent_folders", HERE / "check-agent-folders.py")
agent_folders = importlib.util.module_from_spec(spec)
spec.loader.exec_module(agent_folders)

NAMES_A_GEL = re.compile(r"\bPinGel\w*")
MOVES_THE_PICTURE = re.compile(r"^(?:AnnotationController|EditorView)\b.*\.swift$")
DRIVER = re.compile(r"(?<![.\w])(Tween|ScreenLink|Timer(?:\s*\.\s*scheduledTimer)?)\s*\(")
ON_THE_CLOCK = re.compile(r"ticks\s*:\s*(?:Tween\s*\.\s*Ticks\s*)?\.\s*inkClock")
ONE_SHOT = re.compile(r"^\s*repeats\s*:\s*false\s*$")
DECLARATION = re.compile(r"(?<![.\w])(?:func\s+(\w+)|(init|deinit)\b)")
PROPERTY = re.compile(r"\b(?:var|let)\s+(\w+)[^\n]*$")
BRACES = {"{": 1, "}": -1}
PARENS = {"(": 1, ")": -1}

ALLOWED = {
    ("EditorView.swift", "settleLines", "Tween"):
        "a typed note's tag springs to its balanced lines; each step redraws the tag and the selection "
        "outline (EditorOverlayLayers.show), neither of them gel",
    ("AnnotationController+ShowingAndHiding.swift", "probeEvents", "Timer"):
        "a 1 ms timer that asks the window server which window a press at the frame's centre reaches; "
        "it moves and draws nothing",
    ("PinCommentsLabStage.swift", "replay", "Timer"):
        "the comments lab's 2.2 s loop that brings its samples and hover cards back; each card's spring "
        "is a Tween this check reads",
}


def enclosing(code, index):
    """The function, initialiser or property `index` is in."""
    inside = None
    for match in DECLARATION.finditer(code, 0, index):
        brace = code.find("{", match.end())
        if 0 <= brace < index and agent_folders.balanced(code, brace, BRACES) > index:
            inside = match.group(1) or match.group(2)
    if inside:
        return inside
    line_start = code.rfind("\n", 0, index) + 1
    prop = PROPERTY.search(code[line_start:index])
    return prop.group(1) if prop else "top level"


def drivers(text):
    """`(line, kind, where)` for each per-frame driver not ticked by the clock, outside comments and strings.
    A Timer counts unless it says `repeats: false`. Only the call's own arguments are read, not a closure
    passed in them."""
    code = agent_folders.code_only(text)
    for match in DRIVER.finditer(code):
        kind = match.group(1).split(".")[0].strip()
        close = agent_folders.balanced(code, match.end() - 1, PARENS)
        args = [arg for _, arg in agent_folders.top_level_split(code[match.end():close - 1], ",")]
        if kind == "Tween" and any(ON_THE_CLOCK.fullmatch(arg.strip()) for arg in args):
            continue
        if kind == "Timer" and any(ONE_SHOT.match(arg) for arg in args):
            continue
        yield agent_folders.line_of(text, match.start()), kind, enclosing(code, match.start())


def in_scope(path, code):
    return bool(MOVES_THE_PICTURE.match(path.name) or NAMES_A_GEL.search(code))


def main():
    repo = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else HERE.parent)
    problems, allowed_seen, checked = [], set(), 0
    for path in sorted(repo.glob("Sources/**/*.swift")):
        if path.name in ("InkClock.swift", "Tween.swift"):
            continue
        text = path.read_text()
        if not in_scope(path, agent_folders.code_only(text)):
            continue
        checked += 1
        for line, kind, where in drivers(text):
            key = (path.name, where, kind)
            if key in ALLOWED:
                allowed_seen.add(key)
                continue
            fix = "pass ticks: .inkClock" if kind == "Tween" else "drive it with a Tween that passes ticks: .inkClock"
            problems.append(f"{path.relative_to(repo)}:{line}: {kind} in {where} steps on its own beat, so it can "
                            f"move a pin gel after InkClock drew it in the same refresh; {fix}, or add "
                            f"(\"{path.name}\", \"{where}\", \"{kind}\") to ALLOWED in scripts/check-gel-clock.py with why it moves no gel")
    for name, where, kind in sorted(set(ALLOWED) - allowed_seen):
        problems.append(f"scripts/check-gel-clock.py: ALLOWED names a {kind} in {where} in {name}, which makes no "
                        "such driver off the clock; take it out of ALLOWED")
    for problem in problems:
        print(problem, file=sys.stderr)
    if problems:
        print(f"gel clock: {len(problems)} problem(s)", file=sys.stderr)
        return 1
    print(f"gel clock: {checked} file(s) near a pin gel, every driver on InkClock but {len(allowed_seen)} allowed")
    return 0


if __name__ == "__main__":
    sys.exit(main())
