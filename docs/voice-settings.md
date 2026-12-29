# How the Settings switches speak

These are the Settings switches' messages, written to the rules in [voice.md](voice.md).

A switch's line says what changes when it is on, or what happens without it when that is the reason
to turn it on.

| Switch | Title | Line under it |
| --- | --- | --- |
| Claude Code may open sent drawings (`ClaudeReadRule`), in the Agents tab | Let Claude Code open drawings without asking | Otherwise Claude Code stops to ask you in its terminal each time you send one. This adds a permission to Claude Code's settings for these drawings only. |
| Under setup's agents while Claude Code is on (`ClaudeReadRule.setupNote`) | | Claude Code will open the drawings you send without asking you first. You can change this in Settings. |
| Naming the apps a screenshot shows (`sendCaptureApps`), in the Agents tab | Tell agents which app a screenshot shows | Send names the apps in screenshots you take from now on, such as Safari or Xcode. Vignette keeps the names with each screenshot, never a window's title. |
| Live ink (`liveInk`), in the Live Ink tab | Live ink | Hold *pair* to pin comments anywhere on your screen. You can also send them to an agent session. (`LiveInkSettings.switchLine`) |
| Speaking while the pair is held (`liveInkSpeech`), under Live ink | Speak while you comment | What you say goes into the comment. Your voice stays on this Mac. |
| When the ask goes (`liveInkSendWhenQuiet`), an experiment | Ask when you let go | |

*pair* is the live ink chord as glyphs, ⌃⌥ unless another is chosen (`LiveInkChord.glyphs`).

| Where | Words |
| --- | --- |
| The pop-up that picks the pair (`liveInkChord`), under the Live ink switch | Hold to comment; its choices ⌃⌥, ⌃⇧, ⌥⇧, ⌃⌘, ⌥⌘ |
| Under it, when the stack's key combination holds the pair picked (`LiveInkChord.refusal(against:)`) | *shortcut*, the stack's shortcut, starts with these keys. You can pick another pair. |
| Under the stack's Keys box, when the combination pressed holds live ink's pair (`LiveInkChord.refusal(ofStackShortcut:)`) | Live ink uses *pair*. You can pick another combination. |
| Under the stack's Keys box, for ⌘ with one key (`HotKeySpec.refusal`) | *keys* is a command in every app. You can add ⌥ or ⌃. |
| The same, for ⌘⇧3, ⌘⇧4 or ⌘⇧5 | *keys* takes screenshots. You can pick another combination. |
| The same, for ⌃ with Space or an arrow | macOS uses *keys*. You can pick another combination. |
| Live ink's one-time offer, at the top of the Live Ink tab | Try Live Ink. Holding *pair* lets you pin comments on any app and ask Claude about them. Buttons: Not Now, Turn On |
| The same, where Codex is installed and Claude Code can't answer (`ResponderStatus.namedAgent`) | Try Live Ink. Holding *pair* lets you pin comments on any app and ask Codex about them. Buttons: Not Now, Turn On |

What leaves the Mac (`SetupInkCopy.costNote`) is a line on setup's live ink permissions page and in
the note's prompt until the first ask. It names the agents that can answer. The words below are for
macOS 27.2 and earlier. Where the Accessibility permission is optional, from 27.3, "its title and URL"
reads "its title" without the whole permission, and "its title and the address of its page or file" with it, and "An ask" reads "Each question".

| Agents that can answer | Words |
| --- | --- |
| Claude Code, or neither | When you ask, Claude sees a picture of each window you comment on, with its title and URL, through your own Claude Code. An ask costs about one to four cents. |
| Codex alone, or Codex before its sign-in where Claude Code can't answer | When you ask, Codex sees a picture of each window you comment on, with its title and URL, through your ChatGPT account. An ask counts toward your plan's usage limit. |
| Both | When you ask, Claude or Codex sees a picture of each window you comment on, with its title and URL. An ask to Claude costs about one to four cents. One to Codex counts toward your ChatGPT plan's usage limit. |

Setup's live ink pages name Codex where Codex is installed and Claude Code can't answer
(`ResponderStatus.namedAgent`), and Claude elsewhere. The guide's label is Start here beside
Accessibility's Allow…, and Then this beside Screen Recording's Allow… and Sign In to Codex….
Where Accessibility is optional, Screen Recording comes first, so its label is Start here.

