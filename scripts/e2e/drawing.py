"""The end-to-end scenarios for drawing in the editor and keeping what was drawn: Return's copy of a
drawn box, the zoom keys, moving an agent's mark, and a rename that keeps the drawing."""
import os
import subprocess
import time
import urllib.parse

from e2e import PERSON, PROBE, Failed
from steps import (
    KEY_EQUALS, KEY_MINUS, KEY_RETURN, KEY_ZERO, check_marks_drawn, click_to_open, close_editor, draw_box,
    needs_input, push, rendering_path, start,
)


@needs_input
def draw_and_done(app):
    """Return copies a rendering of a drawn box in the person's colour. The pasteboard's PNG
    and file URL match that rendering."""
    start(app)
    path = app.image('Screenshot draw.png', folder=app.watch)
    time.sleep(1)
    s = click_to_open(app, path)
    s = draw_box(app, s)
    mark = s['editor']['marks'][0]['frame']
    offset = app.log_size()
    app.keys('annotator', 'key', KEY_RETURN)
    line = app.wait_log('[annotate] done', offset, timeout=15)
    rendering = rendering_path(line)
    if not os.path.exists(rendering):
        raise Failed(f'no rendering after Return: {line}')
    app.report.image(rendering)
    check_marks_drawn(app, rendering, [round(v) for v in mark], PERSON, 'person')
    pasted_png = os.path.join(app.folder, 'done-pasteboard.png')
    pasted_url = os.path.join(app.folder, 'done-pasteboard-url.txt')
    subprocess.run([PROBE, 'pasteboard', 'data', 'public.png', pasted_png], check=True)
    subprocess.run([PROBE, 'pasteboard', 'data', 'public.file-url', pasted_url], check=True)
    with open(pasted_png, 'rb') as pasted, open(rendering, 'rb') as rendered:
        if pasted.read() != rendered.read():
            raise Failed('Return put different PNG bytes on the pasteboard from its rendering')
    with open(pasted_url, encoding='utf-8') as pasted:
        file_url = urllib.parse.urlsplit(pasted.read())
    if file_url.scheme != 'file' or file_url.netloc not in ('', 'localhost') or file_url.query or file_url.fragment:
        raise Failed('Return put an invalid file URL on the pasteboard')
    if os.path.realpath(urllib.parse.unquote(file_url.path)) != os.path.realpath(rendering):
        raise Failed('Return put a different file URL on the pasteboard from its rendering')
    app.report.step('Return copied the rendering as PNG bytes and its file URL')



@needs_input
def zoom_keys(app):
    """The zoom keys move the editor's frame once the flight has landed: Cmd+Minus at the fitted
    size moves nothing, Cmd+Plus grows the frame, and Cmd+0 brings it back to where it opened."""
    start(app)
    path = app.image('Screenshot zoom.png', folder=app.watch)
    time.sleep(1)
    click_to_open(app, path)
    s = app.wait_state(lambda s: s['annotator']['zoomPhase'] == 'landed', 'the flight landing')
    fitted = s['annotator']['frame']
    app.keys('annotator', 'key', KEY_MINUS, 'cmd')
    time.sleep(0.5)
    s = app.state()
    if s['annotator']['zoomLevel'] != 1 or s['annotator']['frame'] != fitted:
        raise Failed(f"Cmd+Minus at the fit moved the frame to {s['annotator']['frame']} at {s['annotator']['zoomLevel']}")
    app.report.step('Cmd+Minus at the fitted size moves nothing')
    for _ in range(2):
        app.keys('annotator', 'key', KEY_EQUALS, 'cmd')
    s = app.wait_state(lambda s: abs(s['annotator']['zoomLevel'] - 1.5625) < 1e-6, 'two zoom steps settling')
    grown = s['annotator']['frame']
    if grown[2] <= fitted[2] or grown[3] <= fitted[3]:
        raise Failed(f'the frame did not grow: {fitted} to {grown}')
    app.report.step('Cmd+Plus twice grows the frame', detail=f'{fitted} to {grown}')
    app.keys('annotator', 'key', KEY_ZERO, 'cmd')
    app.wait_state(lambda s: s['annotator']['zoomLevel'] == 1 and s['annotator']['frame'] == fitted, 'Cmd+0 back to the fitted frame')
    app.report.step('Cmd+0 brings the frame back to where it opened')
    close_editor(app)



def to_screen(s, image_width, px):
    """A point of the image, in px, on screen, for the editor at its fitted size."""
    x, y, w, h = s['annotator']['frame']
    k = w / image_width
    return round(x + px[0] * k), round(y + px[1] * k)



@needs_input
def agent_marks_editable(app):
    """A person can select an agent's mark with a click and move it by dragging."""
    start(app)
    copy, _ = push(app, [{'type': 'rectangle', 'x': 0.25, 'y': 0.25, 'w': 0.3, 'h': 0.3}])
    s = click_to_open(app, copy)
    mark = s['editor']['marks'][0]
    if not mark.get('agent'):
        raise Failed(f"the pushed mark is not the agent's: {mark}")
    x, y, w, h = mark['frame']
    edge = to_screen(s, 1600, (x, y + h / 2))
    app.require_key(app.state(), 'annotator')
    app.input('glide', *edge, 0.3)
    app.input('click', *edge)
    s = app.wait_state(lambda s: s['editor']['selection'] == [0], "the agent's mark being selected", timeout=3)
    app.report.step("a click on the agent's rectangle selects it")
    app.require_key(s, 'annotator')
    app.input('glidedrag', *edge, edge[0] + 80, edge[1] + 40, 0.5)
    s = app.wait_state(lambda s: s['editor']['marks'][0]['frame'][0] > x + 20, "the agent's mark moving", timeout=3)
    moved = s['editor']['marks'][0]
    app.report.step('a drag moves it', detail=f"x {round(x)} → {round(moved['frame'][0])}, agent={moved.get('agent')}")
    close_editor(app)



def rename_keeps_drawing(app):
    """A file renamed inside the watch folder keeps its card and its drawing under the new name,
    and the rename is neither a removal nor a new capture."""
    start(app)
    copy, _ = push(app, [{'type': 'rectangle', 'x': 0.1, 'y': 0.1, 'w': 0.3, 'h': 0.3}])

    def named(s, name):
        return next((c for c in s['stack']['cards'] if os.path.basename(c['file']) == name), None)

    s = app.wait_state(lambda s: (c := named(s, os.path.basename(copy))) is not None and c['drawing'],
                       'a card with the drawing')
    count = len(s['stack']['cards'])
    drawings = len(s['drawings'])
    current = copy
    for label, name in [('renamed', 'Renamed checkout.png'), ('case-only renamed', 'RENAMED CHECKOUT.png')]:
        offset = app.log_size()
        target = os.path.join(app.watch, name)
        os.rename(current, target)
        old_name = os.path.basename(current)
        app.wait_log('[watcher] renamed', offset)
        s = app.wait_state(lambda s: (c := named(s, name)) is not None and c['drawing']
                           and (old_name == name or named(s, old_name) is None),
                           f'the card with its drawing under the {label} name')
        if len(s['stack']['cards']) != count or len(s['drawings']) != drawings:
            raise Failed(f'{label}: {count} cards and {drawings} drawings became '
                         f'{len(s["stack"]["cards"])} and {len(s["drawings"])}')
        time.sleep(1.0)
        log = app.log_since(offset)
        if '[watcher] new' in log or '[watcher] removed' in log:
            raise Failed(f'{label}: the watcher reported a capture or a removal')
        app.report.step(f'{label}: the card keeps its drawing', detail=name)
        current = target
    app.command('dismiss')
