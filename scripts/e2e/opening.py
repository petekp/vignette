"""The end-to-end scenarios for an agent's push and a card opening in the editor: Draw on a pushed
card, and Return through several images."""
import json
import os
import subprocess
import time
import urllib.parse

from e2e import AGENT, PROBE, Failed, pixels
from steps import (
    KEY_RETURN, card_for, check_marks_drawn, close_editor, needs_input, open_editor, push, rendering_path,
    start, wait_editor,
)


def agent_push(app):
    """An agent's push shows a card with its marks, drawn in the agent's colour.

    A colour the agent names is ignored and logged, and Copy (`copy-annotated`) renders the marks
    with the white edge over the screenshot's own pixels."""
    start(app)
    offset = app.log_size()
    marks = [{'type': 'rectangle', 'x': 0.1, 'y': 0.1, 'w': 0.3, 'h': 0.3, 'color': 'red'},
             {'type': 'arrow', 'x': 0.6, 'y': 0.7, 'x2': 0.45, 'y2': 0.35},
             {'type': 'text', 'x': 0.55, 'y': 0.75, 'text': 'this column overflows'}]
    copy, detail = push(app, marks)
    if 'marks=3' not in detail:
        raise Failed(f'add did not join 3 marks: {detail}')
    app.report.step('add joined 3 marks', detail=detail)
    app.wait_log('[marks] color ignored', offset)
    app.report.step("the agent's colour was ignored and logged")
    s = app.wait_state(lambda s: (c := card_for(s, copy)) is not None and c['drawing'] and c['agent'] == 'claude',
                       'a card with the drawing and the agent')
    card = card_for(s, copy)
    app.report.step('the card names the agent and has the drawing')
    time.sleep(0.6)
    app.capture(card['frame'], 'card')
    detail = app.command('copy-annotated', app.file_query(copy), timeout=30)
    if '1 with annotations' not in detail:
        raise Failed(f'copy-annotated: {detail}')
    rendering = rendering_path(detail)
    if not os.path.exists(rendering):
        raise Failed(f'no {os.path.basename(rendering)}')
    app.report.image(rendering)
    check_marks_drawn(app, rendering, (160, 100, 480, 300), AGENT, 'agent')
    _, before = pixels(copy, [(400, 250)])
    _, after = pixels(rendering, [(400, 250)])
    if before != after:
        raise Failed(f"the rendering changed the screenshot's pixels inside the mark: {before} → {after}")
    types = subprocess.run([PROBE, 'pasteboard', 'types'], capture_output=True, text=True).stdout
    if 'public.file-url' not in types:
        raise Failed(f'the pasteboard does not hold the rendering: {types}')
    app.report.step('Copy put the rendering on the pasteboard')
    # A rendering is an immutable result (docs/adr/0018): copying the drawing again after it changed
    # writes a second file and leaves the first, which another app may still be reading, as it was.
    with open(rendering, 'rb') as f:
        first = f.read()
    marks_path = os.path.join(app.folder, 'more-marks.json')
    with open(marks_path, 'w') as f:
        json.dump([{'type': 'ellipse', 'x': 0.6, 'y': 0.2, 'w': 0.2, 'h': 0.2}], f)
    detail = app.command('add', app.file_query(copy) + '&agent=claude&marks=' + urllib.parse.quote(marks_path, safe=''))
    if 'marks=1' not in detail:
        raise Failed(f'add did not join 1 mark to the drawing: {detail}')
    second = rendering_path(app.command('copy-annotated', app.file_query(copy), timeout=30))
    if second == rendering or not os.path.exists(second):
        raise Failed(f'the second Copy wrote {second}, not a new file beside {rendering}')
    with open(rendering, 'rb') as f:
        if f.read() != first:
            raise Failed(f'the second Copy changed {os.path.basename(rendering)}')
    with open(second, 'rb') as f:
        if f.read() == first:
            raise Failed('the second rendering is the first one again, without the joined mark')
    app.report.step('a second Copy writes a new file and leaves the first as it was',
                    detail=os.path.basename(second))
    app.command('dismiss')



