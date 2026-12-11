"""Send's end-to-end scenarios: the target the bar offers, a send and its reply, a message, the
grace period, and a Codex thread that is gone."""
import json
import os
import re
import shutil
import subprocess
import time

from e2e import Failed
from steps import (
    KEY_RETURN, capture_sent_card, click_to_open, close_editor, draw_box, field_has_keys, needs_input,
    open_editor, push, start,
)


def send_target(app):
    """With a fake Claude Code session listening, Send goes to it and to nothing else."""
    session, inbox = app.fake_session('e2e-project')
    start(app)
    copy, _ = push(app, None, name='Settings page.png', agent='codex')
    app.touch_alive(inbox)
    open_editor(app, copy)
    s = app.wait_state(lambda s: (s['annotator'].get('offer') or {}).get('listed'), 'the session list', timeout=15)
    offer = s['annotator']['offer']
    if offer.get('kind') != 'send' or offer.get('session') != session or offer.get('client') != 'claude':
        raise Failed(f'the bar offers {offer}, not Send to the fake session {session}')
    app.report.step('the bar offers Send to the fake session', detail=json.dumps(offer))
    close_editor(app)



def send_target_codex(app):
    """With a Codex thread used just now and no Claude Code session, Send goes to the thread, which
    the bar names by its project. The listing comes from `codex app-server`'s `thread/list`."""
    thread, env = app.fake_codex('e2e-codex-project')
    start(app, **env)
    copy, _ = push(app, None, name='Settings page.png', agent='claude')
    open_editor(app, copy)
    s = app.wait_state(lambda s: (s['annotator'].get('offer') or {}).get('listed'), 'the session list', timeout=15)
    offer = s['annotator']['offer']
    if offer.get('kind') != 'send' or offer.get('session') != thread or offer.get('client') != 'codex' \
            or offer.get('project') != 'e2e-codex-project':
        raise Failed(f'the bar offers {offer}, not Send to the fake Codex thread {thread}')
    app.report.step('the bar offers Send to the Codex thread', detail=json.dumps(offer))
    listings = [c for c in app.codex_calls('app-server') if c.get('answered') == 'thread/list']
    if not listings:
        raise Failed(f'codex was never asked for its threads: {app.codex_calls()}')
    app.report.step('the threads came from codex app-server', detail=f'{len(listings)} listings')
    close_editor(app)



@needs_input
def send_and_reply(app):
    """Send puts one request line in a fake Claude Code session's inbox, and a reply through the
    skill's helper comes back as a card. The helper refuses a ticket other than the one beside the
    image."""
    session, inbox = app.fake_session('e2e-project')
    start(app)

    def delivered():
        end = time.monotonic() + 10
        while not app.lines_in(inbox) and time.monotonic() < end:
            time.sleep(0.1)
        lines = app.lines_in(inbox)
        if len(lines) != 1:
            raise Failed(f'the inbox has {lines}')
        app.report.step('one request line in the inbox')
        return open(os.path.join(inbox, lines[0])).read()

    send_then_reply(app, session, delivered, keep_alive=lambda: app.touch_alive(inbox))



@needs_input
def send_and_reply_codex(app):
    """Send hands one request line to `codex queue` for the Codex thread, and a reply through the
    skill's helper comes back as a card, as it does from Claude Code."""
    thread, env = app.fake_codex('e2e-codex-project')
    start(app, **env)

    def delivered():
        queued = app.codex_calls('queue')
        if len(queued) != 1:
            raise Failed(f'codex queue ran {len(queued)} times: {queued}')
        args = queued[0]['args']
        if args[:3] != ['queue', '--thread', thread] or args[3:4] != ['--message']:
            raise Failed(f'codex queue was not given the thread and a message: {args}')
        app.report.step('one codex queue for the thread')
        return args[4]

    send_then_reply(app, thread, delivered)



@needs_input
def send_codex_thread_gone(app):
    """A Codex thread deleted after the bar offered it: the send fails as a thread that is gone,
    not as a failure to retry."""
    thread, env = app.fake_codex('e2e-codex-project')
    start(app, **env)
    path = app.image('Screenshot gone.png', folder=app.watch)
    time.sleep(1)
    click_to_open(app, path)
    draw_box(app, field_has_keys(app, thread))
    with open(os.path.join(app.folder, 'codex', 'gone'), 'w') as f:
        f.write(thread + '\n')
    offset = app.log_size()
    app.keys('annotator', 'key', KEY_RETURN, 'cmd')
    line = app.wait_log('[send] error', offset, timeout=20)
    if 'no-agent' not in line or 'no rollout found' not in line:
        raise Failed(f'the send did not fail as a thread that is gone: {line}')
    app.report.step('the send failed as a thread that is gone', detail=line.strip()[:160])
    capture_sent_card(app, path, 'gone-card')



