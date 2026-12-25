"""Steps the end-to-end scenarios share: starting the test copy, pushing and opening a card, drawing a
box, and checking a rendering's marks. A scenario marked `needs_input` posts keys or clicks, gated on
the test copy's own state, and runs only with `e2e.py run --input`."""
import json
import os
import time
import urllib.parse

from e2e import Failed, color_near, pixels

KEY_A, KEY_R, KEY_RETURN = 0, 15, 36
KEY_TAB, KEY_SPACE = 48, 49
KEY_EQUALS, KEY_MINUS, KEY_ZERO = 24, 27, 29



def needs_input(scenario):
    scenario.needs_input = True
    return scenario



def rendering_path(detail):
    try:
        paths, _ = json.JSONDecoder().raw_decode(detail.split('files=', 1)[1])
    except (IndexError, ValueError) as error:
        raise Failed(f'no rendering path in {detail}') from error
    if not isinstance(paths, list) or len(paths) != 1 or not isinstance(paths[0], str) or not os.path.isabs(paths[0]):
        raise Failed(f'expected one absolute rendering path in {detail}')
    return paths[0]



def start(app, grace=0, **env):
    """Launches the test copy. Send's grace period is 0 unless a scenario is about it, so the
    scenarios that send do not wait for their line."""
    app.prepare(ui={'sendGraceSeconds': grace})
    line = app.launch(**env)
    app.report.step('launched', detail=line.split('] ', 1)[1])



def push(app, marks=None, name='Checkout at 1600.png', agent='claude'):
    """An agent's push through `add`, optionally with marks. Returns the copy's path in the watch
    folder and the command's detail."""
    source = app.image(name)
    query = app.file_query(source) + f'&agent={agent}'
    if marks is not None:
        marks_path = os.path.join(app.folder, 'marks.json')
        with open(marks_path, 'w') as f:
            json.dump(marks, f)
        query += '&marks=' + urllib.parse.quote(marks_path, safe='')
    detail = app.command('add', query)
    copy = os.path.join(app.watch, detail.split(' marks=')[0].split(' agent=')[0].strip())
    if not os.path.exists(copy):
        copy = os.path.join(app.watch, name)
    if not os.path.exists(copy):
        raise Failed(f'add answered {detail!r} but {name} is not in the watch folder')
    return copy, detail



def card_for(s, path):
    return next((c for c in s['stack']['cards'] if os.path.realpath(c['file']) == os.path.realpath(path)), None)



def open_editor(app, path):
    offset = app.log_size()
    detail = app.command('annotate', app.file_query(path))
    app.report.step('annotate', detail=detail)
    return wait_editor(app, offset)



def click_to_open(app, path):
    """Opens the editor as a person does, with a click on the card in the corner, so a run covers
    the click, the flight and the handover of the keys to Vignette."""
    name = os.path.basename(path)
    s = app.wait_state(lambda s: s['stack']['visible'] and (card_for(s, path) or {}).get('frame'), f'{name} in the corner')
    # The corner never takes the keys, so the gate is this copy's own card, read in the same step.
    x, y, w, h = card_for(s, path)['frame']
    app.input('glide', round(x + w / 2), round(y + h / 2), 0.4)
    s = app.wait_state(lambda s: (s['stack']['hovered'] or '').endswith(name), 'the card being hovered', timeout=3)
    card = card_for(s, path)
    if card is None or card['frame'] is None:
        raise Failed(f'{name} left the corner before the click')
    x, y, w, h = card['frame']
    offset = app.log_size()
    app.input('click', round(x + w / 2), round(y + h / 2))
    app.report.step('clicked the card', detail=name)
    return wait_editor(app, offset)



def wait_editor(app, offset):
    app.wait_log('[annotate] loaded', offset, timeout=10)
    line = app.wait_log('[annotate] takes events', offset, timeout=10)
    if 'reached=true' not in line:
        raise Failed(f'the editor never took presses: {line}')
    # The keys go to the image, or to the bar's message field when the bar offers a session; the
    # field can also take them later, when the session list answers (`field_has_keys`).
    s = app.wait_state(lambda s: s['annotator']['windowVisible'] and s['editor']['open']
                       and (s['annotator']['key'] or s['annotator']['toolbarKey']),
                       'the editor coming up and taking the keys')
    app.report.step('editor up and key', detail=line.split('] ', 1)[1])
    return s



