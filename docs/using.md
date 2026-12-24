# Using Vignette

## Installing

Open the disk image and drag Vignette to Applications. If you open Vignette from the disk image
instead, it offers to move itself to Applications, reopens from there, and ejects the disk image.
If Applications already holds a newer Vignette, that copy opens instead.

The first launch opens a setup window, one step per page: a welcome, [the shortcut](#the-shortcut),
[live ink](#live-ink), and your coding agents when Claude Code, Codex or Antigravity is installed.
Open at login starts on, so Vignette is running after a restart. The window adds the login item when
you close it.

While Vignette runs, it replaces macOS's floating thumbnail with its own. Quitting Vignette turns
macOS's thumbnail back on.

If your screenshots save to the Desktop, Documents, Downloads, iCloud Drive, a cloud storage folder
under `~/Library/CloudStorage` or another disk, macOS asks once whether Vignette may read that
folder. The welcome page asks for it, with Allow…, and says why. If you answered
Don't Allow, the row says so, and its Allow… opens Privacy & Security → Files and Folders. Switch
Vignette on there, and it starts watching the folder without a relaunch. Settings → Screenshots
says so too, under Save to, and the menu bar menu offers Allow Access to Your Screenshots….
If the folder can't be read for another reason, such as a disk that isn't connected or macOS not
answering, the menu says so at the top, and Vignette keeps trying.

Vignette watches the folder macOS saves screenshots to. Pick another in the Options menu of
Cmd+Shift+5, or with Save to in Settings → Screenshots, and both change to it. If Cmd+Shift+5 is
set to save to the Clipboard, Mail or Preview, no screenshot reaches the folder. The menu bar menu
then offers Save Screenshots to a Folder, and setup and Settings → Screenshots offer Save to
Folder.

Report a Problem…, in the menu bar menu, opens a new GitHub issue with Vignette's version and
your Mac filled in. It also shows Vignette's log in Finder, with any Vignette crash reports, so you
can drag them onto the form. The log lists your screenshots' file names and folder paths.

Vignette checks for updates once a day. When one is ready, a dot appears on the menu bar icon and
the menu offers Update Available…. Nothing installs until you choose to.

With Show in menu bar off, in Settings → General, open Vignette again from Finder or Spotlight to
get back to Settings.

## After a screenshot

Take screenshots with Cmd+Shift+3, 4 or 5, as usual. Each new screenshot goes to the clipboard and
comes up as a card in the corner of the screen. This card is the lone thumbnail. It leaves after 5
seconds, unless the pointer is on it. Click it to draw on it. Hover it to show Copy in its
bottom-left corner and Delete in its bottom-right.

Take several in a row and their cards gather in the corner. Select one and the corner becomes the
recent stack.

The menu bar menu has two switches under After a Screenshot, and Settings → Screenshots has the
same two:

- Copy to Clipboard puts each new screenshot on the clipboard. It is on by default.
- Instant Draw opens each new screenshot in the annotator instead of showing its card. The image
  flies in from the part of the screen you captured. It is off by default.

Settings → Screenshots also sets how long the card stays, with Show the thumbnail for.

## The stack

Press the Vignette shortcut to show your recent screenshots in a column in the corner. This column
is the recent stack. It holds 30 cards, and How many to show in Settings → General changes that.
Press the shortcut again, click outside the stack, or swipe it toward the screen's edge with two
fingers, to close it. Scroll up past the oldest card and older screenshots load, a few at a time.
The stack answers your keys and the app you were in stays frontmost. Opening the annotator activates
Vignette, and closing it hands focus back.

Click a card to draw on it. Hover a card to show Copy and Delete in its bottom corners.

The newest card has focus as soon as the stack is up, and the focus follows the mouse: move onto a
card and the keys act on that card.

The column runs down to the bottom of the screen. Where the Dock is under it, the bottom card rests
above the Dock, and a card scrolled past it fades out at the Dock's top edge.

Opening a card in the annotator narrows the stack to make room, down to half its width. The cards
keep their right edge and shrink, and they come back when the annotator closes. However far you
zoom in, the annotator never grows into the width the stack keeps.

## Selecting

Hover a card and a selection circle appears. Click the circle, or drag from it down the column, to
select. Once you are selecting, clicking a card toggles it.

Drag into the band at the top or bottom of the column and the column scrolls on its own, faster the
closer to the edge you hold. It selects the cards that come past, until you leave the band, reach
the end of the column, or let go.

A selected card's circle shows its place in the selection, counting in the order you picked them.
Every action receives the cards in that order. Picking a card again puts it last. Cmd+A uses the
column's order instead: oldest first.

Keyboard:

- Up and Down arrows move focus.
- Shift+arrow extends the selection in the direction you travel. Turning back drops the card it
  added last.
- Space toggles the card.
- Cmd+A selects all, and Cmd+Shift+A clears the selection.
- Esc clears the selection, then dismisses the stack.

Space over one card after another builds a selection without clicking. A shortcut runs on the
selection when there is one, and on the focused card otherwise.

## Actions on a selection

The selected cards get a selection strip to their left: Copy, Draw, Stitch, Delete. It stays
centered between the topmost and the bottommost selected card, and follows the selection. Each
button names itself and shows its shortcut for as long as anything is selected. The strip hides
while you are drawing. The cards stay selected and it comes back when you are done.

- Cmd+C copies the selection as files, as paths in text, and as the first image's pixels. Chat apps
  attach all of them, and terminals paste the paths. A card you drew on copies its drawing drawn in,
  and any other card copies its screenshot.
- Option+Cmd+C copies only the paths.
- Cmd+Shift+C copies the screenshots as they are, without their drawings.
- Cmd+Delete trashes the selection.
- Return opens the card to draw on.

Cmd+S stitches two or more selected cards into one image with numbered badges, saved next to
the originals and copied. Vignette picks the number of columns that keeps the pieces largest once an
AI model shrinks the image to read it. Each badge is the number the card's circle showed. The
selected cards fly together into the new card, which takes their place at the bottom of the stack,
or opens in the annotator when Instant Draw is on.

Drag a card out to drop it on a chat window, Finder, or a terminal. A card you drew on drops the
drawing, and any other card drops the screenshot. A selected card drags the whole selection.

## The annotator

Click a card, press Return, or click Draw in the strip to open a card and draw on it.

Return on several selected cards opens them one after another, in the order you picked them.
Copying or sending each one sends it home and opens the next. They stay selected the whole time,
so Cmd+C or Cmd+S afterwards still takes all of them. Selecting another card while one is open adds
it to the end of that run, and deselecting it takes it out. Esc, or closing the stack, drops the
rest of the queue.

A card on its way to the annotator can be turned around. Press Esc, or click another card in the
stack, and it goes straight home from wherever it is. Anything drawn on it is kept.

The editor has five tools: V selects, R draws rectangles, A arrows, T text, and C comments. A fresh
image opens on the rectangle tool. Reopening a card you have already drawn on opens on the selection
tool with the mark you drew last already selected, so a drag, an arrow key or Delete acts on it
without a click first. Return copies the drawing and sends the card home. Esc cancels a drag in
progress, and at rest closes the editor without copying. A card opened from the stack goes back to
its place there. A lone thumbnail leaves the screen, since there is nothing left to do with it; the
screenshot and its drawing are still in the recent stack. With Close after copying a drawing on, in
Settings → General, Return also closes the stack. [The drawing editor](editor.md) lists every key
and gesture.

When a coding agent session can take the drawing, the toolbar shows that session, with the agent's
logo and the project's folder, then a message field and Send. It starts on the session you were last
in, and a click on it picks another. Type in Add a message to send words with the drawing.
Cmd+Return sends, and so does Return in the message field. On a card an agent sent you, the toolbar
has the message field and Reply, and Return sends your drawing back to that session. A send waits 3
seconds before it reaches the session, and Don't send on the card takes it back. After a send, the
card says where the drawing went and whether it arrived. With the Herdr app, the session menu also
lists projects whose Claude Code sessions have all ended, with Continue last session and New
session. Either one starts a session in a new Herdr tab and sends it the drawing. A Claude Code
session takes a drawing through the Vignette plugin, in any terminal. A Codex thread needs the Codex
app or its `codex` command-line tool. An Antigravity conversation needs the Antigravity app running.
[For agents](agents.md) covers installing the plugin.

Cmd+C with nothing selected copies the drawing, the same image Return copies, and leaves the editor
open. With marks selected it copies the marks, which paste into this image or another one.

Your marks are red and an agent's are indigo. Every mark has a thin white edge and a soft shadow, so
it shows on any screenshot. An agent's note becomes yours when you change its words.

Pinch, Cmd+scroll, or Cmd+plus and Cmd+minus zoom the image. Cmd+0 fits it again. A plain scroll
moves around a zoomed-in image. The window grows with the image: each side widens or heightens until
it reaches the edge of the space the annotator has. A two-finger double tap, or a double-click on
empty space with the selection tool, zooms in to twice the size on the point you are on. Zoomed in,
the same gesture returns to the fitted size. A double-click on a text edits it instead.

A card you drew on shows its drawing, however you left the editor. Reopen the card and the drawing
is back. Copy on the card, or Cmd+C, copies it without opening the editor.

## The shortcut

The shortcut is either a double tap, of right Shift by default, or a key combination. Pick one
from the Shortcut menu in the setup window or in Settings → General. Key Combination…, at the
bottom, sets Cmd+Shift+2 and asks you to press the keys you want. It refuses Cmd with a single key,
the screenshot keys Cmd+Shift+3, 4 and 5, and the Control shortcuts macOS uses, and says why under
the box.

The double tap needs Vignette trusted for Accessibility, and a key combination needs no permission.
Allow… brings up macOS's request, and its Open System Settings button opens Privacy & Security →
Accessibility with Vignette listed. Switch it on, and the setup window comes back and waits for you
to press the keys once. Until the double tap has the permission, the menu bar menu offers
Allow Accessibility for the Shortcut….

Hold the key, or the second tap, and the newest screenshot lifts out of the stack into the
annotator: capture, tap-tap-hold, draw. The menu bar shows the same two commands, Show Recent
Screenshots and Draw on Newest Screenshot, with the shortcut beside them. [Settings](settings.md)
covers changing it.

## Live ink

Live ink lets you comment on any app, right where it is on your screen, and send the comment to an
agent. You don't take a screenshot first. It is off until you turn it on, with Use Live Ink on setup's
Live Ink page. If you set up Vignette before it had live ink, Vignette opens Settings → Live Ink once
and offers it, with Turn On. You can also turn it on or off there, or with Live Ink in the menu bar
menu.

Live ink needs Accessibility to notice the keys you hold, and Screen Recording to see the window under
your pins. Setup asks for both. macOS may ask you to reopen Vignette after you allow Screen Recording.
Until live ink has them, the menu bar menu offers to allow each one.

To make a comment:

1. Hold Control and Option. A glowing ring follows the pointer.
2. Click the spot you mean, or drag a box around an area. A pin with a number drops there, and a
   comment field opens beside it.
3. Type what you want to ask or change. You can keep holding the keys or let go of them. The field also
   names who gets the comment, and [you can change that](#who-gets-your-comment).
4. Press Return to send it.

If Control and Option clash with another app, pick another pair of keys under Hold to comment in
Settings → Live Ink.

### Commenting on several things

Click or drag again while you hold the keys. Each place gets a pin of its own, and the field moves to
the newest one. What you typed stays with its pin.

When you have written on one pin, Return goes to the next pin with no words. Once every pin has words,
Return sends them together. The button in the field says which it will do: Next, or Send and how many.
To send before every pin has words, let go of the keys and press Cmd+Return. The pins with no words are
removed.

Letting go of the keys leaves your pins and the comment field on the screen. Hold them again to add a
pin, or to click a pin you haven't sent and change its words.

A pin on a window moves with that window, hides behind windows in front of it, and goes when the
window closes. If it has words you haven't sent, it stays on the screen instead. No pin follows the page
when you scroll. Turning live ink off or quitting Vignette removes every pin.

### Taking a pin back

To remove one pin, open it, delete its words and press Return.

Esc goes back one step each time you press it:

- While you type in the comment field, Esc closes the field. A pin with no words goes with it.
- With the field closed, Esc removes all the pins you haven't sent, with their words. Hold the keys or
  point at one of those pins when you press it.
- While Claude or Codex is answering, point at your pin and press Esc to stop it. Your pins come back
  with their words, so you can change them and send them again.
- After an answer, point at it and press Esc to close it. With several answers, the newest closes first.

Every answer also has a × that shows when you point at it. It closes that answer, or stops Claude or
Codex while it is still working.

### Who gets your comment

The comment field names who will get the comment. Press the Down arrow to pick someone else from a list,
or let go of the keys and click the name. Tab and Shift+Tab step through the first few choices.

Claude or Codex can answer right on the screen. The answer appears beside your pin as it's written, with
marks of its own pointing at what it means. You can close it when you're done, and send other comments
meanwhile. Each sees only the windows your pins are on, with their titles and URLs, or the desktop under
a pin that is on no window.

Or send the comment to one of your Claude Code, Codex or Antigravity sessions, so the agent that is
working on the app can make the change. Your pins leave the screen and become a card in the corner.
Don't send on the card takes the comment back in the first few seconds. The card says whether the
comment arrived, and the session's reply comes back as a card too. Sessions reach
Vignette as they do for [Send in the annotator](#the-annotator).

The field starts on the session you last sent a comment to, or on the agent whose answer is still on the
screen. A session you picked for Send in the annotator, and sent to in the last 10 minutes, counts too.
Otherwise it looks at the window your pin is on:

- On a page your Mac serves from `localhost`, it picks the session working in the folder that serves
  the page, when there is just one.
- On the window of Herdr, an app that runs coding agents in terminals, it picks the Claude Code session
  in the focused pane.
- Anywhere else, it picks Claude or Codex, whichever you used last.

Claude answers through your own Claude Code, which must be installed and signed in. Each question costs
about one to four cents. Codex answers on a ChatGPT sign-in of its own, which you make once in
Settings → Live Ink. Each question counts toward your ChatGPT plan's usage limit. Both run without your
settings, plugins or tools. If one of them can't answer, its row in the comment field's list says why.

### Speaking your comment

Turn on Speak while you comment in Settings → Live Ink, and what you say while you hold the keys goes
into the comment. Your words go to the pin the field is on, so you can click one thing, talk about it,
then click the next. Once you type, Vignette stops listening. Speaking needs the microphone and speech
recognition, and your voice stays on this Mac.

Ask when you let go starts on. With it, spoken comments go as you let go of the keys, once every pin has
words. If you typed any of them, they wait for Return. If you stop a question that went this way with
Esc, its pins go too.

Speak without placing a pin and the field opens by the pointer. Return then asks about the window under
it.

### While you hold the keys

A click places a pin instead of reaching the app under it. Let go and every click works as usual.

A shortcut that starts with Control and Option, such as a window manager's, still works until you place
or open a pin. After that, the keys you press go into the comment.

Live ink doesn't start while the stack or the annotator is open.

## Screen recordings

A recording from Cmd+Shift+5 gets a card too, showing its first frame with its length in the
corner. Click it, or press Return, to open it in QuickTime Player, or in whichever app your Mac
opens movies with.

Copy, Copy Paths, and Delete work on recordings. Stitch takes a recording's first frame, the
picture its card shows. Draw works only on screenshots. With a recording in the
selection, Draw is greyed in the strip, and hovering it says why. Its shortcut beeps. When every
selected card is a recording, Draw becomes Open.

Cmd+C copies a recording as a file, which chat apps attach and terminals paste as its path. Draw on
Newest Screenshot and the held shortcut skip recordings and open the newest screenshot. Instant
Draw shows a new recording as a card in the corner.

## Cards from an agent

A card with a white tab in its top corner was pushed in by an agent (`add?agent=<name>`), not
captured. The tab names the agent and carries its logo. The name is stored on the file itself, so it
survives a rename. This is experimental.
