#!/usr/bin/env python3
"""Fails when code in `Sources/` decodes an image in a way that can ignore its orientation flag.

A photo or a pasted JPEG can carry an EXIF orientation flag: the stored pixels are turned, and a
reader that does not apply the flag shows the picture sideways. ImageIO applies it only when asked.
Two bugs shipped that way: the editor's frame and `Thumbnailer.png(from:)`. These calls are counted,
outside comments and strings:

- `CGImageSourceCreateImageAtIndex`, `NSImage(data:`, `NSImage(contentsOf:`, and
  `NSBitmapImageRep(data:`, unless the function that holds the call is in `ALLOWED`.
- `CGImageSourceCreateThumbnailAtIndex`, unless its options set
  `kCGImageSourceCreateThumbnailWithTransform: true`. The check reads the third argument: a
  dictionary literal, or a name that a `let` or `var` in the same function gives a dictionary literal.
  Options it cannot read there, or that set the key to anything but `true`, fail.

`ALLOWED` gives each function that may decode as stored how many such calls it makes, and why each is
safe. A function whose count differs fails too, and so does an entry that no longer decodes, so the
list stays true. `scripts/build.sh --test` runs this before the build. Pass a repository folder to
check another checkout. Exit status 1 lists each problem as `file:line: ...` or `file: ...`.
"""
import importlib.util
import pathlib
import re
import sys

HERE = pathlib.Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("agent_folders", HERE / "check-agent-folders.py")
agent_folders = importlib.util.module_from_spec(spec)
spec.loader.exec_module(agent_folders)

DECODE = re.compile(r"\bCGImageSourceCreateImageAtIndex\b|\bNSImage\s*\(\s*(?:data|contentsOf)\s*:|\bNSBitmapImageRep\s*\(\s*data\s*:")
THUMBNAIL = re.compile(r"\bCGImageSourceCreateThumbnailAtIndex\s*\(")
FUNCTION = re.compile(r"\bfunc\s+(\w+)")
TRANSFORM_ON = re.compile(r"\bkCGImageSourceCreateThumbnailWithTransform\s*:\s*true\b")
NO_FUNCTION = "(outside a function)"

ALLOWED = {
    ("MarkRendering+PNG.swift", "png"): (1,
        "`Rendering.png` reads the flag from the properties it just copied and turns the canvas by it "
        "(`orientation` below the decode), so the output is upright"),
    ("ScreenshotWatcher+Files.swift", "isCompleteImage"): (1,
        "decodes once to see that the file is whole and hands on no pixels"),
    ("Thumbnailer+PNG.swift", "png"): (2,
        "the two `png(from:)` overloads decode as stored only when `turned` found no flag to apply and the "
        "file is already upright"),
    ("MarkRendering.swift", "bitmap"): (1,
        "reads a bundled logo (`Resources/agents/<name>.svg` or `.png`), which has no orientation flag"),
    ("Agent.swift", "logo"): (1,
        "reads a bundled logo (`Resources/agents/<name>.svg` or `.png`), which has no orientation flag"),
    ("Clipboard.swift", "pasteboard"): (2,
        "`NSImage(data:)` applies the flag, so the TIFF it makes is upright (measured 2026-12-08: a JPEG "
        "with orientation 6 reads 20x40 from a 40x20 file), and the other is the upright PNG a rendering made"),
}


def matching_brace(code, start):
    """The index just past the `}` that closes the `{` at `start`, or -1."""
    depth = 0
    for i in range(start, len(code)):
        if code[i] == "{":
            depth += 1
        elif code[i] == "}":
            depth -= 1
            if depth == 0:
                return i + 1
    return -1


def functions(code):
    """`(name, body start, body end)` for each function with a body."""
    found = []
    for match in FUNCTION.finditer(code):
        i = match.end()
        parens = 0
        while i < len(code):
            c = code[i]
            if c in "([":
                parens += 1
            elif c in ")]":
                parens -= 1
            elif c == "{" and parens == 0:
                break
            i += 1
        if i < len(code):
            end = matching_brace(code, i)
            if end > 0:
                found.append((match.group(1), i, end))
    return found


def holder(funcs, index):
    inside = [f for f in funcs if f[1] <= index < f[2]]
    return max(inside, key=lambda f: f[1]) if inside else None


