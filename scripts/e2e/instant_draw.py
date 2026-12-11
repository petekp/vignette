"""The end-to-end scenarios for Instant Draw, which opens a new capture straight in the editor."""
import os
import subprocess
import time

from e2e import PROBE, Failed
from steps import card_for, close_editor, needs_input, start, wait_editor


def instant_draw(app):
    """With Instant Draw on, a new capture goes to the clipboard and opens straight in the editor.
    Closed without a drawing or a notice, it leaves the corner at once rather than landing there.

    That is the lone thumbnail's fly-away (`ThumbnailController.leavesAtOnce`)."""
    app.write_settings(annotateOnCapture=True)
    start(app)
    offset = app.log_size()
    path = app.image('Screenshot instant.png', folder=app.watch)
    name = os.path.basename(path)
    app.wait_log('[watcher] copied', offset, also=name)
    pasted = os.path.join(app.folder, 'captured.png')
    subprocess.run([PROBE, 'pasteboard', 'data', 'public.png', pasted], check=True)
    with open(pasted, 'rb') as a, open(path, 'rb') as b:
        if a.read() != b.read():
            raise Failed(f'the pasteboard does not hold {name} after it landed')
    app.report.step('the capture went to the clipboard as it landed')
    s = wait_editor(app, offset)
    if os.path.realpath(s['annotator']['current'] or '') != os.path.realpath(path):
        raise Failed(f"the editor opened {s['annotator']['current']}, not {name}")
    if (card := card_for(s, path)) is not None and not card['out']:
        raise Failed(f'{name} waits in the corner while it is in the editor: {card}')
    app.report.step('the capture opened straight in the editor')
    app.command('cancel')
    # A card that landed would be back in the stack at once and stay for thumbnailSeconds.
    end = time.monotonic() + 2
    while time.monotonic() < end:
        s = app.state()
        if (card := card_for(s, path)) is not None:
            raise Failed(f'{name} came back to the corner after the editor closed with nothing to show: {card}')
        time.sleep(0.1)
    if s['stack']['visible'] or s['annotator']['windowVisible']:
        raise Failed(f"after cancel: stack visible={s['stack']['visible']}, editor visible={s['annotator']['windowVisible']}")
    app.report.step('closed with nothing to show, it left the corner at once')



@needs_input
def capture_origin(app):
    """With Instant Draw on, a selection taken with macOS's capture overlay flies into the editor
    from the rect it was taken from: the rect macOS records on the file, or, when it records none,
    the poll that ⌘⇧ starts, since the overlay keeps the drag itself from every other app. The
    second capture has its metadata taken off before it reaches the folder, so the poll finds it."""
    app.write_settings(annotateOnCapture=True)
    start(app)

    def select(path, x1, y1, x2, y2):
        app.input('chord', 55, 56)
        capture = subprocess.Popen(['screencapture', '-i', '-x', path])
        try:
            # Nothing outside says when the overlay is up: it is in no window list and leaves the
            # system cursor as it was. A drag it misses selects text in the front app, and the file
            # never comes.
            time.sleep(0.8)
            if capture.poll() is not None:
                raise Failed('screencapture -i ended before the drag')
            app.input('glidedrag', x1, y1, x2, y2, 0.5)
            capture.wait(timeout=10)
        finally:
            if capture.poll() is None:
                capture.kill()
        # The point under the release is inside the capture, so it is one point wider and taller.
        return f'[{x1}, {y1}, {x2 - x1 + 1}, {y2 - y1 + 1}]'

    def opened_from(name, expected, offset, source=None):
        found = app.wait_log('[origin] selection', offset, also=name)
        if expected not in found:
            raise Failed(f'the capture was found at {found.split(name)[-1].strip()}, not {expected}')
        if source and f'from={source}' not in found:
            raise Failed(f'the capture was found by {found.split(" from=")[-1]}, not the {source}')
        app.report.step(f'the selection was found {found[found.index(" from="):].strip()}', detail=expected)
        line = app.wait_log('[annotate] from capture', offset, also=name)
        if expected not in line:
            raise Failed(f'the flight started at {line}, not {expected}')
        app.wait_log('[annotate] takes events', offset)
        s = app.state()
        if not (s['annotator'].get('current') or '').endswith(name):
            raise Failed(f"the editor has {s['annotator'].get('current')}, not {name}")
        app.report.step('the editor opened from the captured rect')
        close_editor(app)

    name = 'Screenshot origin.png'
    offset = app.log_size()
    expected = select(os.path.join(app.watch, name), 200, 150, 720, 410)
    opened_from(name, expected, offset)

    name = 'Screenshot origin poll.png'
    held = os.path.join(app.home, 'held')
    os.makedirs(held, exist_ok=True)
    offset = app.log_size()
    expected = select(os.path.join(held, name), 260, 200, 640, 420)
    subprocess.run(['xattr', '-c', os.path.join(held, name)], check=True)
    os.rename(os.path.join(held, name), os.path.join(app.watch, name))
    opened_from(name, expected, offset, source='poll')