| Where | Words |
| --- | --- |
| The live ink page, under the line about holding the keys (`SetupInkCopy.askLine`) | Then ask Claude about it, or send it to a Claude Code, Codex or Antigravity session. On that Mac: Then ask Codex about it, … |
| Screen Recording's reason on the permissions page (`SetupInkCopy.screenRecordingReason`) | So Claude can see the window under your pin. On that Mac: So Codex can see the window under your pin. Where the Accessibility permission is optional, *the window where you click* stands for *the window under your pin*, here and in the note below about macOS's question. |
| Accessibility's reason on the permissions page | So you can comment while holding *pair*. |
| A row that asks for Accessibility, in setup and in Settings (`AccessibilityPermission.needed`) | Needs Accessibility permission. On macOS 27 it says the name macOS gives it: Needs Device Control and Data Access |
| Under the permissions page while Screen Recording is missing (`SetupInkCopy.reopenNote`) | Once you allow Screen Recording, macOS asks to quit and reopen Vignette. Setup opens again on this page. |
| Screen Recording's reason once it is allowed, until macOS's window picker question is answered (`SetupInkCopy.pickerQuestionReason`) | macOS has one more question about the screen. |
| Under the permissions page in that state (`SetupInkCopy.pickerQuestionNote`) | macOS asks this question the first time Vignette looks at the screen. Allow lets Claude see the window under your pin. On that Mac: … lets Codex see … |

Where the Accessibility permission is optional, from macOS 27.3, setup and Settings say these
(`AccessibilityExtras`). *Name* is what macOS calls it, System & App Protection Override.

| Where | Words |
| --- | --- |
| The line under Set Up Live Ink | The first permission is enough. Elsewhere: macOS asks for two permissions. |
| The permissions page's Optional row, nothing given | *Name*. Your shortcut and comments work without it. Button: What It Adds… |
| This row, the next page's and Settings', given for some apps | It needs all apps. With only some, macOS can interrupt a comment. The button is Show Steps… in the last two |
| The Optional row and the next page's, given whole. Settings then has no row | *Name*. Vignette has the whole permission. |
| The page What It Adds… opens | What this permission adds. Your shortcut and your comments work without it. |
| Its list, for a double tap of a Shift key | Typing two capitals fast won't open your screenshots. Without it, your screenshots can open when you pause, then quickly type AB, pressing *key* for each letter. |
| The same, for another double tap. A key combination has no such line | Pressing two key commands fast won't open your screenshots. Without it, your screenshots can open when you pause, then quickly press two key commands with *key*. |
| Its second line | *Agent* can tell which page or file you mean. With it, *agent* gets the web page's address or the file's location. Without it, only the window's picture and title. |
| Its third line | You can type a comment while still holding *pair*. Without it, let go of both keys, then type. |
| Its row, nothing given | *Name*. You can remove it later in System Settings. Button: Allow… |
| Under its row until it is given whole, and under Settings' System section while nothing is given | macOS will warn that an app with this permission can read and control everything on your Mac. That is what it allows. |
| The System section's row in the General tab, nothing given | Optional: *Name*. The list's three titles as one sentence. Button: Allow… |

The card beside System Settings (`AccessibilityGuideStep`) says these. Steps 1 to 3 say Step *n* of 3.

| Step | Title | Line |
| --- | --- | --- |
| 1, the list | Press + under the list, then pick Vignette | You can stop at any step. Your shortcut and comments work without it. |
| 2, the sheet | Press Override System Protections | It's on the left. The blue button, Choose Apps, doesn't give enough. |
| 3, the warnings | Read each warning and press OK, then Allow | Scroll down for the rest. They say what any app with this permission can do. macOS asks for your password last, and Vignette never sees it. |
| The list Choose Apps opens | Press Done | This list is for picking some apps, and Vignette needs all of them. After this you can start again. |
| Given for some apps | Select Vignette in the list and press − | It needs all apps. With only some, macOS can interrupt a comment. After this you can add Vignette again. |
| Given whole | That's everything | Vignette has the whole permission. |