def argument(code, open_paren, number):
    """The text of argument `number` (0 based) of the call whose `(` is at `open_paren`."""
    depth, start, count = 0, open_paren + 1, 0
    for i in range(open_paren, len(code)):
        c = code[i]
        if c in "([{":
            depth += 1
        elif c in ")]}":
            depth -= 1
            if depth == 0:
                return code[start:i] if count == number else None
        elif c == "," and depth == 1:
            if count == number:
                return code[start:i]
            count, start = count + 1, i + 1
    return None


def dictionary_after(code, index):
    """The `[ ... ]` that opens at or after `index`, up to its closing bracket."""
    open_at = code.find("[", index)
    if open_at < 0:
        return None
    depth = 0
    for i in range(open_at, len(code)):
        if code[i] == "[":
            depth += 1
        elif code[i] == "]":
            depth -= 1
            if depth == 0:
                return code[open_at:i + 1]
    return None


def options_text(code, call, scope):
    """The source of a thumbnail call's options dictionary, or None when it cannot be read."""
    arg = argument(code, call.end() - 1, 2)
    if arg is None:
        return None
    arg = re.sub(r"\s+as\s+CFDictionary\s*$", "", arg.strip()).strip()
    if arg.startswith("["):
        return arg
    if not re.fullmatch(r"\w+", arg):
        return None
    lo, _ = scope
    text = None
    for decl in re.finditer(r"\b(?:let|var)\s+" + arg + r"\b[^=\n]*=\s*(?=\[)", code[lo:call.start()]):
        text = dictionary_after(code, lo + decl.end())
    return text


def problems_in(path, repo, seen):
    text = path.read_text()
    code = agent_folders.code_only(text)
    funcs = functions(code)
    rel = path.relative_to(repo)
    out = []
    counts = {}
    for match in DECODE.finditer(code):
        found = holder(funcs, match.start())
        name = found[0] if found else NO_FUNCTION
        counts.setdefault(name, []).append(agent_folders.line_of(text, match.start()))
    for name, lines in counts.items():
        key = (path.name, name)
        seen[key] = len(lines)
        allowed = ALLOWED.get(key)
        if allowed is None:
            for line in lines:
                out.append(f"{rel}:{line}: this decode can ignore the image's orientation flag; decode with "
                           "`CGImageSourceCreateThumbnailAtIndex` and `kCGImageSourceCreateThumbnailWithTransform: true`, "
                           f"or add `({path.name!r}, {name!r})` to ALLOWED in scripts/check-image-decodes.py with why it is safe")
        elif allowed[0] != len(lines):
            out.append(f"{rel}: {len(lines)} decode(s) in {name}, lines {', '.join(map(str, lines))}; ALLOWED in "
                       f"scripts/check-image-decodes.py says {allowed[0]}. Give the new decode its reason there, or correct the count")
    for match in THUMBNAIL.finditer(code):
        found = holder(funcs, match.start())
        scope = (found[1], found[2]) if found else (0, len(code))
        options = options_text(code, match, scope)
        line = agent_folders.line_of(text, match.start())
        if options is None:
            out.append(f"{rel}:{line}: cannot read this thumbnail's options; pass a dictionary literal or a "
                       "`let` of one in the same function, with `kCGImageSourceCreateThumbnailWithTransform: true`")
        elif not TRANSFORM_ON.search(options):
            out.append(f"{rel}:{line}: this thumbnail does not set `kCGImageSourceCreateThumbnailWithTransform: true`, "
                       "so it ignores the image's orientation flag")
    return out


def main():
    repo = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else HERE.parent)
    problems, seen = [], {}
    for path in sorted(repo.glob("Sources/**/*.swift")):
        problems += problems_in(path, repo, seen)
    for file, name in sorted(set(ALLOWED) - set(seen)):
        problems.append(f"scripts/check-image-decodes.py: {name} in {file} is allowed to decode as stored but "
                        "makes no such decode; take it out of ALLOWED")
    for problem in problems:
        print(problem, file=sys.stderr)
    if problems:
        print(f"image decodes: {len(problems)} problem(s)", file=sys.stderr)
        return 1
    print(f"image decodes: {sum(seen.values())} decode(s) in {len(seen)} allowed function(s)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
