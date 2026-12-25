#!/usr/bin/env python3
"""Fails when code in `Sources/` loads Metal's default library with no bundle.

`device.makeDefaultLibrary()` reads the main bundle's shaders. In a unit test the main bundle is
xctest's, which holds none, so every gel drew nothing. `makeDefaultLibrary(bundle:)` with
`Bundle(for:)` of one of the app's own types reads the bundle that holds the shaders in both the
app and the tests (`docs/rules/build-and-checks.md`).

Comments and strings are not read. `scripts/build.sh --test` runs this before the build. Pass a
repository folder to check another checkout. Exit status 1 lists each problem as `file:line: ...`.
"""
import importlib.util
import pathlib
import re
import sys

HERE = pathlib.Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("agent_folders", HERE / "check-agent-folders.py")
agent_folders = importlib.util.module_from_spec(spec)
spec.loader.exec_module(agent_folders)

NO_BUNDLE = re.compile(r"\bmakeDefaultLibrary\s*\(\s*\)")


def bundleless_calls(text):
    """The line of each `makeDefaultLibrary()` in the code, outside comments and strings."""
    code = agent_folders.code_only(text)
    for match in NO_BUNDLE.finditer(code):
        yield agent_folders.line_of(text, match.start())


def main():
    repo = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else HERE.parent)
    problems, files = [], 0
    for path in sorted(repo.glob("Sources/**/*.swift")):
        files += 1
        for line in bundleless_calls(path.read_text()):
            problems.append(f"{path.relative_to(repo)}:{line}: makeDefaultLibrary() reads the main bundle, "
                            "which holds no shaders in a unit test; use "
                            "makeDefaultLibrary(bundle: Bundle(for: <one of our types>.self))")
    for problem in problems:
        print(problem, file=sys.stderr)
    if problems:
        print(f"metal libraries: {len(problems)} problem(s)", file=sys.stderr)
        return 1
    print(f"metal libraries: no makeDefaultLibrary() without a bundle in {files} file(s)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