def annotate_open(app):
    """Draw opens the editor on a pushed card with the agent's marks, and the bar offers Copy
    alone when no session is listening.

    Copy alone is also what shows that the test launch listed none of the person's Codex threads. A
    push to the image while it is open joins the editor's drawing and is there when it opens again."""
    start(app)
    copy, _ = push(app, [{'type': 'rectangle', 'x': 0.2, 'y': 0.2, 'w': 0.2, 'h': 0.2},
                         {'type': 'text', 'x': 0.5, 'y': 0.5, 'text': 'look here'}])
    s = open_editor(app, copy)
    marks = s['editor']['marks']
    if len(marks) != 2 or not all(m.get('agent') for m in marks):
        raise Failed(f"the editor has {marks}, not the agent's two marks")
    app.report.step("the editor has the agent's marks")
    s = app.wait_state(lambda s: (s['annotator'].get('offer') or {}).get('listed'), 'the session list', timeout=15)
    offer = s['annotator']['offer']
    if offer.get('kind') != 'copy':
        raise Failed(f'the bar offers {offer}; a test launch with no fake session should offer Copy alone')
    app.report.step('the bar offers Copy alone', detail=json.dumps(offer))
    frame = s['annotator']['frame']
    toolbar = s['annotator']['toolbar'] or frame
    top, bottom = min(frame[1], toolbar[1]), max(frame[1] + frame[3], toolbar[1] + toolbar[3])
    app.capture([frame[0] - 20, top - 20, frame[2] + 40, bottom - top + 40], 'editor')
    # A push to the image open in the editor joins the open drawing. The editor writes its drawing
    # again when it closes, so a push written only to the file would be gone at the next open.
    marks_path = os.path.join(app.folder, 'more-marks.json')
    with open(marks_path, 'w') as f:
        json.dump([{'type': 'ellipse', 'x': 0.6, 'y': 0.2, 'w': 0.2, 'h': 0.2}], f)
    detail = app.command('add', app.file_query(copy) + '&agent=claude&marks=' + urllib.parse.quote(marks_path, safe=''))
    if 'marks=1' not in detail:
        raise Failed(f'add did not join 1 mark to the open drawing: {detail}')
    s = app.wait_state(lambda s: len(s['editor']['marks']) == 3, "the pushed mark in the open editor")
    app.report.step('a push joins the open drawing', detail=detail)
    close_editor(app)
    s = open_editor(app, copy)
    if [m['type'] for m in s['editor']['marks']] != ['rectangle', 'text', 'ellipse']:
        raise Failed(f"reopened, the editor has {s['editor']['marks']}, not the two marks and the pushed one")
    app.report.step('the pushed mark is still there when the editor opens again')
    close_editor(app)



@needs_input
def annotate_queue(app):
    """Return advances through three images with the dim still up and each completed card copied.
    Cancellation ends a second run while two images are waiting."""
    start(app)
    paths = []
    for name in ['Screenshot q1.png', 'Screenshot q2.png', 'Screenshot q3.png']:
        paths.append(app.image(name, folder=app.watch))
        time.sleep(0.8)
    app.wait_state(lambda s: all(card_for(s, p) for p in paths), 'the three captures in the corner')
    offset = app.log_size()
    detail = app.command('annotate', app.file_query(*paths))
    app.report.step('annotate three', detail=detail)
    s = wait_editor(app, offset)
    queued = [os.path.realpath(p) for p in s['stack']['queue']]
    if queued != [os.path.realpath(p) for p in paths[1:]]:
        raise Failed(f'the queue is {queued}, not the other two files in order')

    for index in (1, 2):
        name = os.path.basename(paths[index])
        offset = app.log_size()
        app.keys('annotator', 'key', KEY_RETURN)
        line = app.wait_log('[annotate] next', offset, timeout=10, also=name)
        # Between two files the run goes on: the dim stays up and the focus stays with Vignette.
        if not app.state()['dim']['visible']:
            raise Failed(f'the dim went down while {name} was on its way in')
        s = wait_editor(app, offset)
        if not (s['annotator']['current'] or '').endswith(name):
            raise Failed(f"the editor has {s['annotator']['current']}, not {name}")
        if 'endRun' in app.log_since(offset):
            raise Failed(f'the run ended before {name} opened')
        done = card_for(s, paths[index - 1])
        if not (done and done['copied']):
            raise Failed(f'{os.path.basename(paths[index - 1])} came home without its Copied notice: {done}')
        app.report.step(f'Return opened {name}', detail=line.split('] ', 1)[1])

    offset = app.log_size()
    close_editor(app)
    s = app.wait_state(lambda s: not s['dim']['visible'], 'the dim going down')
    if s['stack']['queue'] or s['transition']['isActive']:
        raise Failed(f"the run is still going after cancellation: queue={s['stack']['queue']} {s['transition']}")
    app.wait_log('endRun', offset, timeout=5)
    app.report.step('cancellation ended the completed list')

    offset = app.log_size()
    app.command('annotate', app.file_query(*paths))
    s = wait_editor(app, offset)
    if os.path.realpath(s['annotator']['current'] or '') != os.path.realpath(paths[0]):
        raise Failed(f"the second run opened {s['annotator']['current']}, not its first file")
    queued = [os.path.realpath(p) for p in s['stack']['queue']]
    if queued != [os.path.realpath(p) for p in paths[1:]]:
        raise Failed(f'the second run has no waiting list to cancel: {queued}')
    offset = app.log_size()
    close_editor(app)
    s = app.wait_state(lambda s: not s['dim']['visible'], 'the dim going down after cancelling the waiting list')
    if s['stack']['queue'] or s['transition']['isActive'] or s['annotator']['current']:
        raise Failed(f"cancellation left the second run open: queue={s['stack']['queue']} {s['transition']}")
    app.wait_log('endRun', offset, timeout=5)
    if '[annotate] next' in app.log_since(offset):
        raise Failed('cancellation opened a waiting image')
    app.report.step('cancellation dropped the two waiting images and ended the run')
    app.command('dismiss')
