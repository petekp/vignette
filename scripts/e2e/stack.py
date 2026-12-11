"""The end-to-end scenarios for the stack in the corner: Copy, Stitch, selecting, a card's place,
and Esc."""
import os
import shutil
import subprocess
import time

from e2e import PROBE, Failed
from steps import card_for, click_to_open, close_editor, needs_input, push, start


def pasteboard_types():
    out = subprocess.run([PROBE, 'pasteboard', 'types'], capture_output=True, text=True, check=True).stdout.splitlines()
    return out[1].split() if len(out) > 1 else []



def copy_types(app):
    """Copy puts a capture's own bytes on the pasteboard under its own type: a JPEG as
    public.jpeg, a PNG as public.png."""
    start(app)
    for name, uti in [('Screenshot copy.jpg', 'public.jpeg'), ('Screenshot copy.png', 'public.png')]:
        path = app.image(name, folder=app.watch)
        time.sleep(1)
        app.command('copy', app.file_query(path))
        types = pasteboard_types()
        if uti not in types or (uti == 'public.png' and 'public.jpeg' in types):
            raise Failed(f'copying {name} put {types} on the pasteboard')
        out = os.path.join(app.folder, 'pasted.' + name.rsplit('.', 1)[1])
        subprocess.run([PROBE, 'pasteboard', 'data', uti, out], check=True)
        if open(out, 'rb').read() != open(path, 'rb').read():
            raise Failed(f"the {uti} on the pasteboard is not {name}'s own bytes")
        app.report.step(f'{name} copies as its own {uti} bytes', detail=' '.join(types))
    app.command('dismiss')



def stitch(app):
    """Stitch makes one image from two and puts it in the watch folder."""
    start(app)
    a = app.image('Screenshot a.png', folder=app.watch)
    b = app.image('Screenshot b.png', 1200, 900, folder=app.watch)
    time.sleep(1)
    detail = app.command('stitch', app.file_query(a, b), timeout=30)
    out = detail.split(' from ')[0]
    if not os.path.exists(out) or '2 images' not in detail:
        raise Failed(f'stitch: {detail}')
    app.report.image(out)
    app.report.step('stitched', detail=detail)
    # With no stack showing, the stitched card comes up wearing the Copied notice.
    app.wait_state(lambda s: (c := card_for(s, out)) is not None and c['copied'], 'the stitched card with its Copied notice')
    app.report.step('the stitched card shows the Copied notice')
    app.command('dismiss')



@needs_input
def corner_select(app):
    """Two captures share the corner. Hovering one shows its selection circle, and a click on the
    circle makes the corner the stack, with the card selected and the strip out."""
    start(app)
    app.image('Screenshot one.png', folder=app.watch)
    time.sleep(0.8)
    second = app.image('Screenshot two.png', folder=app.watch)
    s = app.wait_state(lambda s: s['stack']['visible'] and not s['stack']['isStack'] and len(s['stack']['cards']) == 2,
                       'both captures in the corner')
    app.report.step('two thumbnails in the corner')
    # The corner never takes the keys, so the gate is this copy's own card, read in the same step.
    card = card_for(s, second)
    if card is None or card['frame'] is None:
        raise Failed(f'no frame for {os.path.basename(second)} in the corner')
    x, y, w, h = card['frame']
    app.input('glide', round(x + w / 2), round(y + h / 2), 0.4)
    s = app.wait_state(lambda s: (s['stack']['hovered'] or '').endswith('Screenshot two.png'), 'the card being hovered', timeout=3)
    app.capture([x - 10, y - 10, w + 20, h + 20], 'corner-hover')
    card = card_for(s, second)
    if card is None or s['stack']['isStack']:
        raise Failed('the corner changed before the click')
    x, y, w, h = card['frame']
    # The circle sits CardView.buttonPad in from the top-left corner, ui.selectionCircleSize across.
    circle = (round(x + 6 + 9.5), round(y + 6 + 9.5))
    app.input('glide', *circle, 0.2)
    app.input('click', *circle)
    s = app.wait_state(lambda s: s['stack']['isStack'] and len(s['stack']['selected']) == 1 and s['stack']['strip'] is not None,
                       'the corner becoming the stack with the card selected', timeout=3)
    if not s['stack']['key']:
        raise Failed('the stack the corner became does not hold the keys')
    app.report.step('a click on the circle makes the corner the stack', detail=f"selected={len(s['stack']['selected'])}")
    app.command('dismiss')



@needs_input
def corner_card_keeps_slot(app):
    """A card opened from a corner of agent cards comes home to its own slot, so the corner keeps
    its order."""
    start(app)
    copies = [push(app, name=f'Agent {c}.png')[0] for c in 'abc']
    s = app.wait_state(lambda s: s['stack']['visible'] and len(s['stack']['cards']) == 3, 'three cards in the corner')
    before = [os.path.basename(c['file']) for c in s['stack']['cards']]
    click_to_open(app, copies[1])
    close_editor(app)
    s = app.wait_state(lambda s: s['transition']['phase'] == 'idle' and not any(c['out'] for c in s['stack']['cards']),
                       'the card back in the corner')
    after = [os.path.basename(c['file']) for c in s['stack']['cards']]
    if after != before:
        raise Failed(f'the corner was {before} and is {after}')
    app.report.step('the card came home to its slot', detail=', '.join(after))
    app.command('dismiss')



@needs_input
def stack_esc_at_press(app):
    """Esc pressed right after the shortcut, while the stack is still listing a large folder, closes
    the stack instead of reaching the app in front."""
    source = app.image('Screenshot source.png', 400, 250)
    for i in range(2500):
        shutil.copy(source, os.path.join(app.watch, f'Screenshot {i:04}.png'))
    start(app)
    s = app.state()
    if s['stack']['visible']:
        raise Failed('the corner is up before the shortcut')
    offset = app.log_size()
    app.input('hotkey', 'ctrl+opt+cmd+9')
    time.sleep(0.03)
    app.input('key', 53)
    line = app.wait_log('[stack] dismissed', offset, timeout=5)
    if 'by=esc' not in line:
        raise Failed(f'the stack closed some other way: {line}')
    app.wait_state(lambda s: not s['stack']['visible'], 'the stack closing')
    held = app.wait_log('[stack] keys held', offset)
    app.report.step('Esc at the press closed the stack', detail=held.split('] ', 1)[1])