def field_has_keys(app, session):
    """Waits for the bar to offer Send to `session`. Its message field then holds the keys, since
    nothing has reached the image yet."""
    app.wait_state(lambda s: (s['annotator'].get('offer') or {}).get('session') == session, 'Send to the fake session')
    s = app.wait_state(lambda s: s['annotator']['toolbarKey'] and s['annotator']['toolbarFocus'] == 'message',
                       'the message field taking the keys', timeout=3)
    app.report.step('the message field took the keys as the image opened')
    return s



def close_editor(app):
    app.command('cancel')
    app.wait_state(lambda s: not s['annotator']['windowVisible'], 'the editor closing')
    app.report.step('editor closed')



def scan_row(png, y, x0, x1):
    size, colors = pixels(png, [(x, y) for x in range(x0, x1)])
    return [colors.get((x, y)) for x in range(x0, x1)]



def check_marks_drawn(app, png, rect, rgb, who):
    """The rectangle's left edge, `rect` in the image's px, is drawn in `rgb` with the white edge
    beside it, and the middle of the rectangle is the screenshot's own pixels."""
    x, y, w, h = rect
    row = scan_row(png, y + h // 2, max(0, x - 20), x + 20)
    if not any(c and color_near(c, rgb) for c in row):
        raise Failed(f"no {who} colour across the rectangle's left edge in {os.path.basename(png)}: {row}")
    if not any(c and color_near(c, (255, 255, 255), 30) for c in row):
        raise Failed(f"no white edge beside the rectangle in {os.path.basename(png)}: {row}")
    app.report.step(f'the rendering has the {who} colour and the white edge')



def draw_box(app, s, arrow=False):
    """Draws a rectangle in the middle of the open editor's frame. With the keys in the editor it
    picks the rectangle tool first. With them in the message field, which took them as the image
    opened, the drag is the first press, as a person's would be: it draws with the rectangle, the
    tool an image opens with, and takes the keys back to the image. `arrow` types A in the field
    first, which picks the arrow rather than starting the message, so the drag draws an arrow."""
    x, y, w, h = s['annotator']['frame']
    from_field = s['annotator']['toolbarKey']
    if from_field:
        app.require_key(s, 'toolbar')
        if s['annotator'].get('tool') != 'rectangle':
            raise Failed(f"the image opened with the {s['annotator'].get('tool')} tool, not the rectangle")
        if arrow:
            app.keys('toolbar', 'key', KEY_A)
            s = app.wait_state(lambda s: s['annotator'].get('tool') == 'arrow', 'A in the message field picking the arrow', timeout=3)
            app.require_key(s, 'toolbar')
    else:
        app.require_key(s, 'annotator')
        app.keys('annotator', 'key', KEY_R)
        app.wait_state(lambda s: s['annotator'].get('tool') == 'rectangle', 'the rectangle tool')
        s = app.state()
        app.require_key(s, 'annotator')
    app.input('glidedrag', round(x + w * 0.3), round(y + h * 0.3), round(x + w * 0.6), round(y + h * 0.6), 0.5)
    s = app.wait_state(lambda s: len(s['editor']['marks']) == 1, 'the box being drawn')
    if from_field:
        s = app.wait_state(lambda s: s['annotator']['key'] and not s['annotator']['toolbarKey'], 'the image taking the keys')
        drawn = s['editor']['marks'][0]['type']
        if drawn != ('arrow' if arrow else 'rectangle'):
            raise Failed(f'the first press drew a {drawn}')
        app.report.step(f'the first press drew a {drawn} and took the keys from the message field')
    else:
        app.report.step('drew a box')
    return s



def capture_sent_card(app, path, name):
    """The card that was sent, with its mark, into the report: the lone thumbnail comes back to say
    what happened, and its mark is up once it has landed."""
    app.wait_state(lambda s: any(c['file'] == path and not c['out'] for c in s['stack']['cards']), 'the sent card back')
    time.sleep(1)
    card = next(c for c in app.state()['stack']['cards'] if c['file'] == path)
    x, y, w, h = card['frame']
    app.capture([x - 10, y - 10, w + 20, h + 20], name)
