#!/usr/bin/env python3
"""Fails when code outside `GlobalEvents.swift` adds a global event monitor, or may take one of its watches to AppKit.

After some orders of adding and removing global monitors, macOS gives the app no more global events until it
is started again, so `GlobalEvents` is the one owner of them (`docs/rules/global-events.md`). Two calls fail,
outside comments and strings:

- `addGlobalMonitorForEvents`, in any other file.
- `NSEvent.removeMonitor`, in a file that also calls `GlobalEvents.shared.add`. What `add` answers is no
  monitor of AppKit's. `GlobalEvents.shared.remove` takes local monitors too, so such a file needs no other
  call. A watch added in one file and removed in another is not seen.

`scripts/build.sh --test` runs this before the build. Pass a repository folder to check another checkout.
Exit status 1 lists each problem as `file:line: ...`.
"""
import importlib.util
import pathlib
import re
import sys

HERE = pathlib.Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("agent_folders", HERE / "check-agent-folders.py")
agent_folders = importlib.util.module_from_spec(spec)
spec.loader.exec_module(agent_folders)

THE_ONE_PLACE = "GlobalEvents.swift"
ADD_TO_MACOS = re.compile(r"\baddGlobalMonitorForEvents\b")
ADD_WATCH = re.compile(r"\bGlobalEvents\s*\.\s*shared\s*\.\s*add\b")
REMOVE_FROM_MACOS = re.compile(r"\bNSEvent\s*\.\s*removeMonitor\b")


def problems_in(text):
    """`(line, what to do instead)` for each call that belongs to `GlobalEvents`."""
    code = agent_folders.code_only(text)
    for match in ADD_TO_MACOS.finditer(code):
        yield agent_folders.line_of(text, match.start()), (
            "a global monitor added outside GlobalEvents can leave Vignette deaf to other apps until it is "
            "started again; call GlobalEvents.shared.add(matching:handler:) (docs/rules/global-events.md)")
    if ADD_WATCH.search(code):
        for match in REMOVE_FROM_MACOS.finditer(code):
            yield agent_folders.line_of(text, match.start()), (
                "this file adds watches with GlobalEvents, which AppKit cannot remove; call "
                "GlobalEvents.shared.remove(_:), which takes local monitors too (docs/rules/global-events.md)")


def main():
    repo = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else HERE.parent)
    problems, watching = [], 0
    for path in sorted(repo.glob("Sources/**/*.swift")):
        if path.name == THE_ONE_PLACE:
            continue
        text = path.read_text()
        watching += bool(ADD_WATCH.search(agent_folders.code_only(text)))
        problems += [f"{path.relative_to(repo)}:{line}: {instead}" for line, instead in sorted(problems_in(text))]
    for problem in problems:
        print(problem, file=sys.stderr)
    if problems:
        print(f"global monitors: {len(problems)} problem(s)", file=sys.stderr)
        return 1
    print(f"global monitors: GlobalEvents alone adds them, for {watching} file(s)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
