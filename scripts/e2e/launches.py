"""The end-to-end scenarios for a launch: a test launch, the first launch, a relaunch, an upgrade from
an older settings file, and a settings file to repair."""
import json
import os
import re
import subprocess

from e2e import Failed
from steps import push, start


def launch(app):
    """A test launch comes up on its scratch files and reaches nothing of the person's.

    It starts no outside tool, registers no login item, runs no updater, answers every command it
    lists, and answers a bad file with an error line."""
    start(app)
    app.wait_log('[tools] test launch: codex=none claude=none herdr-app=none hc=none agy=none agentapi=none '
                 'antigravity-home=none', 0)
    app.report.step('no outside tool in a test launch: codex, claude, herdr-app, hc, agy, agentapi and antigravity-home are none')
    s = app.state()
    if s['app']['launchAtLogin'] or s['app']['loginItem'] == 'enabled':
        raise Failed(f"login item: launchAtLogin={s['app']['launchAtLogin']} loginItem={s['app']['loginItem']}")
    app.report.step('no login item', detail=s['app']['loginItem'])
    app.wait_log('[update] test launch: no updater', 0)
    if s['app']['update'] is not None:
        raise Failed(f"an updater runs: {s['app']['update']}")
    app.report.step('no updater')
    offset = app.log_size()
    app.command('help')
    listed = set(re.findall(r'\[help\] ([a-z-]+):', app.log_since(offset)))
    wanted = {'add', 'annotate', 'copy', 'copy-annotated', 'stitch', 'trash', 'open', 'paths', 'state', 'recent',
              'last', 'dismiss', 'cancel', 'reply', 'requests', 'help', 'settings', 'restore-apple-defaults'}
    missing = wanted - listed
    if missing:
        raise Failed(f"help does not list {', '.join(sorted(missing))}")
    app.report.step('help lists every command', detail=f'{len(listed)} commands')
    outside = app.command_error('annotate', app.file_query('/etc/hosts'))
    if 'outside-watch-folder' not in outside:
        raise Failed(f'a file outside the watch folder: {outside}')
    missing_file = app.command_error('copy', app.file_query(os.path.join(app.watch, 'nothing here.png')))
    if 'missing-file' not in missing_file:
        raise Failed(f'a missing file: {missing_file}')
    missing_file = app.command_error('add', app.file_query(os.path.join(app.folder, 'nothing here.png')))
    if 'missing-file' not in missing_file:
        raise Failed(f'a missing file: {missing_file}')
    app.report.step('bad files answer with error lines')



def relaunch(app):
    """Drawings and settings survive a relaunch."""
    start(app)
    copy, _ = push(app, [{'type': 'rectangle', 'x': 0.3, 'y': 0.3, 'w': 0.2, 'h': 0.2}])
    s = app.wait_state(lambda s: len(s['drawings']) == 1, 'the drawing being written')
    keys = s['drawings']
    app.stop()
    app.report.step('stopped')
    start(app)
    s = app.state()
    if s['drawings'] != keys:
        raise Failed(f"drawings after the relaunch: {s['drawings']}, before: {keys}")
    app.report.step('the drawing is still there')
    settings = json.load(open(app.settings))
    if settings.get('setup') != 'done' or settings.get('recentHotkey') != 'ctrl+opt+cmd+9':
        raise Failed(f'the settings file changed: {settings}')
    app.report.step('the settings are unchanged')



def settings_repair(app):
    """A bad value in settings.json is repaired and logged, and a file that does not parse is
    set aside as settings.json.invalid."""
    app.write_settings(ui={'personColor': 'not a colour', 'strokeWidth': 900})
    start(app)
    log = app.log_since(0)
    if 'personColor' not in log or 'strokeWidth' not in log:
        raise Failed('the bad colour and the bad width were not both logged')
    app.report.step('the bad colour and width were repaired and logged')
    app.stop()
    with open(app.settings, 'w') as f:
        f.write('{"version": 2, "setup": "done",')
    start(app)
    if not os.path.exists(app.settings + '.invalid'):
        raise Failed('the file that does not parse was not set aside')
    app.report.step('the file that does not parse was set aside')
    # A file replaced with defaults runs setup again; that window is this launch's to close.
    app.stop()



def apple_thumbnail(app):
    """Apple's show-thumbnail in the test copy's own screencapture domain, or None when unset."""
    out = subprocess.run(['defaults', 'read', f"{app.copy['bundle']}.screencapture", 'show-thumbnail'],
                         capture_output=True, text=True)
    return None if out.returncode else out.stdout.strip() == '1'



def first_launch(app):
    """A first launch shows setup and turns Apple's thumbnail off. Quitting during setup puts the
    thumbnail back and leaves setup to show again at the next launch."""
    # No settings file: this is a first launch. Only Apple's location and the update checks are set.
    app.defaults(f"{app.copy['bundle']}.screencapture", 'location', app.watch)
    app.defaults(app.copy['bundle'], 'SUEnableAutomaticChecks', '-bool', 'false')
    offset = app.log_size()
    app.launch()   # not start(), which writes a settings file with setup done
    app.wait_log('[setup] shown', offset)
    if apple_thumbnail(app) is not False:
        raise Failed(f"Apple's thumbnail is {apple_thumbnail(app)} while Vignette runs, not off")
    app.report.step("setup is shown and Apple's thumbnail is off")
    app.stop()
    if apple_thumbnail(app) is not True:
        raise Failed(f"Apple's thumbnail is {apple_thumbnail(app)} after quitting, not back on")
    with open(app.settings) as f:
        if json.load(f).get('setup') != 'unasked':
            raise Failed('setup was recorded as done though it was quit part way')
    app.report.step("quitting put Apple's thumbnail back and left setup to ask again")
    offset = app.log_size()
    app.launch()
    app.wait_log('[setup] shown', offset)
    if apple_thumbnail(app) is not False:
        raise Failed("the next launch did not turn Apple's thumbnail off again")
    app.report.step("the next launch shows setup again and turns the thumbnail off")
    app.stop()



def upgrade(app):
    """A settings file from 0.1.1, which wrote every ui value, keeps only what differs from
    0.1.1's defaults: those are the person's choices."""
    old_defaults = {'newTextSize': 24, 'textWeight': 500, 'textLineHeight': 1.35, 'slideInDuration': 0.75,
                    'annotationScreenInset': 65}
    app.write_settings(version=1, ui=dict(old_defaults, motion=0.5))
    start(app)
    app.wait_state(lambda s: True, 'the state')
    with open(app.settings) as f:
        data = json.load(f)
    if data.get('version') != 2 or data.get('ui') != {'motion': 0.5}:
        raise Failed(f"after the upgrade the file is version {data.get('version')} with ui {data.get('ui')}")
    app.report.step("0.1.1's defaults were dropped and the one choice kept", detail=json.dumps(data['ui']))
    app.stop()