@needs_input
def send_message(app):
    """The message field beside Send takes the keys as the image opens, and Return there sends the
    image with the typed message ahead of Vignette's own line. The message starts with a tool's
    letter, which the field holds until the next letter shows it began a word."""
    session, inbox = app.fake_session('e2e-project')
    start(app)
    path = app.image('Screenshot message.png', folder=app.watch)
    time.sleep(1)
    app.touch_alive(inbox)
    click_to_open(app, path)
    field_has_keys(app, session)
    message = 'add a border'
    app.keys('toolbar', 'type', message, 40)
    app.touch_alive(inbox)
    offset = app.log_size()
    app.keys('toolbar', 'key', KEY_RETURN)
    app.wait_log('[send] ok', offset, timeout=20)
    end = time.monotonic() + 10
    while not app.lines_in(inbox) and time.monotonic() < end:
        time.sleep(0.1)
    lines = app.lines_in(inbox)
    if len(lines) != 1:
        raise Failed(f'the inbox has {lines}')
    line = open(os.path.join(inbox, lines[0])).read()
    if not line.startswith(f'From the user: {message} [From Vignette: '):
        raise Failed(f'wrong start of the request line: {line[:160]}')
    app.report.step('Return in the field sent the image with the message', detail=line.strip()[:120])
    app.wait_state(lambda s: not s['annotator']['windowVisible'], 'the editor closing after the send')



@needs_input
def send_grace(app):
    """Send's line waits out its grace period: nothing is in the inbox for the first seconds, then
    exactly one line. A send cancelled with `unsend` in that time never reaches the inbox, and the
    screenshot stays."""
    session, inbox = app.fake_session('e2e-project')
    start(app, grace=3)
    for step in ('release', 'cancel'):
        before = app.lines_in(inbox)
        path = app.image(f'Screenshot grace {step}.png', folder=app.watch)
        time.sleep(1)
        app.touch_alive(inbox)
        click_to_open(app, path)
        draw_box(app, field_has_keys(app, session))
        app.touch_alive(inbox)
        offset = app.log_size()
        app.keys('annotator', 'key', KEY_RETURN, 'cmd')
        app.wait_log('[send] waiting 3000ms', offset, timeout=20)
        time.sleep(1)
        if app.lines_in(inbox) != before:
            raise Failed(f'a line reached the inbox during the grace period: {app.lines_in(inbox)}')
        app.report.step('no line in the inbox one second in')
        app.touch_alive(inbox)
        if step == 'cancel':
            app.command('unsend', app.file_query(path))
            app.wait_log('[send] cancelled', offset, timeout=5)
            time.sleep(4)
            if app.lines_in(inbox) != before:
                raise Failed(f'a cancelled send reached the inbox: {app.lines_in(inbox)}')
            if not os.path.exists(path):
                raise Failed('Don\'t send deleted the screenshot')
            app.report.step('Don\'t send: no line, and the screenshot is still there')
        else:
            app.wait_log('[send] ok', offset, timeout=10)
            if len(app.lines_in(inbox)) != len(before) + 1:
                raise Failed(f'the inbox has {app.lines_in(inbox)}')
            app.report.step('one line in the inbox once the grace period ended')



def send_then_reply(app, session, delivered, keep_alive=lambda: None):
    """Opens a capture, draws a box, sends it with Cmd+Return to `session`, which the bar must
    offer, and answers it with a reply through the skill's helper. `delivered` answers the request
    line the agent received."""
    path = app.image('Screenshot send.png', folder=app.watch)
    time.sleep(1)
    keep_alive()
    click_to_open(app, path)
    draw_box(app, field_has_keys(app, session))
    keep_alive()
    offset = app.log_size()
    app.keys('annotator', 'key', KEY_RETURN, 'cmd')
    app.wait_log('[send] ok', offset, timeout=20)
    line = delivered()
    image = re.search(r'"([^"]+/image\.png)"', line)
    if not image:
        raise Failed(f'the request line names no image: {line}')
    app.report.step('the request line names the image', detail=line.strip()[:120])
    ticket = os.path.join(os.path.dirname(image.group(1)), 'ticket.json')
    marks = os.path.join(app.folder, 'reply.json')
    with open(marks, 'w') as f:
        json.dump([{'type': 'text', 'x': 0.1, 'y': 0.1, 'text': 'here'}], f)
    helper = os.path.join(app.support, 'agent-plugin', 'plugins', 'vignette', 'skills', 'vignette', 'scripts', 'reply')
    env = dict(os.environ, HOME=app.home, CFFIXED_USER_HOME=app.home)
    # The helper takes only the ticket.json Vignette wrote beside the image; a copy elsewhere is
    # refused before anything reaches the app. A guessed secret is ScreenshotRequestsTests' case.
    copy = os.path.join(os.path.dirname(ticket), 'ticket-copy.json')
    shutil.copy(ticket, copy)
    try:
        refused = subprocess.run(['sh', helper, '--ticket', copy, '--marks', marks], env=env, capture_output=True, text=True)
    finally:
        os.remove(copy)
    if refused.returncode == 0 or 'not a ticket Vignette wrote' not in refused.stdout:
        raise Failed(f'a ticket copied elsewhere was not refused: exit {refused.returncode} {refused.stdout}')
    app.report.step('a ticket copied elsewhere is refused', detail=refused.stdout.strip()[:160])
    result = subprocess.run(['sh', helper, '--ticket', ticket, '--marks', marks], env=env, capture_output=True, text=True)
    if result.returncode != 0:
        raise Failed(f'the reply was not accepted: exit {result.returncode} {result.stdout} {result.stderr}')
    app.report.step('the reply was accepted', detail=result.stdout.strip()[:120])
    app.wait_state(lambda s: any('Agent reply' in c['file'] for c in s['stack']['cards']), 'the reply card', timeout=15)
    app.report.step('the reply is a card')
